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
	const LINKS := 14
	const ANCHOR := Vector3(0, 0.045, -0.135)
	const OUTLET := Vector3(0, -0.0375, -0.41625)
	const JET := Vector3(0, 0.35, -1)
	var body: Node3D
	var skeleton: Skeleton3D
	var pelvis := -1
	var hose: Array[MeshInstance3D] = []
	var last := Transform3D.IDENTITY
	var offset := Vector3.ZERO
	var velocity := Vector3.ZERO
	var frame := -1

	func _ready() -> void:
		hide()
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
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

	func follow(player: Node3D, stream: GPUParticles3D, dt: float) -> void:
		var pose := _hip_pose(player)
		if not visible or last.origin.distance_to(pose.origin) > 2.0:
			offset = Vector3.ZERO
			velocity = Vector3(0.30, 1.65, 0.0)
		else:
			var motion := pose.basis.inverse() * ((last * OUTLET) - (pose * OUTLET))
			velocity += motion.limit_length(0.15) * 6.5
		last = pose
		# Small integration steps keep the spring stable during frame drops.
		var left := minf(dt, 0.06)
		while left > 0.0:
			var h := minf(left, 0.008)
			velocity -= (offset * 97.0 + velocity * 3.2) * h
			offset = (offset + velocity * h).limit_length(0.145)
			left -= h
		global_transform = pose
		show()
		var tip := OUTLET + offset
		_bend(tip)
		# The game owns emission, consumption and sound. Move only the active effect.
		if is_instance_valid(stream) and stream.is_inside_tree() and stream.emitting:
			stream.global_transform = Transform3D(pose.basis, pose * tip)

	func _build() -> void:
		var rubber := StandardMaterial3D.new()
		rubber.albedo_color = Color("#d2b48c")
		rubber.roughness = 0.78
		rubber.cull_mode = BaseMaterial3D.CULL_DISABLED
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

	func _bend(tip: Vector3) -> void:
		var a := ANCHOR
		var handle := tip - JET.normalized() * 0.135
		for i in LINKS:
			var b := ANCHOR.bezier_interpolate(Vector3(0, -0.22125, -0.17625), handle, tip, float(i + 1) / LINKS)
			var pad := (b - a).normalized() * 0.003
			_span(hose[i], a - pad, b if i == LINKS - 1 else b + pad)
			a = b
