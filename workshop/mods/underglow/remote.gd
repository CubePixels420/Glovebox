extends RigidBody3D
# The remote for the underglow and the rock lights. Left mouse button: on and off. Scroll: the color. Right mouse button:
# steady, breathing, flashing, rainbow. Middle mouse button: both, only the underglow, only the rock lights.

const Kit := preload("kit.gd")
const DIR := "res://glovebox/mods/underglow/"
const FAR := 40.0
const CLICK := "res://assets/shared/sounds/radiobutton.ogg"

static var _model: Node3D
static var _tried := false

var _kit: Node               # the car it's working on
var _t := 0.0
var _text: Label3D
var _keys := {}
var _rest := {}
var _press := {}
var _dot: MeshInstance3D
var _dot_mat: StandardMaterial3D
var _hint := false

static func model() -> Node3D:
	if not _tried:
		_tried = true
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "glow.glb"), "", st) == OK:
			_model = doc.generate_scene(st) as Node3D
	return _model

func _init() -> void:
	name = "GlowRemote"
	mass = 0.2
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.72, 0.72)
	c.depth = 0.33
	c.use_rotation = true
	c.rotation_degrees = Vector3(-8, -14, 0)
	add_child(c)
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.054, 0.130, 0.02)
	cs.shape = b
	add_child(cs)

func _ready() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	if has_node(^"Model") or not model():
		return
	var m := _model.duplicate() as Node3D
	m.name = "Model"
	add_child(m)
	for v: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		v.visibility_range_end = 30.0
		v.set_meta(&"tld_no_wear", true)
		if str(v.name) in ["Power", "Mode", "What"]:
			_keys[str(v.name)] = v
			_rest[str(v.name)] = v.position
	_text = Label3D.new()
	_text.position = Vector3(0, 0.043, 0.0083)
	_text.pixel_size = 0.00011
	_text.font_size = 56
	_text.outline_size = 0
	_text.line_spacing = -6.0
	_text.shaded = false
	_text.visibility_range_end = 6.0
	add_child(_text)
	# Shows on the ring which color it is.
	_dot = MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.0022
	s.height = 0.0044
	s.radial_segments = 12
	s.rings = 6
	_dot.mesh = s
	_dot_mat = StandardMaterial3D.new()
	_dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dot.material_override = _dot_mat
	add_child(_dot)
	_show()

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: underglow remote"

# The player on this machine who holds it.
func _holder() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			var it := p.get_node_or_null(^"Interactor")
			if it and is_same(it.get("held"), self):
				return p as Node3D
	return null

static func _of(c: Object) -> Node:
	return (c as Node).get_node_or_null(^"GloveboxGlow") if c is Node else null

# The car you sit in, else the one you look at, else the last one, else the nearest that has it.
func _find(who: Node3D) -> Node:
	var seat: Variant = who.get("seat")
	while seat is Node and not (seat as Node).is_in_group(&"vehicle"):
		seat = (seat as Node).get_parent()
	if is_instance_valid(seat) and _of(seat):
		return _of(seat)
	var ray: Array = who.call("aim_ray")
	var q := PhysicsRayQueryParameters3D.create(ray[0], (ray[0] as Vector3) + (ray[1] as Vector3).normalized() * FAR, Layers.WORLD | Layers.VEHICLES)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and _of(hit.collider):
		return _of(hit.collider)
	if is_instance_valid(_kit) and (_kit.car as Node3D).global_position.distance_to(who.global_position) < FAR:
		return _kit
	var best: Node = null
	var near := FAR
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var d := (c as Node3D).global_position.distance_to(who.global_position)
		if d < near and _of(c) and _of(c).fitted:
			near = d
			best = _of(c)
	return best

func _input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not is_inside_tree() or not Core.mouse_should_be_captured() or _holder() == null:
		return
	var b := event as InputEventMouseButton
	if not b.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		return
	get_viewport().set_input_as_handled()
	if not b.pressed:
		return
	if b.button_index == MOUSE_BUTTON_RIGHT:
		for a: StringName in InputMap.get_actions():
			if str(a).contains("zoom") and Input.is_action_pressed(a):
				Input.action_release(a)
	_click()
	press(b.button_index)

func press(button: int) -> void:
	if not is_instance_valid(_kit):
		get_node(^"/root/Core").call("toast", "Look at a car first.")
		return
	if not _kit.fitted:
		# The first press puts it on.
		if button == MOUSE_BUTTON_LEFT:
			_press["Power"] = 0.15
			_kit.fit(true)
		return
	match button:
		MOUSE_BUTTON_LEFT:
			_press["Power"] = 0.15
			_kit.toggle()
		MOUSE_BUTTON_RIGHT:
			_press["Mode"] = 0.15
			_kit.next_mode()
		MOUSE_BUTTON_MIDDLE:
			_press["What"] = 0.15
			_kit.next_what()
		MOUSE_BUTTON_WHEEL_UP:
			_kit.turn(1)
		MOUSE_BUTTON_WHEEL_DOWN:
			_kit.turn(-1)
	_show()

func _click() -> void:
	if ResourceLoader.exists(CLICK):
		var p := AudioStreamPlayer3D.new()
		p.stream = load(CLICK)
		p.max_distance = 8.0
		p.volume_db = -10.0
		add_child(p)
		p.finished.connect(p.queue_free)
		p.play()

func _physics_process(dt: float) -> void:
	for k: String in _press.keys():
		_press[k] -= dt
		if _press[k] <= 0.0:
			_press.erase(k)
	var who := _holder()
	if who == null:
		if _kit:
			_kit = null
			_show()
		return
	_t -= dt
	if _t <= 0.0 or not is_instance_valid(_kit):
		_t = 0.2
		_kit = _find(who)
		if not _hint:
			_hint = true
			get_node(^"/root/Core").call("toast", "Look at a car. Left mouse button: put the lights on it, then on and off. Scroll: color. Right: effect. Middle: underglow, rock lights or both.")
	_show()

func _show() -> void:
	if _text == null:
		return
	var t := "LOOK AT\nA CAR"
	var c := Color(0.55, 1.0, 0.62)
	_dot.visible = false
	if is_instance_valid(_kit):
		if not _kit.fitted:
			t = "CLICK TO\nPUT IT ON"
		else:
			t = "%s\n%s\n%s" % [Kit.WHAT[_kit.what], _kit.colour_name() if _kit.on else "OFF", "" if _kit.mode in [0, 3] else Kit.MODES[_kit.mode]]
			if _kit.on:
				c = Kit.colour(_kit.hue).lerp(Color.WHITE, 0.25)
			_dot.visible = _kit.mode != 3
			var a: float = TAU * (_kit.hue + 0.5) / 24.0
			_dot.position = Vector3(0, -0.004, 0.0085) + (Vector3.ZERO if _kit.hue == Kit.WHITE else Vector3(sin(a), cos(a), 0.0) * 0.0162)
	if _text.text != t.strip_edges():
		_text.text = t.strip_edges()
	_text.modulate = c
	for n: String in _keys:
		(_keys[n] as Node3D).position = (_rest[n] as Vector3) - Vector3(0, 0, 0.0014 if _press.has(n) else 0.0)
