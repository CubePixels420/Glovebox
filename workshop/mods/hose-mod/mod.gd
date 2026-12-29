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

func _process(_dt: float) -> void:
	if not enabled or not is_instance_valid(needs) or not needs.is_inside_tree():
		local.hide()
		if not others.is_empty():
			_clear_others()
		return
	var player := needs.get("player") as Node3D
	if not get_tree().paused and is_instance_valid(player) and player.is_inside_tree() and InputMap.has_action(ACTION) and Input.is_action_pressed(ACTION):
		var stream := needs.get("_stream") as GPUParticles3D
		local.follow(player, stream if needs.get("_peeing") == true else null)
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
		others[peer].follow(remote, particles)
		others[peer].frame = Engine.get_process_frames()
	for peer: int in others.keys():
		if not active.has(peer) or others[peer].frame != Engine.get_process_frames():
			others[peer].hide()
			others[peer].queue_free()
			others.erase(peer)

class Hose extends Node3D:
	const ANCHOR := Vector3(0, 0.045, -0.11)
	const FIRST := Vector3(0.12, 0.045, -0.23)
	const SECOND := Vector3(0.0, -0.045, -0.275)
	const OUTLET := Vector3(0, -0.205, -0.30)
	const JET := Vector3(0, 0.35, -1)
	const RINGS := 32
	const SIDES := 20
	const RADIUS := 0.010
	var body: Node3D
	var skeleton: Skeleton3D
	var pelvis := -1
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

	func follow(player: Node3D, stream: GPUParticles3D) -> void:
		var pose := _hip_pose(player)
		# Keep the bend hanging under gravity even when the pelvis tilts.
		var ahead := -pose.basis.z.slide(Vector3.UP)
		if ahead.length_squared() < 0.0001:
			ahead = Vector3.UP.cross(pose.basis.x)
		var level := Basis.looking_at(ahead.normalized(), Vector3.UP)
		global_transform = Transform3D(level, pose * ANCHOR - level * ANCHOR)
		show()
		if is_instance_valid(stream) and stream.is_inside_tree() and stream.emitting:
			var aim := Basis(Quaternion(JET.normalized(), (OUTLET - SECOND).normalized()))
			stream.global_transform = Transform3D(level * aim, to_global(OUTLET))

	func _build() -> void:
		var rubber := StandardMaterial3D.new()
		rubber.albedo_color = Color("#d2b48c")
		rubber.roughness = 0.78
		rubber.cull_mode = BaseMaterial3D.CULL_DISABLED
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface.set_material(rubber)
		# Transport a circular cross section along the bend without twisting it.
		var side := Vector3.RIGHT
		for i in RINGS + 1:
			var t := float(i) / RINGS
			var center := ANCHOR.bezier_interpolate(FIRST, SECOND, OUTLET, t)
			var tangent := ANCHOR.bezier_derivative(FIRST, SECOND, OUTLET, t).normalized()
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
		var tube := MeshInstance3D.new()
		tube.mesh = surface.commit()
		add_child(tube)
