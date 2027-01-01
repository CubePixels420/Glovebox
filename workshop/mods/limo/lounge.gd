extends Node3D
# The lights in the back, the window to the driver, and the little television. Everybody sees the same, and it's saved with the car.

const Button_ := preload("button.gd")
const COLORS := [Color(0, 0, 0), Color(1.0, 0.72, 0.42), Color(0.55, 0.12, 1.0), Color(0.10, 0.30, 1.0), Color(1.0, 0.10, 0.45), Color(0.10, 1.0, 0.35), Color(1, 1, 1)]
const NAMES := ["off", "warm", "purple", "blue", "pink", "green", "party"]
const CLICK := "res://assets/shared/sounds/collide08.ogg"
const DOWN := 0.345          # m, how far the window goes

var car: Node3D
var color := 1
var open := false
var _until := 0
var _pane: Node3D
var _pane_y := 0.0
var _at := 0.0
var _knob: Node3D
var _glow: StandardMaterial3D
var _white: StandardMaterial3D
var _star: StandardMaterial3D
var _lamps: Array[OmniLight3D] = []
var _tv: Label3D
var _low: Label3D
var _t := 0.0
var _time := 0.0
var _shown := -1
var _b_light: Node3D
var _b_glass: Node3D

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	var body := car.get_node(^"Body")
	_pane = body.get_node_or_null(^"PartGlass")
	_knob = body.get_node_or_null(^"Knob")
	_glow = _own(body, ["Glow"])
	_white = _own(body, ["FridgeGlow", "OperaGlow_R", "OperaGlow_L"])
	_star = _own(body, ["Stars"])
	for z: float in [0.75, 1.65]:
		var l := OmniLight3D.new()
		l.position = Vector3(0.0, 0.62, z)
		l.omni_range = 1.5
		l.light_specular = 0.2
		l.distance_fade_enabled = true
		l.distance_fade_begin = 25.0
		l.distance_fade_length = 10.0
		add_child(l)
		_lamps.append(l)
	_tv = _label(Vector3(0.0, 0.262, 0.3425), 74)
	_low = _label(Vector3(0.0, 0.142, 0.3425), 24)
	_b_light = _button(Vector3(0.465, 0.316, 1.138), func() -> void: be((color + 1) % COLORS.size(), open))
	_b_glass = _button(Vector3(0.465, 0.316, 1.182), func() -> void: be(color, not open))
	# The driver has one too, behind his head he can't reach the other.
	var b := _button(Vector3(-0.38, 0.60, 0.27), func() -> void: be(color, not open))
	b.reach = 0.10
	b.text = "Window to the back"
	_paint()

func _button(at: Vector3, press: Callable) -> Node3D:
	var b := Button_.new()
	b.position = at
	b.press = press
	b.reach = 0.021
	add_child(b)
	return b

func _own(body: Node, names: Array) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.emission_enabled = true
	m.albedo_color = Color(0.05, 0.05, 0.05)
	for n: String in names:
		var i := body.get_node_or_null(NodePath(n)) as MeshInstance3D
		if i:
			i.set_surface_override_material(0, m)
			i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m

func _label(at: Vector3, size: int) -> Label3D:
	var l := Label3D.new()
	l.position = at
	l.pixel_size = 0.0012
	l.font_size = size
	l.outline_size = 0
	l.modulate = Color(0.72, 0.86, 1.0)
	l.shaded = false
	l.double_sided = false
	l.visibility_range_end = 8.0
	add_child(l)
	return l

func be(c: int, o: bool) -> void:
	color = clampi(c, 0, COLORS.size() - 1)
	open = o
	_until = Time.get_ticks_msec() + 900
	for k in get_children():
		if k.has_method("take_control"):
			k.call("take_control")
	_click()

func _click() -> void:
	if not ResourceLoader.exists(CLICK):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load(CLICK)
	p.pitch_scale = 3.0
	p.volume_db = -16.0
	p.max_distance = 6.0
	add_child(p)
	p.position = Vector3(0.465, 0.31, 1.15)
	p.finished.connect(p.queue_free)
	p.play()

func get_net_state() -> Array:
	return [color, open]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() >= 2 and Time.get_ticks_msec() >= _until:
		color = clampi(int(s[0]), 0, COLORS.size() - 1)
		open = s[1] == true

func save_data() -> Dictionary:
	return { color = color, open = open }

func load_data(d: Dictionary) -> void:
	color = clampi(int(d.get("color", 1)), 0, COLORS.size() - 1)
	open = d.get("open", false) == true

func _powered() -> bool:
	var b := car.get_node_or_null(^"Battery")
	return b == null or not "mounted" in b or b.mounted

func _paint() -> void:
	var on := color > 0 and _powered()
	var c: Color = COLORS[color] if on else Color.BLACK
	if color == COLORS.size() - 1 and on:
		c = Color.from_hsv(fposmod(_time * 0.12, 1.0), 0.95, 1.0)
	_glow.emission = c
	_glow.emission_energy_multiplier = 2.2
	_white.emission = Color(1.0, 0.86, 0.66) if on else Color.BLACK
	_white.emission_energy_multiplier = 0.9
	_star.emission = Color(0.85, 0.92, 1.0) if on else Color.BLACK
	_star.emission_energy_multiplier = 2.5
	for l in _lamps:
		l.visible = on
		l.light_color = c.lerp(Color.WHITE, 0.15)
		l.light_energy = 0.45
	_tv.visible = on
	_low.visible = on

func _process(dt: float) -> void:
	_time += dt
	if _pane:
		_at = move_toward(_at, 1.0 if open else 0.0, dt / 1.6)
		_pane.position.y = _pane_y - DOWN * smoothstep(0.0, 1.0, _at)
	_t -= dt
	var party := color == COLORS.size() - 1
	if _t > 0.0 and color == _shown and not party:
		return
	if _t <= 0.0:
		_t = 0.25
		var g := get_node_or_null(^"/root/Core")
		_tv.text = "%d km/h" % roundi(car.linear_velocity.length() * 3.6) if g else ""
		_low.text = tr("Driver: %s") % _driver()
		_b_light.text = tr("Lights: %s") % tr(NAMES[color])
		_b_glass.text = "Raise the window to the driver" if open else "Lower the window to the driver"
		if _knob:
			_knob.rotation.y = -0.6 * color
	_shown = color
	_paint()

func _driver() -> String:
	var d: Variant = car.call("driver")
	if not is_instance_valid(d):
		return tr("nobody")
	var net := get_node_or_null(^"/root/Net")
	var e: Variant = net.call("entity_of", d) if net and bool(net.call("is_online")) else null
	if e != null and int(e.player_peer) != 0:
		return str(net.call("player_name_of", int(e.player_peer)))
	return tr("you") if d.get("remote") != true else "?"
