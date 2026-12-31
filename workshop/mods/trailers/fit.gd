extends Node3D
# What opens on a trailer apart from its gate and its door: the roller door of the box, the lid of the tool box, and the light in the
# camper. Everybody sees the same, and it's saved.

const Button_ := preload("button.gd")
const ROLL := "res://assets/shared/sounds/collide08.ogg"

var car: Node3D
var door := false
var lid := false
var lamp := false
var _until := 0
var _same := 0.0
var _door_at := 0.0
var _lid_at := 0.0
var _b_door: Node3D
var _b_lid: Node3D
var _b_lamp: Node3D
var _light: OmniLight3D
var _porch: OmniLight3D
var _glow: StandardMaterial3D

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	if car.get("what") == "C":
		_b_lamp = _button(Vector3(0.90, 1.42, 0.755), 0.06, func() -> void: be(door, lid, not lamp))
		_light = _omni(Vector3(0.0, 2.05, 0.60), 3.2, 0.9)
		_porch = _omni(Vector3(1.15, 1.80, 0.84), 3.0, 0.7)
		_glow = StandardMaterial3D.new()
		_glow.albedo_color = Color(0.95, 0.87, 0.66)
		_glow.emission = Color(1.0, 0.80, 0.50)
		for n: String in ["CamperLamp", "CamperPorch"]:
			var m := car.get_node_or_null(NodePath("Body/" + n)) as MeshInstance3D
			if m:
				m.set_surface_override_material(0, _glow)
	else:
		_b_door = _button(Vector3.ZERO, 0.28, func() -> void: be(not door, lid, lamp))
		_b_lid = _button(Vector3(0.0, 0.74, -1.10), 0.16, func() -> void: be(door, not lid, lamp))

func _button(at: Vector3, reach: float, press: Callable) -> Node3D:
	var b := Button_.new()
	b.position = at
	b.reach = reach
	b.press = press
	add_child(b)
	return b

func _omni(at: Vector3, far: float, much: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = at
	l.omni_range = far
	l.light_energy = much
	l.light_color = Color(1.0, 0.82, 0.58)
	l.visible = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 40.0
	l.distance_fade_length = 15.0
	add_child(l)
	return l

func be(d: bool, l: bool, on: bool) -> void:
	door = d
	lid = l
	lamp = on
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func get_net_state() -> Array:
	return [door, lid, lamp]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() >= 3 and Time.get_ticks_msec() >= _until:
		door = s[0] == true
		lid = s[1] == true
		lamp = s[2] == true

func save_data() -> Dictionary:
	return { door = door, lid = lid, lamp = lamp }

func load_data(d: Dictionary) -> void:
	door = d.get("door", false) == true
	lid = d.get("lid", false) == true
	lamp = d.get("lamp", false) == true
	_door_at = float(door)
	_lid_at = float(lid)

func _process(dt: float) -> void:
	if _light:
		if _light.visible != lamp:
			_light.visible = lamp
			_porch.visible = lamp
			_glow.emission_enabled = lamp
			_click(_b_lamp.position, 3.0)
		_b_lamp.text = "Turn off the light" if lamp else "Turn on the light"
		return
	var sides := car.get_node_or_null(^"TrailerSides")
	var nose := car.get_node_or_null(^"TrailerNose")
	_same -= dt
	if _same <= 0.0:
		_same = 0.7
		_paint([sides, nose])
	var box: bool = sides != null and sides.call("kind") == "Box"
	var tools: bool = nose != null and nose.call("kind") == "Tools"
	var d := move_toward(_door_at, float(door and box), dt / 1.1)
	var l := move_toward(_lid_at, float(lid and tools), dt / 0.5)
	if d != _door_at and (_door_at == 0.0 or d == 1.0 or d == 0.0):
		_click(Vector3(0, 1.0, float(sides.call("get", "position").z) + 1.6), 0.8)
	if l != _lid_at and (_lid_at == 0.0 or l == 0.0):
		_click(_b_lid.position, 1.4)
	_door_at = d
	_lid_at = l
	_b_door.on = box
	_b_lid.on = tools
	if box:
		var bed: Array = sides.BED[car.get("what")]
		var top: float = 0.50 + float(bed[3]) - 0.16
		for m: Node3D in sides.find_children("%s_BoxDoor*" % car.get("what"), "MeshInstance3D", true, false):
			m.scale.y = lerpf(1.0, 0.045, _door_at)      # rolled up under the roof
		_b_door.position = Vector3(0, lerpf(0.72, top - 0.05, _door_at), float(bed[2]) - 0.01)
		_b_door.text = "Close the box" if door else "Open the box"
		var s: CollisionShape3D = sides.call("door")
		if s and s.disabled != (_door_at > 0.5):
			s.disabled = _door_at > 0.5
	if tools:
		for m: Node3D in nose.find_children("N_ToolsLid*", "MeshInstance3D", true, false):
			m.rotation.x = 1.75 * smoothstep(0.0, 1.0, _lid_at)
		_b_lid.text = "Close the tool box" if lid else "Open the tool box"
		var s: CollisionShape3D = nose.call("door")
		if s and s.disabled != (_lid_at > 0.3):
			s.disabled = _lid_at > 0.3

# The parts have the color of the trailer they're on.
func _paint(on: Array) -> void:
	var body := car.get_node_or_null(^"Body")
	var like: MeshInstance3D = null
	for c in body.get_children() if body else []:
		if c is MeshInstance3D and str((c.get_meta(&"tld_cond", [""]) as Array)[0]).ends_with("p_paint"):
			like = c
			break
	var m := like.get_active_material(0) if like else null
	if m == null:
		return
	for p: Variant in on:
		if not is_instance_valid(p) or not p.mounted:
			continue
		for g: MeshInstance3D in p.find_children("*", "MeshInstance3D", true, false):
			if g.has_meta(&"tld_cond") and str((g.get_meta(&"tld_cond") as Array)[0]).ends_with("p_paint") and g.get_surface_override_material(0) != m:
				g.set_surface_override_material(0, m)

func _click(at: Vector3, pitch: float) -> void:
	if not ResourceLoader.exists(ROLL):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load(ROLL)
	p.pitch_scale = pitch
	p.volume_db = -10.0
	p.max_distance = 20.0
	add_child(p)
	p.position = at
	p.finished.connect(p.queue_free)
	p.play()
