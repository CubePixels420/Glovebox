extends RigidBody3D
# The banner before it's on a car. Hold it, look at a windshield, press F or click.

const Banner := preload("banner.gd")
const LONG := 0.56
const TALL := LONG / (1024.0 / 176.0)
static var _mesh: ArrayMesh

# A strip that bends a little, printed on one side.
static func strip() -> ArrayMesh:
	if _mesh:
		return _mesh
	var a := SurfaceTool.new()
	var b := SurfaceTool.new()
	a.begin(Mesh.PRIMITIVE_TRIANGLES)
	b.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bend := func(u: float) -> Vector3:
		var w := (u - 0.5) * 1.1
		return Vector3(sin(w) / 1.1, 0.0, (cos(w) - 1.0) / 1.1) * LONG
	for k in 16:
		var u0 := k / 16.0
		var u1 := (k + 1) / 16.0
		var q := []
		for e: Array in [[u0, 0.5], [u1, 0.5], [u1, -0.5], [u0, 0.5], [u1, -0.5], [u0, -0.5]]:
			q.append([bend.call(e[0]) + Vector3(0, e[1] * TALL, 0), Vector2(e[0], 0.5 - e[1]), Vector3(sin((e[0] - 0.5) * 1.1), 0, cos((e[0] - 0.5) * 1.1))])
		for e: Array in q:
			a.set_uv(e[1])
			a.set_normal(e[2])
			a.add_vertex(e[0])
		q.reverse()
		for e: Array in q:
			b.set_normal(-(e[2] as Vector3))
			b.add_vertex(e[0] - (e[2] as Vector3) * 0.0015)
	var look := Banner.looks()
	a.set_material(look[0])
	b.set_material(look[1])
	_mesh = b.commit(a.commit())
	return _mesh

func _init() -> void:
	name = "WindshieldBanner"
	mass = 0.4
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.68, 0.80)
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
		var m := MeshInstance3D.new()
		m.name = "Model"
		m.mesh = strip()
		m.visibility_range_end = 60.0
		m.set_meta(&"tld_no_wear", true)
		m.set_meta(&"glass_seen", true)
		add_child(m)

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: windshield banner"

func _input(event: InputEvent) -> void:
	var b := event as InputEventMouseButton
	if b == null or b.button_index != MOUSE_BUTTON_LEFT or not is_inside_tree() or not Core.mouse_should_be_captured():
		return
	var m := get_node_or_null(^"/root/Glovebox/window-banner")
	if m == null or not is_same(m.call("holding"), self):
		return
	get_viewport().set_input_as_handled()
	if b.pressed:
		m.call("put_on")
