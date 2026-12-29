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
	var body: Node3D
	var skeleton: Skeleton3D
	var pelvis := -1
	var frame := -1
	var wearer_id := 0
	var drop := 0.0814
	var previous := Vector3.ZERO
	var speed := Vector3.ZERO
	var swing := Vector3.DOWN
	var rate := Vector3.ZERO
	var outlet := Vector3.ZERO
	var tan := StandardMaterial3D.new()
	var pendant := Node3D.new()
	var line := MeshInstance3D.new()
	var elbow := Node3D.new()
	var nozzle := Node3D.new()
	const MAX_TILT := 0.104719755 # 6 degrees
	const SPOUT_LENGTH := 0.032

	func _part(parent: Node3D, mesh: PrimitiveMesh, at: Vector3, angles := Vector3.ZERO) -> MeshInstance3D:
		mesh.material = tan
		var piece := MeshInstance3D.new()
		piece.mesh = mesh
		parent.add_child(piece)
		piece.position = at
		piece.rotation = angles
		return piece

	func _pipe(radius: float, height: float, sides := 20) -> CylinderMesh:
		var mesh := CylinderMesh.new()
		mesh.top_radius = radius
		mesh.bottom_radius = radius
		mesh.height = height
		mesh.rings = 0
		mesh.radial_segments = sides
		return mesh

	func _mount() -> void:
		# A flat stamped plate. The swivel sits at the origin, above the two fasteners.
		var outline := PackedVector3Array()
		for i in 48:
			var a := TAU * i / 48.0
			var width := 0.041 * (1.0 - 0.52 * cos(a))
			outline.append(Vector3(width * sin(a), 0.058 * cos(a) - 0.033, 0.021))
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(tan)
		var center := Vector3(0, -0.033, 0.021)
		var back := Vector3.BACK * 0.013
		for i in outline.size():
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]
			for v: Vector3 in [center, b, a, center + back, a + back, b + back, a, b, b + back, a, b + back, a + back]:
				surface.add_vertex(v)
		surface.generate_normals()
		var plate := MeshInstance3D.new()
		plate.mesh = surface.commit()
		add_child(plate)
		var axial := Vector3(PI / 2, 0, 0)
		for x: float in [-0.029, 0.029]:
			_part(self, _pipe(0.006, 0.006, 6), Vector3(x, -0.058, 0.018), axial)
		_part(self, _pipe(0.017, 0.026, 6), Vector3(0, 0, 0.009), axial)
		_part(self, _pipe(0.015, 0.012), Vector3(0, 0, -0.009), axial)

	func _ready() -> void:
		hide()
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		tan.albedo_color = Color("#d2b48c")
		tan.roughness = 0.72
		tan.cull_mode = BaseMaterial3D.CULL_DISABLED
		# Belt mount and compact hex coupling.
		var forward := Vector3(PI / 2, 0, 0)
		_mount()
		add_child(pendant)
		line.mesh = _pipe(0.013, 1.0)
		line.mesh.material = tan
		pendant.add_child(line)
		pendant.add_child(elbow)
		_part(elbow, _pipe(0.019, 0.014, 6), Vector3.ZERO)
		# Aim twelve degrees behind vertical. The mesh and emitter share one axis.
		elbow.add_child(nozzle)
		nozzle.rotation.x = deg_to_rad(-102.0)
		var spout := _pipe(0.014, SPOUT_LENGTH)
		spout.cap_top = false
		_part(nozzle, spout, Vector3.FORWARD * (SPOUT_LENGTH * 0.5), -forward)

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
		var pivot := pose * (ANCHOR + Vector3.FORWARD * 0.035)
		global_transform = Transform3D(pose.basis, pivot)
		if not visible or wearer_id != player.get_instance_id() or pivot.distance_to(previous) > 1.5 or dt > 0.15:
			wearer_id = player.get_instance_id()
			drop = _length()
			swing = Vector3.DOWN
			speed = Vector3.ZERO
			rate = Vector3.ZERO
		elif dt > 0.0001:
			# Relative acceleration drives a damped pendulum of fixed length.
			var velocity := (pivot - previous) / dt
			var acceleration := ((velocity - speed) / dt).limit_length(28.0)
			speed = velocity
			var force := Vector3.DOWN * 9.81 - acceleration
			var steps := ceili(dt * 120.0)
			var h := dt / steps
			for i in steps:
				var restoring := Vector3.DOWN.slide(swing) * 295.0
				rate = (rate + (force.slide(swing) / drop + restoring) * h) * exp(-28.0 * h)
				swing = (swing + rate * h).normalized()
				# Limit travel at the swivel to keep the valve below the belt.
				if swing.y > -cos(MAX_TILT):
					swing = (Vector3.DOWN + swing.slide(Vector3.UP).normalized() * (sin(MAX_TILT) / cos(MAX_TILT))).normalized()
					rate *= 0.25
				rate = rate.slide(swing)
		previous = pivot
		var front := (-pose.basis.z).slide(swing)
		if front.length_squared() < 0.0001:
			front = swing.cross(pose.basis.x)
		pendant.global_basis = Basis.looking_at(front.normalized(), -swing)
		line.scale.y = drop
		line.position.y = -drop * 0.5
		elbow.position.y = -drop
		outlet = nozzle.to_global(Vector3.FORWARD * SPOUT_LENGTH)
		show()
		if is_instance_valid(stream) and stream.is_inside_tree() and stream.emitting:
			var correction := Basis(Quaternion(JET.normalized(), Vector3.FORWARD))
			stream.global_transform = Transform3D(nozzle.global_basis * correction, outlet)

	func _length() -> float:
		if pelvis >= 0 and is_instance_valid(skeleton):
			var knee := skeleton.find_bone("calf_r")
			if knee >= 0:
				var hip := skeleton.get_bone_global_rest(pelvis).origin
				var leg := skeleton.get_bone_global_rest(knee).origin - hip
				return clampf((skeleton.global_basis * leg).length() * 0.176, 0.0638, 0.1056)
		return 0.0814
