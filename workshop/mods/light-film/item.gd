extends RigidBody3D
# A small roll of film for lights, with the end hanging off. Hold it, look at a light, press E, F or click. The roll lasts.

const Film := preload("film.gd")
const LONG := 0.24
const THICK := 0.032

var _film: StandardMaterial3D
var _flap: StandardMaterial3D

func _init() -> void:
	name = "LightFilm"
	mass = 0.4
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.70, 0.80)
	c.depth = 0.5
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
		add_child(_model())
	paint()

# The roll has the color you picked.
func paint() -> void:
	var m := get_node_or_null(^"/root/Glovebox/light-film")
	var k: int = m.get("film") if m else 0
	var c: Color = Film.COLORS[k]
	_film.albedo_color = Color(c, 1.0) if k else Color(0.60, 0.64, 0.68)
	_flap.albedo_color = Color(c, 0.3 if k == 0 else 0.7)

func _model() -> Node3D:
	var m := Node3D.new()
	m.name = "Model"
	_film = StandardMaterial3D.new()
	_film.roughness = 0.12
	_film.metallic_specular = 0.7
	_flap = _film.duplicate()
	_flap.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flap.cull_mode = BaseMaterial3D.CULL_DISABLED
	var card := StandardMaterial3D.new()
	card.albedo_color = Color(0.52, 0.38, 0.24)
	card.roughness = 0.95
	var hole := StandardMaterial3D.new()
	hole.albedo_color = Color(0.09, 0.065, 0.045)
	hole.roughness = 1.0
	for q: Array in [["Roll", THICK, LONG, _film], ["Core", THICK * 0.66, LONG + 0.02, card], ["Hole", THICK * 0.54, LONG + 0.022, hole]]:
		var c := CylinderMesh.new()
		c.top_radius = q[1]
		c.bottom_radius = q[1]
		c.height = q[2]
		c.radial_segments = 28
		c.rings = 1
		c.material = q[3]
		_piece(m, q[0], c).basis = Basis(Vector3.BACK, PI / 2.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var row := []
	for k in 9:
		var t := k / 8.0
		row.append(Vector3(0, -t * 0.09, THICK + 0.001 + 0.02 * t * t))
	for k in 8:
		var x := Vector3(LONG * 0.5 - 0.003, 0, 0)
		for v: Vector3 in [row[k] - x, row[k] + x, row[k + 1] + x, row[k] - x, row[k + 1] + x, row[k + 1] - x]:
			st.add_vertex(v)
	st.generate_normals()
	st.set_material(_flap)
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
	return "Pick up: light film"

func _input(event: InputEvent) -> void:
	var b := event as InputEventMouseButton
	if b == null or b.button_index != MOUSE_BUTTON_LEFT or not is_inside_tree() or not Core.mouse_should_be_captured():
		return
	var m := get_node_or_null(^"/root/Glovebox/light-film")
	if m == null or not is_same(m.call("holding"), self) or not m.call("aims"):
		return
	get_viewport().set_input_as_handled()
	if b.pressed:
		m.call("use")
