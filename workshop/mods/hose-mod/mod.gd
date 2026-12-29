extends Node

const ACTION := &"tld_pee"
var glovebox: Node
var needs: Node
var enabled := true
var local := Hose.new()
var others: Dictionary[int, Hose] = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Run after HumanModel's pose update at priority 1001.
	process_priority = 1010
	add_child(local)
	glovebox.add_switch("hose_mod", "Hose Mod", "Show tan hoses for you and other players when using the pee action.", true, _toggle)
	get_tree().node_added.connect(_added)

func _toggle(on: bool) -> void:
	enabled = on
	if not on:
		local.hide()
		_clear_others()

func _clear_others() -> void:
	for item: Hose in others.values():
		item.hide()
		item.queue_free()
	others.clear()

func _added(n: Node) -> void:
	if "_peeing" in n and "_stream" in n and "player" in n:
		needs = n

func _process(dt: float) -> void:
	if not enabled or not is_instance_valid(needs) or not needs.is_inside_tree():
		local.hide()
		if not others.is_empty():
			_clear_others()
		return
	var player := needs.get("player") as Node3D
	if not get_tree().paused and is_instance_valid(player) and player.is_inside_tree() and InputMap.has_action(ACTION) and Input.is_action_pressed(ACTION):
		var stream := needs.get("_stream") as GPUParticles3D
		local.follow(player, stream if needs.get("_peeing") == true else null, dt)
	else:
		local.hide()
	# The game already replicates active streams as [particles, sound, player].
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
		if not others.has(peer):
			others[peer] = Hose.new()
			add_child(others[peer])
		others[peer].follow(remote, particles, dt)
		others[peer].frame = Engine.get_process_frames()
	for peer: int in others.keys():
		if not active.has(peer) or others[peer].frame != Engine.get_process_frames():
			others[peer].hide()
			others[peer].queue_free()
			others.erase(peer)

class Hose extends Node3D:
	const ANCHOR := Vector3(0, 0.045, -0.11)
	const JET := Vector3(0, 0.35, -1)
	const RINGS := 16
	const SIDES := 14
	const RADIUS := 0.013
	var body: Node3D
	var skeleton: Skeleton3D
	var pelvis := -1
	var frame := -1
	var previous_tip := Vector3.ZERO
	var outlet := Vector3.ZERO
	var grip := Vector3.ZERO
	var tube := MeshInstance3D.new()
	var rubber := StandardMaterial3D.new()
	var sway := Vector2.ZERO
	var wearer_id := 0

	func _ready() -> void:
		hide()
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		rubber.albedo_color = Color("#d2b48c")
		rubber.roughness = 0.78
		rubber.cull_mode = BaseMaterial3D.CULL_DISABLED
		add_child(tube)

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

	func follow(player: Node3D, stream: GPUParticles3D, dt: float) -> void:
		var pose := _hip_pose(player)
		var view := player.global_basis.orthonormalized()
		if player.has_method("view_transform"):
			var look: Variant = player.call("view_transform")
			if look is Transform3D:
				view = look.basis.orthonormalized()
		var aim := -view.z
		var pivot := pose * ANCHOR
		var free_end := pivot + view.x * 0.21 + aim * 0.38
		var travel := free_end - previous_tip
		if not visible or wearer_id != player.get_instance_id() or travel.length() > 1.5 or dt > 0.2:
			sway = Vector2.ZERO
		elif dt > 0.0:
			var speed := view.inverse() * travel / dt
			var target := Vector2(speed.y * 0.13 + speed.z * 0.065, -speed.x * 0.12).limit_length(0.32)
			# Exponential smoothing settles without rebound and is independent of frame rate.
			sway = sway.lerp(target, 1.0 - exp(-9.0 * dt))
		previous_tip = free_end
		wearer_id = player.get_instance_id()
		global_transform = Transform3D(Basis.IDENTITY, pivot)
		var wrist := pivot + Vector3.UP * 0.29 + view.x * 0.21 + aim * 0.36
		if is_instance_valid(skeleton) and is_instance_valid(body) and pelvis >= 0:
			wrist = _reach(wrist, view)
		grip = wrist + aim * 0.055
		outlet = grip + aim * 0.095
		# Keep both ends fixed. Only the slack between belt and hand swings.
		var sag := view.x * (0.19 + sway.y * 0.36) + Vector3.UP * (-0.19 + sway.x * 0.27)
		_build(sag + pose.basis * Vector3.FORWARD * 0.12, grip - pivot, aim)
		show()
		if is_instance_valid(stream) and stream.is_inside_tree() and stream.emitting:
			var correction := Basis(Quaternion(JET.normalized(), Vector3.FORWARD))
			stream.global_transform = Transform3D(view * correction, outlet)

	func _reach(fallback: Vector3, view: Basis) -> Vector3:
		var upper := skeleton.find_bone("upperarm_r")
		var lower := skeleton.find_bone("lowerarm_r")
		var hand := skeleton.find_bone("hand_r")
		if mini(upper, mini(lower, hand)) < 0 or not body.has_method("_limb_ik"):
			return fallback
		var shoulder := skeleton.to_global(skeleton.get_bone_global_pose(upper).origin)
		var target := shoulder - view.z * 0.41 - view.y * 0.19 + view.x * 0.035
		var pole := shoulder + view.x * 0.35 - view.y * 0.55 + view.z * 0.12
		# Use the game's arm solver after animation, without modifying networked hand anchors.
		body.call("_limb_ik", "upperarm_r", "lowerarm_r", "hand_r", skeleton.to_local(target), skeleton.to_local(pole), 1.0, false)
		return skeleton.to_global(skeleton.get_bone_global_pose(hand).origin)

	func _build(first: Vector3, palm: Vector3, aim: Vector3) -> void:
		var second := palm - aim * 0.16
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(rubber)
		var side := Vector3.UP
		for i in RINGS + 2:
			var t := minf(1.0, float(i) / RINGS)
			var center := Vector3.ZERO.bezier_interpolate(first, second, palm, t)
			var tangent := Vector3.ZERO.bezier_derivative(first, second, palm, t).normalized()
			if i > RINGS:
				center = palm + aim * 0.095
			if side.slide(tangent).length_squared() < 0.0001:
				side = Vector3.RIGHT if absf(tangent.x) < 0.9 else Vector3.UP
			side = side.slide(tangent).normalized()
			var up := tangent.cross(side)
			for j in SIDES:
				var angle := TAU * j / SIDES
				var normal := side * cos(angle) + up * sin(angle)
				surface.set_normal(normal)
				surface.add_vertex(center + normal * RADIUS)
				if i > 0:
					var a := (i - 1) * SIDES + j
					var b := (i - 1) * SIDES + (j + 1) % SIDES
					for index: int in [a, a + SIDES, b, b, a + SIDES, b + SIDES]:
						surface.add_index(index)
		tube.mesh = surface.commit()
