extends RigidBody3D
# The sticker before it's on a window: the lettering on its backing paper. Hold it, look at a rear window, press E, F or click. It lasts.

const Words := preload("words.gd")
const Sticker := preload("sticker.gd")
const LONG := 0.40
const TALL := 0.34

var _print: ShaderMaterial

func _init() -> void:
	name = "RearSticker"
	mass = 0.3
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.68, 0.78)
	c.depth = 0.62
	c.use_rotation = true
	c.rotation_degrees = Vector3(-8, 12, 3)
	add_child(c)
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(LONG, TALL, 0.03)
	cs.shape = b
	cs.position.z = -0.02
	add_child(cs)

func _ready() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	if not has_node(^"Model"):
		add_child(model())
	paint()

# A sheet that bends a little. `grow` lifts it off, `of` is how much of the sheet.
static func _sheet(of: Vector2, off: float, both: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in ([1.0, -1.0] if both else [1.0]):
		for k in 20:
			var q := []
			for e: Vector2 in [Vector2(k, 0.5), Vector2(k + 1, 0.5), Vector2(k + 1, -0.5), Vector2(k, 0.5), Vector2(k + 1, -0.5), Vector2(k, -0.5)]:
				var u := e.x / 20.0
				var w := (u - 0.5) * of.x * 1.1
				var n := Vector3(sin(w), 0, cos(w))
				q.append([Vector3(sin(w) / 1.1 * LONG, e.y * TALL * of.y, (cos(w) - 1.0) / 1.1 * LONG) + n * (off if side > 0.0 else -0.0012), Vector2(u, 0.5 - e.y), n * side])
			if side < 0.0:
				q.reverse()
			for e: Array in q:
				st.set_normal(e[2])
				st.set_uv(e[1])
				st.add_vertex(e[0])
	return st.commit()

func model() -> Node3D:
	var m := Node3D.new()
	m.name = "Model"
	var paper := StandardMaterial3D.new()
	var grain := FastNoiseLite.new()
	grain.frequency = 0.02
	var t := NoiseTexture2D.new()
	t.noise = grain
	t.width = 256
	t.height = 128
	t.color_ramp = Gradient.new()
	t.color_ramp.colors = PackedColorArray([Color(0.17, 0.17, 0.175), Color(0.24, 0.24, 0.245)])
	paper.albedo_texture = t
	paper.roughness = 0.75
	_print = ShaderMaterial.new()
	_print.shader = Sticker.paint_shader("cull_back")
	for q: Array in [["Paper", _sheet(Vector2.ONE, 0.0, true), paper], ["Words", _sheet(Vector2(0.94, 0.9), 0.0012, false), _print]]:
		var p := MeshInstance3D.new()
		p.name = q[0]
		p.mesh = q[1]
		p.material_override = q[2]
		p.visibility_range_end = 60.0
		p.set_meta(&"tld_no_wear", true)
		p.set_meta(&"glass_seen", true)
		m.add_child(p)
	return m

# What you wrote is on it.
func paint() -> void:
	var m := get_node_or_null(^"/root/Glovebox/rear-sticker")
	var pic := Words.picture(m.get("words") if m else "GLOVE\nBOX")
	(get_node(^"Model/Words") as Node3D).visible = pic != null
	_print.set_shader_parameter("words", pic)
	_print.set_shader_parameter("color", m.get("color") if m else Color.WHITE)
	_print.set_shader_parameter("steel", 1.0 if m == null or m.get("steel") else 0.0)
	if pic:          # as it is, not pulled to the shape of the paper
		var long := float(pic.get_width()) / pic.get_height()
		var of := (LONG * 0.94) / (TALL * 0.9)
		(get_node(^"Model/Words") as MeshInstance3D).mesh = _sheet(Vector2(0.94 * minf(long / of, 1.0), 0.9 * minf(of / long, 1.0)), 0.0012, false)

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: rear window sticker"

func _input(event: InputEvent) -> void:
	var b := event as InputEventMouseButton
	if b == null or b.button_index != MOUSE_BUTTON_LEFT or not is_inside_tree() or not Core.mouse_should_be_captured():
		return
	var m := get_node_or_null(^"/root/Glovebox/rear-sticker")
	if m == null or not is_same(m.call("holding"), self) or not m.call("aims"):
		return
	get_viewport().set_input_as_handled()
	if b.pressed:
		m.call("use")
