extends Node

const ACTION := &"tld_pee"
const LINKS := 16
const CLIP := Vector3(0, 0.045, -0.135)
const OUTLET := Vector3(0, -0.065, -0.51)
const JET := Vector3(0, 0.35, -1)
var glovebox: Node
var needs: Node
var body: Node3D
var skeleton: Skeleton3D
var pelvis := -1
var rig := Node3D.new()
var hose: Array[MeshInstance3D] = []
var socket: MeshInstance3D
var collar: MeshInstance3D
var rim: MeshInstance3D
var bore: MeshInstance3D
var last := Transform3D.IDENTITY
var offset := Vector3.ZERO
var velocity := Vector3.ZERO
var enabled := true

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# HumanModel finishes seating and crouch animation at priority 1001.
	process_priority = 1010
	rig.visible = false
	rig.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(rig)
	_build()
	glovebox.add_switch("hose_mod", "Hose Mod", "Show a flexible belt hose while holding the pee key.", true, _toggle)
	get_tree().node_added.connect(_added)

func _toggle(on: bool) -> void:
	enabled = on
	if not on:
		rig.hide()

func _added(n: Node) -> void:
	if "_peeing" in n and "_stream" in n and "player" in n:
		needs = n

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

func _process(dt: float) -> void:
	if not enabled or get_tree().paused or not is_instance_valid(needs) or not InputMap.has_action(ACTION) or not Input.is_action_pressed(ACTION):
		rig.hide()
		return
	var player := needs.get("player") as Node3D
	if not is_instance_valid(player) or not player.is_inside_tree():
		rig.hide()
		return
	var pose := _hip_pose(player)
	if not rig.visible or last.origin.distance_to(pose.origin) > 2.0:
		offset = Vector3.ZERO
		velocity = Vector3(0.18, 0.92, 0.0)
	else:
		var motion := pose.basis.inverse() * ((last * OUTLET) - (pose * OUTLET))
		velocity += motion.limit_length(0.15) * 3.5
	last = pose
	# Small integration steps keep the spring stable during frame drops.
	var left := minf(dt, 0.06)
	while left > 0.0:
		var h := minf(left, 0.008)
		velocity -= (offset * 125.0 + velocity * 8.0) * h
		offset = (offset + velocity * h).limit_length(0.09)
		left -= h
	rig.global_transform = pose
	rig.show()
	var tip := OUTLET + offset
	_bend(tip)
	# The game owns emission, consumption and sound. Move only the active local effect.
	var stream := needs.get("_stream") as GPUParticles3D
	if needs.get("_peeing") == true and is_instance_valid(stream) and stream.is_inside_tree() and stream.emitting:
		stream.global_transform = Transform3D(pose.basis, pose * tip)

func _build() -> void:
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color("#e6ad89")
	rubber.roughness = 0.78
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("#b4bdc3")
	steel.metallic = 0.65
	steel.roughness = 0.32
	var black := StandardMaterial3D.new()
	black.albedo_color = Color("#192127")
	var box := BoxMesh.new()
	box.size = Vector3(0.112, 0.073, 0.05)
	box.material = black
	var clip := MeshInstance3D.new()
	clip.mesh = box
	rig.add_child(clip)
	clip.position = CLIP
	for i in LINKS:
		hose.append(_tube(0.015, rubber))
	socket = _tube(0.021, steel)
	collar = _tube(0.023, black)
	rim = _tube(0.019, steel)
	bore = _tube(0.012, black)

func _tube(radius: float, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 16
	mesh.rings = 0
	mesh.height = 1.0
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.material = mat
	var part := MeshInstance3D.new()
	part.mesh = mesh
	rig.add_child(part)
	return part

func _span(part: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var axis := b - a
	var rot := Basis(Quaternion(Vector3.UP, axis.normalized()))
	part.transform = Transform3D(rot.scaled_local(Vector3(1, axis.length(), 1)), (a + b) * 0.5)

func _bend(tip: Vector3) -> void:
	var dir := JET.normalized()
	var end := tip - dir * 0.085
	var a := CLIP
	for i in LINKS:
		var b := CLIP.bezier_interpolate(Vector3(0, -0.31, -0.19), end - dir * 0.18 + Vector3.DOWN * 0.09, end, float(i + 1) / LINKS)
		var pad := (b - a).normalized() * 0.003
		_span(hose[i], a - pad, b + pad)
		if i == 0:
			_span(socket, a, b)
		a = b
	_span(collar, end, tip - dir * 0.052)
	_span(rim, tip - dir * 0.052, tip)
	_span(bore, tip, tip + dir * 0.001)
