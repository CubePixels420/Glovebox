extends RigidBody3D
# Hold it, look at a broken window and press the left mouse button.

const DIR := "res://glovebox/mods/window-hammer/"
const REACH := 2.4
const SWING := 0.28          # seconds
static var _model: Node3D
static var _tried := false

var _look: Node3D
var _t := -1.0
var _tapped := false
var _aim := {}               # the pane in front of it
var _scan := 0.0
var _sign: Label3D

static func model() -> Node3D:
	if not _tried:
		_tried = true
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "hammer.glb"), "", st) == OK:
			_model = doc.generate_scene(st) as Node3D
	return _model

func _init() -> void:
	name = "WindowHammer"
	mass = 0.5
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.70, 0.80)
	c.depth = 0.48
	c.use_rotation = true
	c.rotation_degrees = Vector3(-12, 78, 0)
	add_child(c)
	for s: Array in [[Vector3(0.028, 0.18, 0.024), Vector3(0, 0.01, 0)], [Vector3(0.10, 0.03, 0.03), Vector3(0, 0.121, 0)]]:
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = s[0]
		cs.shape = b
		cs.position = s[1]
		add_child(cs)

func _ready() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	if not has_node(^"Model") and model():
		_look = _model.duplicate() as Node3D
		_look.name = "Model"
		add_child(_look)
		for v: MeshInstance3D in _look.find_children("*", "MeshInstance3D", true, false):
			v.visibility_range_end = 30.0
			v.set_meta(&"tld_no_wear", true)
			v.set_meta(&"glass_seen", true)      # its blue tip isn't a window

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: window hammer"

func _holder() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			var it := p.get_node_or_null(^"Interactor")
			if it and is_same(it.get("held"), self):
				return p as Node3D
	return null

func _mod() -> Node:
	return get_node_or_null(^"/root/Glovebox/window-hammer")

func _input(event: InputEvent) -> void:
	var b := event as InputEventMouseButton
	if b == null or b.button_index != MOUSE_BUTTON_LEFT or not is_inside_tree() or not Core.mouse_should_be_captured() or _holder() == null:
		return
	get_viewport().set_input_as_handled()
	if b.pressed and _t < 0.0:
		_t = 0.0
		_tapped = false

func _process(dt: float) -> void:
	if _t >= 0.0:
		_t += dt
		var k := clampf(_t / SWING, 0.0, 1.0)
		# Back a little, then forward onto the glass, then home.
		var a := lerpf(0.0, 0.5, k / 0.35) if k < 0.35 else lerpf(0.5, -0.9, (k - 0.35) / 0.25) if k < 0.6 else lerpf(-0.9, 0.0, (k - 0.6) / 0.4)
		if _look:
			_look.transform = Transform3D(Basis(Vector3.BACK, a), Vector3.ZERO)
		if k >= 0.6 and not _tapped:
			_tapped = true
			_tap()
		if k >= 1.0:
			_t = -1.0
			if _look:
				_look.transform = Transform3D()
	_scan -= dt
	if _scan <= 0.0:
		_scan = 0.12
		var who := _holder()
		_aim = _seen(who) if who else {}
		_point()

func _seen(who: Node3D) -> Dictionary:
	var ray: Array = who.call("aim_ray")
	return _mod().call("find", ray[0], (ray[0] as Vector3) + (ray[1] as Vector3).normalized() * REACH) if _mod() else {}

# A few words where the glass was, because you can't see glass that isn't there.
func _point() -> void:
	if _aim.is_empty():
		if _sign:
			_sign.visible = false
		return
	if _sign == null:
		_sign = Label3D.new()
		_sign.top_level = true
		_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sign.no_depth_test = true
		_sign.fixed_size = true
		_sign.pixel_size = 0.0011
		_sign.font_size = 30
		_sign.outline_size = 8
		_sign.modulate = Color(0.75, 0.93, 1.0)
		add_child(_sign)
	_sign.visible = true
	_sign.text = "Left click: straighten it" if _aim.has("fix") else "Left click: fix the lock" if _aim.has("lock") else "Left click: knock out the dent" if _aim.has("dents") else "Left click: put the glass back" if int(_aim.state) >= 2 else "Left click: fix the cracks"
	_sign.global_position = _aim.at

func _tap() -> void:
	var who := _holder()
	var hit := _seen(who) if who else {}
	if hit.is_empty():
		return
	_mod().call("tap", hit)
	_scan = 0.0
