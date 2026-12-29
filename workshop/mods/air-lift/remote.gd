extends RigidBody3D
# The remote for the air lift. Hold it: scroll picks the wheels, the left mouse button lifts, the right one lowers.

const Lift := preload("lift.gd")
const DIR := "res://glovebox/mods/air-lift/"
const FAR := 40.0
const CLICK := "res://assets/shared/sounds/radiobutton.ogg"

static var _model: Node3D
static var _tried := false

var pick := 0
var _dir := 0
var _low := 0.0              # how long down has been held with the car all the way down
var _lift: Node              # the car it's working on
var _t := 0.0
var _text: Label3D
var _lamps := {}
var _keys := {}
var _rest := {}
var _on_mat: StandardMaterial3D
var _shown := ""
var _hint := 0

static func model() -> Node3D:
	if not _tried:
		_tried = true
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "remote.glb"), "", st) == OK:
			_model = doc.generate_scene(st) as Node3D
	return _model

func _init() -> void:
	name = "LiftRemote"
	mass = 0.4
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.74, 0.74)
	c.depth = 0.36
	c.use_rotation = true
	c.rotation_degrees = Vector3(-8, -14, 0)
	add_child(c)
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.084, 0.16, 0.034)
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
		var n := str(v.name)
		if n.begins_with("Led"):
			_lamps[n.substr(3)] = v
		elif n in ["Up", "Down", "Knob"]:
			_keys[n] = v
			_rest[n] = v.transform
	_on_mat = StandardMaterial3D.new()
	_on_mat.albedo_color = Color(1.0, 0.35, 0.10)
	_on_mat.emission_enabled = true
	_on_mat.emission = Color(1.0, 0.30, 0.06)
	_on_mat.emission_energy_multiplier = 2.2
	_text = Label3D.new()
	_text.position = Vector3(0, 0.050, 0.0174)
	_text.pixel_size = 0.00016
	_text.font_size = 56
	_text.outline_size = 0
	_text.line_spacing = -8.0
	_text.modulate = Color(0.55, 1.0, 0.62)
	_text.shaded = false
	_text.visibility_range_end = 6.0
	add_child(_text)
	_show()

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: air lift remote"

# The player on this machine who holds it.
func _holder() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			var it := p.get_node_or_null(^"Interactor")
			if it and is_same(it.get("held"), self):
				return p as Node3D
	return null

# The car you sit in, else the one you look at, else the last one, else the nearest.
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
	if is_instance_valid(_lift) and _lift.has_any() and (_lift.car as Node3D).global_position.distance_to(who.global_position) < FAR:
		return _lift
	var best: Node = null
	var near := FAR
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var d := (c as Node3D).global_position.distance_to(who.global_position)
		if d < near and _of(c):
			near = d
			best = _of(c)
	return best

static func _of(c: Object) -> Node:
	var l := (c as Node).get_node_or_null(^"AirLift") if c is Node else null
	return l if l and l.has_any() else null

func _input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not is_inside_tree() or not Core.mouse_should_be_captured() or _holder() == null:
		return
	var b := event as InputEventMouseButton
	match b.button_index:
		MOUSE_BUTTON_LEFT:
			_dir = 1 if b.pressed else 0
		MOUSE_BUTTON_RIGHT:
			_dir = -1 if b.pressed else 0
			for a: StringName in InputMap.get_actions():
				if str(a).contains("zoom") and Input.is_action_pressed(a):
					Input.action_release(a)
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if b.pressed and is_instance_valid(_lift):
				pick += -1 if b.button_index == MOUSE_BUTTON_WHEEL_UP else 1
				_click()
		_:
			return
	if b.pressed and b.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_click()
	get_viewport().set_input_as_handled()

func _click() -> void:
	if ResourceLoader.exists(CLICK):
		var p := AudioStreamPlayer3D.new()
		p.stream = load(CLICK)
		p.max_distance = 8.0
		p.volume_db = -8.0
		add_child(p)
		p.finished.connect(p.queue_free)
		p.play()

func _physics_process(dt: float) -> void:
	var who := _holder()
	if who == null:
		if _dir != 0 or _lift:
			_dir = 0
			_lift = null
			_show()
		return
	if not Core.mouse_should_be_captured():
		_dir = 0
	_t -= dt
	if _t <= 0.0 and _dir == 0 or not is_instance_valid(_lift):
		_t = 0.2
		_lift = _find(who)
		if _hint == 0:
			_hint = 1
			get_node(^"/root/Core").call("toast", "Air lift: scroll picks the wheels, left mouse button up, right mouse button down. Hold down for two seconds at 0 to slam it." if _lift else "No car with an air lift near you. Put one on from Glovebox > Tools > Air lift.")
	if _lift:
		var g: Array = _lift.groups()
		if not g.is_empty():
			pick = posmod(pick, g.size())
			if _dir != 0:
				_lift.move(g[pick][1], _dir * Lift.RATE * dt)
			# Keep holding down at zero for two seconds and it slams.
			var h: float = _lift.height(g[pick][1])
			_low = _low + dt if _dir < 0 and absf(h) < 0.0015 else 0.0
			if _low >= 2.0:
				_low = 0.0
				_lift.slam(g[pick][1])
				_click()
	_show()

func _show() -> void:
	var t := "-- --"
	var lit := []
	if is_instance_valid(_lift):
		var g: Array = _lift.groups()
		if not g.is_empty():
			var now: Array = g[posmod(pick, g.size())]
			var h: float = _lift.height(now[1])
			t = "%s\n%s" % [now[0], "SLAMMED" if h < -0.01 else "SLAM..." if _low > 0.3 else "%d cm" % roundi(h * 100.0)]
			for i: int in now[1]:
				var b: Node = _lift.bags[i]
				lit.append(("F" if _lift.is_front(b) else "R") + ("L" if b.side < 0.0 else "R"))
	var all := "%s %s %d" % [t, lit, _dir]
	if all == _shown or _text == null:
		return
	_shown = all
	_text.text = t
	for n: String in _lamps:
		(_lamps[n] as MeshInstance3D).material_override = _on_mat if n in lit else null
	for n: String in ["Up", "Down"]:
		if _keys.has(n):
			var down := _dir == (1 if n == "Up" else -1)
			(_keys[n] as Node3D).transform = (_rest[n] as Transform3D).translated(Vector3(0, 0, -0.0022 if down else 0.0))
	if _keys.has("Knob"):
		(_keys.Knob as Node3D).transform = (_rest.Knob as Transform3D).rotated_local(Vector3.RIGHT, pick * 0.5)
