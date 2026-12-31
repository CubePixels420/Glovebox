extends RigidBody3D
# A roll of window film. Hold it, look at a car's window, press E, F or click. The roll lasts.

const LONG := 0.46
const THICK := 0.036

func _init() -> void:
	name = "WindowTint"
	mass = 0.6
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.70, 0.82)
	c.depth = 0.6
	c.use_rotation = true
	c.rotation_degrees = Vector3(12, 28, 8)
	add_child(c)
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(LONG, THICK * 2.0, THICK * 2.0)
	cs.shape = b
	add_child(cs)

func _ready() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	if not has_node(^"Model"):
		add_child(model())

static func model() -> Node3D:
	var m := Node3D.new()
	m.name = "Model"
	var film := StandardMaterial3D.new()
	film.albedo_color = Color(0.022, 0.024, 0.03)
	film.roughness = 0.12
	film.metallic_specular = 0.7
	var card := StandardMaterial3D.new()
	card.albedo_color = Color(0.52, 0.38, 0.24)
	card.roughness = 0.95
	var hole := StandardMaterial3D.new()
	hole.albedo_color = Color(0.09, 0.065, 0.045)
	hole.roughness = 1.0
	var flap := StandardMaterial3D.new()
	flap.albedo_color = Color(0.02, 0.022, 0.03, 0.78)
	flap.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flap.cull_mode = BaseMaterial3D.CULL_DISABLED
	flap.roughness = 0.1
	for q: Array in [["Roll", THICK, LONG, film], ["Core", THICK * 0.62, LONG + 0.024, card], ["Hole", THICK * 0.5, LONG + 0.026, hole]]:
		var c := CylinderMesh.new()
		c.top_radius = q[1]
		c.bottom_radius = q[1]
		c.height = q[2]
		c.radial_segments = 28
		c.rings = 1
		c.material = q[3]
		_piece(m, q[0], c).basis = Basis(Vector3.BACK, PI / 2.0)
	# The end of the film, hanging off the roll.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var row := []
	for k in 9:
		var t := k / 8.0
		row.append(Vector3(0, -t * 0.105, THICK + 0.001 + 0.022 * t * t))
	for k in 8:
		var x := Vector3(LONG * 0.5 - 0.004, 0, 0)
		for v: Vector3 in [row[k] - x, row[k] + x, row[k + 1] + x, row[k] - x, row[k + 1] + x, row[k + 1] - x]:
			st.add_vertex(v)
	st.generate_normals()
	st.set_material(flap)
	_piece(m, "Flap", st.commit())
	return m

static func _piece(to: Node3D, n: String, mesh: Mesh) -> MeshInstance3D:
	var p := MeshInstance3D.new()
	p.name = n
	p.mesh = mesh
	p.visibility_range_end = 60.0
	p.set_meta(&"tld_no_wear", true)
	to.add_child(p)
	return p

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: window tint"

func _input(event: InputEvent) -> void:
	var b := event as InputEventMouseButton
	if b == null or b.button_index != MOUSE_BUTTON_LEFT or not is_inside_tree() or not Core.mouse_should_be_captured():
		return
	var m := get_node_or_null(^"/root/Glovebox/window-tint")
	if m == null or not is_same(m.call("holding"), self) or not m.call("aims"):
		return
	get_viewport().set_input_as_handled()
	if b.pressed:
		m.call("use")
