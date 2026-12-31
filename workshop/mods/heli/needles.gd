extends RefCounted
# Everything that moves in the helicopter's cabin: needles, sticks, lever, pedals and the warning light. The dials are lit while it's running.
# Call setup() once with the helicopter and the scene of cabin.glb, then show_it() every frame.

const DIR := "res://glovebox/mods/heli/"
const FAR := 25.0            # metres. Nobody sees the needles from further off
# needle: [what it shows, its scale from, to, the angle there and there in degrees, clockwise from the top]
const DIALS := {
	"Needle_1": ["rotor", 0.0, 1.2, -135.0, 135.0], "Needle_2": ["speed", 0.0, 250.0, -135.0, 135.0], "Needle_3": ["height", 0.0, 500.0, -135.0, 135.0],
	"Needle_4": ["fuel", 0.0, 1.0, -80.0, 80.0], "Needle_5": ["temp", 0.0, 150.0, -135.0, 135.0], "Needle_6": ["climb", -10.0, 10.0, -240.0, 60.0] }
const LOW_ROTOR := 0.88

static var _faces: Texture2D
static var _dark: StandardMaterial3D
static var _light: StandardMaterial3D
static var _warn: StandardMaterial3D

var heli: Node3D
var _parts := {}             # name: [node, how it was]
var _at := {}                # needle: where it is now
var _dial: MeshInstance3D
var _lamp: MeshInstance3D
var _stick := Vector2.ZERO
var _lever := 0.0
var _lit := -1
var _red := -1
var _t := 0.0

static func _mat(glow: float) -> StandardMaterial3D:
	if _faces == null:
		var im := Image.load_from_file(DIR + "gauges.png")
		if im:
			im.generate_mipmaps()
			_faces = ImageTexture.create_from_image(im)
	var m := StandardMaterial3D.new()
	m.resource_name = "p_face"
	m.albedo_texture = _faces
	m.roughness = 0.75
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = Color(1.0, 0.72, 0.42)
		m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		m.emission_texture = _faces
		m.emission_energy_multiplier = glow
	return m

func setup(h: Node3D, cabin: Node3D) -> void:
	heli = h
	if _dark == null:
		_dark = _mat(0.0)
		_light = _mat(0.9)
		_warn = StandardMaterial3D.new()
		_warn.albedo_color = Color(0.9, 0.08, 0.04)
		_warn.emission_enabled = true
		_warn.emission = Color(1.0, 0.10, 0.04)
		_warn.emission_energy_multiplier = 3.0
	for n: String in DIALS.keys() + ["Cyclic_L", "Cyclic_R", "Collective_L", "Pedal_L1", "Pedal_L2", "Pedal_R1", "Pedal_R2"]:
		var p := cabin.find_child(n, true, false) as Node3D
		if p:
			_parts[n] = [p, p.transform]
	for n: String in DIALS:
		_at[n] = clampf(0.0, float(DIALS[n][1]), float(DIALS[n][2]))
	_dial = cabin.find_child("Gauges", true, false) as MeshInstance3D
	_lamp = cabin.find_child("Lamp_Warn", true, false) as MeshInstance3D
	if _dial:
		_dial.material_override = _dark

func _num(n: StringName) -> float:
	var v: Variant = heli.get(n)
	return float(v) if (v is float or v is int) and is_finite(float(v)) else 0.0

func show_it(dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree() or heli.get("burnt") == true:
		return
	var cam := heli.get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_squared_to(heli.global_position) > FAR * FAR:
		return
	_t = fmod(_t + dt, 1000.0)
	var power: bool = heli.get("engine_on") == true or heli.get("starting") == true
	for n: String in DIALS:
		if _parts.has(n):
			_needle(n, DIALS[n], power, dt)
	# Hands on the controls: they follow what's pressed, not at once.
	var s: Variant = heli.get("stick")
	_stick = _stick.lerp((s as Vector2).limit_length(1.5) if s is Vector2 else Vector2.ZERO, 1.0 - exp(-dt * 9.0))
	_lever = lerpf(_lever, clampf(_num(&"collective"), -1.0, 1.0), 1.0 - exp(-dt * 7.0))
	for n: String in ["Cyclic_L", "Cyclic_R"]:
		_tip(n, Basis(Vector3.BACK, -_stick.x * 0.13) * Basis(Vector3.RIGHT, _stick.y * 0.17))
	_tip("Collective_L", Basis(Vector3.RIGHT, 0.10 * _lever))
	for q: Array in [["Pedal_L1", 1.0], ["Pedal_R1", 1.0], ["Pedal_L2", -1.0], ["Pedal_R2", -1.0]]:
		_tip(q[0], Basis(Vector3.RIGHT, float(q[1]) * _stick.x * 0.30))
	var lit := 1 if power or heli.get("lights_on") == true and bool(heli.call("has_power")) else 0
	if _dial and lit != _lit:
		_lit = lit
		_dial.material_override = _light if lit == 1 else _dark
	# Low fuel: first it's on, then it blinks, then it blinks fast. The same when the rotor is too slow.
	var watch: Variant = heli.get("fuel_watch")
	var low: int = watch.get("level") if is_instance_valid(watch) else 0
	if heli.get("engine_on") == true and heli.has_method("gauge") and float(heli.call("gauge", "rotor")) < LOW_ROTOR:
		low = maxi(low, 2)
	var red := 1 if power and low > 0 and (low == 1 or fmod(_t, 0.7 if low == 2 else 0.3) < (0.4 if low == 2 else 0.17)) else 0
	if _lamp and red != _red:
		_red = red
		_lamp.material_override = _warn if red == 1 else null

func _needle(n: String, d: Array, power: bool, dt: float) -> void:
	var v := 0.0
	# Fuel and heat need electricity, the others don't.
	if heli.has_method("gauge") and (power or not d[0] in ["fuel", "temp"]):
		v = float(heli.call("gauge", d[0]))
	v = clampf(v if is_finite(v) else 0.0, float(d[1]), float(d[2]))
	var now := lerpf(float(_at[n]), v, 1.0 - exp(-dt * 6.0))
	_at[n] = now
	var a := deg_to_rad(remap(now, d[1], d[2], d[3], d[4]))
	if d[0] == "rotor" and now > 0.5:           # it never stands quite still
		a += sin(_t * 31.0) * 0.006
	var p: Array = _parts[n]
	if is_instance_valid(p[0]):
		(p[0] as Node3D).transform = (p[1] as Transform3D) * Transform3D(Basis(Vector3.BACK, -a), Vector3.ZERO)

# Turned about its foot, in the helicopter's directions.
func _tip(n: String, turn: Basis) -> void:
	if _parts.has(n) and is_instance_valid(_parts[n][0]):
		var x: Transform3D = _parts[n][1]
		(_parts[n][0] as Node3D).transform = Transform3D(turn * x.basis, x.origin)
