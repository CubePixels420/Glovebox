extends Node

const ACTION := &"tld_pee"
var glovebox: Node
var needs: Node
var enabled := true
var latched := false
var draining := false
var deployed: Dictionary[int, bool] = {}
var net: Node
var owner_id := 0
var local := Hose.new()
var others: Dictionary[int, Hose] = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Run after HumanModel's pose update at priority 1001.
	process_priority = 1010
	add_child(local)
	glovebox.add_switch("hose_mod", "Hose Mod", "Tap to show the hose and drain once. It stays visible when empty. Tap again to put it away.", true, _toggle)
	get_tree().node_added.connect(_added)
	net = get_node_or_null(^"/root/Net")
	multiplayer.peer_connected.connect(_joined)
	multiplayer.peer_disconnected.connect(_left)
	if net and net.has_signal("session_ended"):
		net.connect("session_ended", _ended)

func _online() -> bool:
	return is_inside_tree() and is_instance_valid(net) and net.has_method("is_online") and bool(net.call("is_online")) and multiplayer.has_multiplayer_peer() and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func _joined(peer: int) -> void:
	if latched and _online():
		_hose_visible.rpc_id(peer, true)

func _left(peer: int) -> void:
	deployed.erase(peer)
	if others.has(peer):
		others[peer].hide()
		others[peer].queue_free()
		others.erase(peer)

func _ended(_why: String) -> void:
	deployed.clear()
	_clear_others()
	_stop()

# Use the game's existing multiplayer session. Each sender controls only their own visual.
@rpc("any_peer", "call_remote", "reliable")
func _hose_visible(on: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 0 or sender == multiplayer.get_unique_id():
		return
	if on:
		deployed[sender] = true
	else:
		deployed.erase(sender)

func _can_drain() -> bool:
	if not "pee" in needs:
		return true
	var level := float(needs.get("pee"))
	# The game allows an ongoing stream below 10%, but a new one needs more.
	return level > 0.0 and (needs.get("_peeing") == true or level > 10.0)

func _release_drain() -> void:
	if draining and InputMap.has_action(ACTION):
		Input.action_release(ACTION)
	draining = false

func _toggle(on: bool) -> void:
	enabled = on
	if not on:
		_stop()
		_clear_others()

func _stop() -> void:
	_release_drain()
	if latched and _online():
		_hose_visible.rpc(false)
	latched = false
	local.hide()

func _exit_tree() -> void:
	_stop()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and latched:
		_stop()

func _playing() -> bool:
	if not enabled or get_tree().paused or not is_instance_valid(needs) or not needs.is_inside_tree():
		return false
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return false
	var core := get_node_or_null(^"/root/Core")
	return not core or not core.has_method("mouse_should_be_captured") or bool(core.call("mouse_should_be_captured"))

func _input(event: InputEvent) -> void:
	if not enabled or not InputMap.has_action(ACTION) or not event.is_action(ACTION):
		return
	if event.is_action_pressed(ACTION) and _playing():
		var player := needs.get("player") as Node3D
		if latched:
			_stop()
		elif is_instance_valid(player) and player.is_inside_tree():
			owner_id = player.get_instance_id()
			latched = true
			draining = _can_drain()
			if draining:
				Input.action_press(ACTION)
			else:
				Input.action_release(ACTION)
			if _online():
				_hose_visible.rpc(true)
	elif draining and event.is_action_released(ACTION):
		# Physical key-up clears the action. Keep it down only during this drain.
		Input.action_press(ACTION)

func _clear_others() -> void:
	for item: Hose in others.values():
		item.hide()
		item.queue_free()
	others.clear()

func _added(n: Node) -> void:
	if "_peeing" in n and "_stream" in n and "player" in n:
		_stop()
		needs = n

func _process(dt: float) -> void:
	if not enabled or not is_instance_valid(needs) or not needs.is_inside_tree():
		_stop()
		if not others.is_empty():
			_clear_others()
		return
	var player := needs.get("player") as Node3D
	if latched and (not _playing() or not is_instance_valid(player) or not player.is_inside_tree() or player.get_instance_id() != owner_id or not InputMap.has_action(ACTION)):
		_stop()
	if latched:
		if draining and not _can_drain():
			_release_drain()
		if draining and not Input.is_action_pressed(ACTION):
			Input.action_press(ACTION)
		var stream := needs.get("_stream") as GPUParticles3D
		local.follow(player, stream if needs.get("_peeing") == true else null, dt)
	else:
		local.hide()
	# A stream still works for older senders. The separate toggle outlives it.
	var seen := {}
	var active: Dictionary = {}
	if "_others" in needs and needs.get("_others") is Dictionary:
		active = needs.get("_others")
	for peer: Variant in active:
		var entry: Variant = active[peer]
		if not peer is int or not entry is Array or entry.size() < 3:
			continue
		if not is_instance_valid(entry[0]) or not is_instance_valid(entry[2]):
			continue
		var particles := entry[0] as GPUParticles3D
		var remote := entry[2] as Node3D
		if not particles or not remote or remote == player or not remote.is_inside_tree() or not particles.emitting:
			continue
		_show_other(peer, remote, particles, dt)
		seen[peer] = true
	if not deployed.is_empty() and _online() and net.has_method("player_node"):
		for peer: int in deployed:
			if seen.has(peer):
				continue
			var remote := net.call("player_node", peer) as Node3D
			if is_instance_valid(remote) and remote != player and remote.is_inside_tree():
				_show_other(peer, remote, null, dt)
				seen[peer] = true
	for peer: int in others.keys():
		if not seen.has(peer):
			others[peer].hide()
			others[peer].queue_free()
			others.erase(peer)

func _show_other(peer: int, remote: Node3D, particles: GPUParticles3D, dt: float) -> void:
	if not others.has(peer):
		others[peer] = Hose.new()
		add_child(others[peer])
	others[peer].follow(remote, particles, dt)

class Hose extends Node3D:
	const LINKS := 14
	const ANCHOR := Vector3(0, 0.045, -0.115)
	const OUTLET := Vector3(0, -0.0375, -0.39625)
	const JET := Vector3(0, 0.35, -1)
	var body: Node3D
	var skeleton: Skeleton3D
	var pelvis := -1
	var hose: Array[MeshInstance3D] = []
	var last := Transform3D.IDENTITY
	var offset := Vector3.ZERO
	var velocity := Vector3.ZERO
	var seated := false
	var thighs := PackedVector3Array()
	var fitting := MeshInstance3D.new()
	var sleeve := MeshInstance3D.new()
	var belt := Vector3.ZERO
	var socket := Vector3.ZERO
	var probe := PhysicsShapeQueryParameters3D.new()
	var target := Vector3.ZERO
	var wearer: Node3D
	var lift := 0.0
	var reach := 1.0
	var deflection := Vector3.ZERO
	var pending := false

	func _ready() -> void:
		hide()
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var ball := SphereShape3D.new()
		# Include the rib radius and the shallow bow in the sweep.
		ball.radius = 0.034
		probe.shape = ball
		probe.margin = 0.002
		_build()

	func _hip_pose(player: Node3D) -> Transform3D:
		if not is_instance_valid(body) or body.get_parent() != player or not is_instance_valid(skeleton) or not skeleton.is_inside_tree():
			pelvis = -1
			for child: Node in player.get_children():
				if child is Node3D and "skel" in child and child.get("skel") is Skeleton3D:
					var candidate := child.get("skel") as Skeleton3D
					var index := candidate.find_bone("pelvis")
					if index >= 0 and candidate.is_inside_tree():
						body = child
						skeleton = candidate
						pelvis = index
						break
		if pelvis >= 0 and pelvis < skeleton.get_bone_count():
			var world := skeleton.global_transform
			var joint := skeleton.get_bone_global_pose(pelvis)
			# Remove the imported bone axes so the buckle faces forward at rest.
			var rest := world.basis * skeleton.get_bone_global_rest(pelvis).basis
			var turn := (world.basis * joint.basis) * rest.inverse()
			return Transform3D((turn * body.global_basis).orthonormalized(), world * joint.origin)
		# Some character replacements have no visible skeleton.
		var height := 0.9
		if "crouched" in player and player.get("crouched") == true:
			height = 0.5
		return player.global_transform.orthonormalized().translated_local(Vector3.UP * height)

	func _lap_pose(hip: Transform3D) -> Transform3D:
		# HumanModel follows the seat even on slopes. Pelvis rotation alone can point into the cushion.
		var basis := hip.basis
		var pitch := 0.0
		var height := 0.128
		thighs.clear()
		if pelvis >= 0 and is_instance_valid(body) and is_instance_valid(skeleton):
			basis = body.global_basis.orthonormalized()
			var inv := Transform3D(basis, hip.origin).inverse() * skeleton.global_transform
			var count := 0
			for side: String in ["l", "r"]:
				var thigh := skeleton.find_bone("thigh_" + side)
				var knee := skeleton.find_bone("calf_" + side)
				if thigh < 0 or knee < 0:
					continue
				var start := inv * skeleton.get_bone_global_pose(thigh).origin
				var leg := inv * skeleton.get_bone_global_pose(knee).origin - start
				if leg.z >= -0.10:
					continue
				thighs.append(hip.origin + basis * start)
				thighs.append(hip.origin + basis * (start + leg))
				pitch += atan2(leg.y, -leg.z)
				count += 1
				var at_belt := start.y + leg.y * clampf((start.z - ANCHOR.z) / -leg.z, 0.0, 1.0)
				height = maxf(height, at_belt + 0.125)
			if count > 0:
				pitch /= count
		# The socket follows the waist, independently of leg pitch and collision lift.
		var waist := hip.origin + basis.y * 0.084
		if pelvis >= 0 and is_instance_valid(skeleton):
			var spine := skeleton.find_bone("spine_01")
			if spine >= 0:
				var up := skeleton.to_global(skeleton.get_bone_global_pose(spine).origin) - hip.origin
				if up.length_squared() > 0.0001:
					waist = hip.origin + up.normalized() * 0.084
		belt = waist - basis.z * 0.035
		socket = waist - basis.z * 0.113
		var base := hip.origin + basis * Vector3(0, height, -0.13)
		var level := basis * Basis(Vector3.RIGHT, clampf(pitch, -0.61, 0.61))
		return Transform3D(level, base - level * ANCHOR)

	func follow(player: Node3D, stream: GPUParticles3D, dt: float) -> void:
		var pose := _hip_pose(player)
		var sitting := "seat" in player and is_instance_valid(player.get("seat"))
		var changed := sitting != seated
		seated = sitting
		if seated:
			pose = _lap_pose(pose)
		if changed or not visible or last.origin.distance_to(pose.origin) > 2.0:
			offset = Vector3.ZERO
			velocity = Vector3(0.06, 0.36, 0.0)
			lift = 0.0
			reach = 1.0
			deflection = Vector3.ZERO
		else:
			var motion := pose.basis.inverse() * ((last * OUTLET) - (pose * OUTLET))
			velocity += motion.limit_length(0.15) * 2.0
		last = pose
		# Small integration steps keep the spring stable during frame drops.
		var left := minf(dt, 0.06)
		while left > 0.0:
			var h := minf(left, 0.008)
			velocity -= (offset * 145.0 + velocity * 15.0) * h
			offset = (offset + velocity * h).limit_length(0.035)
			left -= h
		global_transform = pose
		show()
		var delta := OUTLET + offset - ANCHOR
		if seated:
			var angle := deg_to_rad(35.0) + clampf(offset.y, -0.045, 0.045)
			delta = Vector3(0, sin(angle), -cos(angle)) * ANCHOR.distance_to(OUTLET)
		wearer = player
		target = delta
		pending = true
		if not ProjectSettings.get_setting("physics/3d/run_on_separate_thread", false):
			_resolve()
		var start := ANCHOR + Vector3.UP * lift
		fitting.visible = seated
		sleeve.visible = seated
		if seated:
			var mount := to_local(socket)
			_span(fitting, to_local(belt), mount)
			# Overlap the cuffs at both ends so turns cannot open a seam.
			var join := mount.direction_to(start)
			_span(sleeve, mount - join * 0.009, start + join * 0.009)
		var corner := start + delta * reach
		var tip := corner + deflection
		var direction := delta.normalized().rotated(Vector3.RIGHT, deg_to_rad(8.0))
		if deflection.length() > 0.005:
			_wrap(start, corner, tip)
			direction = deflection.normalized()
		else:
			tip = corner
			_bend(start, tip, direction)
		if is_instance_valid(stream) and stream.is_inside_tree() and stream.emitting:
			stream.global_transform = Transform3D(pose.basis * Basis(Quaternion(JET.normalized(), direction)), pose * tip)

	func _wrap(start: Vector3, corner: Vector3, tip: Vector3) -> void:
		# Round the contact point, leaving the final link tangent to the outlet.
		var length := start.distance_to(corner)
		var total := length + corner.distance_to(tip)
		var first := (corner - start).normalized()
		var second := (tip - corner).normalized()
		var radius := minf(0.045, minf(length, total - length) * 0.45)
		var a := start
		for i in LINKS:
			var x := total * (i + 1) / LINKS - length
			var b := corner + (first if x < 0 else second) * x
			if absf(x) < radius:
				var t := (x + radius) / (2.0 * radius)
				b = corner - first * radius * (1.0 - t) * (1.0 - t) + second * radius * t * t
			var pad := a.direction_to(b) * 0.003
			_span(hose[i], a - pad, b if i == LINKS - 1 else b + pad)
			a = b

	func _physics_process(_dt: float) -> void:
		if pending and visible and is_instance_valid(wearer):
			_resolve()

	func _resolve() -> void:
		pending = false
		var space := get_world_3d().direct_space_state
		if not space:
			return
		var excluded: Array[RID] = []
		if wearer is CollisionObject3D:
			excluded.append(wearer.get_rid())
		probe.exclude = excluded
		var travel := global_basis * target
		lift = 0.0
		reach = 0.0
		deflection = Vector3.ZERO
		# A car can wrap the cabin in a single collision body. Ignore that body
		# only when the mount starts inside it. Still test seats, limbs and props.
		if seated and "seat" in wearer:
			var seat := wearer.get("seat") as Node3D
			if is_instance_valid(seat):
				var car := seat.get("vehicle") as CollisionObject3D if "vehicle" in seat else null
				if not car:
					car = seat.get_parent() as CollisionObject3D
				if is_instance_valid(car):
					probe.motion = Vector3.ZERO
					probe.transform = Transform3D(Basis.IDENTITY, to_global(ANCHOR))
					for hit: Dictionary in space.intersect_shape(probe, 12):
						if hit.get("rid") == car.get_rid():
							excluded.append(car.get_rid())
							probe.exclude = excluded
							break
		var found_start := false
		for step in (5 if seated else 1):
			var rise := step * 0.035
			var origin := to_global(ANCHOR + Vector3.UP * rise)
			if seated and _touches_leg(origin, origin + travel):
				continue
			var fraction := _sweep(space, origin, travel)
			if fraction < 0.0:
				continue
			if not found_start or fraction > reach:
				found_start = true
				reach = fraction
				lift = rise
			if reach >= 0.999:
				return
		# Interior hitboxes can fill every sample. Keep a visible raised fallback.
		if not found_start:
			lift = 0.07 if seated else 0.0
			reach = 0.65 if seated else 0.3
			return
		reach = maxf(reach, 0.025)
		var corner := to_global(ANCHOR + Vector3.UP * lift) + travel * reach
		var left := travel.length() * (1.0 - reach)
		if left < 0.006:
			return
		# Test alternatives in vehicle space so the bend follows a banked car.
		var best := 0.0
		for axis: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK]:
			var path := global_basis * axis * left
			if seated and _touches_leg(corner, corner + path):
				continue
			var clear := _sweep(space, corner, path)
			if clear > best:
				deflection = axis * left * clear
				best = clear
			if best >= 0.999:
				break

	func _sweep(space: PhysicsDirectSpaceState3D, origin: Vector3, travel: Vector3) -> float:
		probe.transform = Transform3D(Basis.IDENTITY, origin)
		probe.motion = Vector3.ZERO
		if not space.intersect_shape(probe, 1).is_empty():
			return -1.0
		probe.motion = travel
		var hit := space.cast_motion(probe)
		if hit.is_empty() or hit[0] >= 1.0:
			return 1.0
		return maxf(0.0, hit[0] - 0.005 / travel.length())

	func _touches_leg(a: Vector3, b: Vector3) -> bool:
		for i in range(0, thighs.size(), 2):
			var closest := Geometry3D.get_closest_points_between_segments(a, b, thighs[i], thighs[i+1])
			if closest[0].distance_to(closest[1]) < 0.134:
				return true
		return false

	func _build() -> void:
		var rubber := StandardMaterial3D.new()
		rubber.albedo_color = Color("#d2b48c")
		rubber.roughness = 0.78
		rubber.cull_mode = BaseMaterial3D.CULL_DISABLED
		for piece: MeshInstance3D in [fitting, sleeve]:
			var link := CylinderMesh.new()
			link.height = 1.0
			link.rings = 0
			link.radial_segments = 6 if piece == fitting else 16
			link.top_radius = 0.026 if piece == fitting else 0.017
			link.bottom_radius = link.top_radius
			link.material = rubber
			piece.mesh = link
			add_child(piece)
		# Alternating diameters form the corrugations using one material.
		for i in LINKS:
			var mesh := CylinderMesh.new()
			mesh.radial_segments = 16
			mesh.rings = 0
			mesh.height = 1.0
			mesh.top_radius = 0.019 if i % 2 == 0 else 0.014
			mesh.bottom_radius = 0.014 if i % 2 == 0 else 0.019
			mesh.cap_top = false
			mesh.cap_bottom = false
			mesh.material = rubber
			var part := MeshInstance3D.new()
			part.mesh = mesh
			add_child(part)
			hose.append(part)

	func _span(part: MeshInstance3D, a: Vector3, b: Vector3) -> void:
		var axis := b - a
		var rot := Basis(Quaternion(Vector3.UP, axis.normalized()))
		part.transform = Transform3D(rot.scaled_local(Vector3(1, axis.length(), 1)), (a + b) * 0.5)

	func _bend(start: Vector3, tip: Vector3, direction: Vector3) -> void:
		var a := start
		var guide := start + (tip - start).rotated(Vector3.RIGHT, deg_to_rad(-8.0)) / 3.0
		var handle := tip - direction * start.distance_to(tip) / 3.0
		for i in LINKS:
			var b := start.bezier_interpolate(guide, handle, tip, float(i + 1) / LINKS)
			var pad := (b - a).normalized() * 0.003
			_span(hose[i], a - pad, b if i == LINKS - 1 else b + pad)
			a = b
