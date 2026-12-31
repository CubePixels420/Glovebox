extends RefCounted
# Everything that moves on the plane apart from the wheels and the propeller: needles, yokes, throttle and pedals in the cabin, the
# ailerons, the elevator and the rudder outside, the legs, and the little wheel at the tail that steers.

const DIR := "res://glovebox/mods/plane/"
const FAR := 25.0            # metres. Nobody sees the needles from further off
# needle: [what it shows, its scale from, to, the angle there and there in degrees, clockwise from the top]
const DIALS := {
	"Needle_1": ["rpm", 0.0, 3000.0, -135.0, 135.0], "Needle_2": ["speed", 0.0, 400.0, -135.0, 135.0], "Needle_3": ["height", 0.0, 1500.0, -135.0, 135.0],
	"Needle_4": ["fuel", 0.0, 1.0, -80.0, 80.0], "Needle_5": ["temp", 0.0, 150.0, -135.0, 135.0], "Needle_6": ["climb", -15.0, 15.0, -240.0, 60.0] }

static var _faces: Texture2D
static var _dark: StandardMaterial3D
static var _light: StandardMaterial3D
static var _warn: StandardMaterial3D

var plane: Node3D
var _parts := {}             # name: [node, how it was]
var _at := {}                # needle: where it is now
var _dial: MeshInstance3D
var _lamp: MeshInstance3D
var _stick := Vector3.ZERO   # to the right, nose up, rudder to the right
var _gas := 0.0
var _lit := -1
var _red := -1
var _t := 0.0
var _legs: Array = []        # [leg, wheel, how high the wheel was, side]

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

func setup(p: Node3D, body: Node3D) -> void:
	plane = p
	if _dark == null:
		_dark = _mat(0.0)
		_light = _mat(0.9)
		_warn = StandardMaterial3D.new()
		_warn.albedo_color = Color(0.9, 0.08, 0.04)
		_warn.emission_enabled = true
		_warn.emission = Color(1.0, 0.10, 0.04)
		_warn.emission_energy_multiplier = 3.0
	for n: String in DIALS.keys() + ["Yoke_L", "Yoke_R", "Throttle", "Pedal_L1", "Pedal_L2", "Pedal_R1", "Pedal_R2", "Aileron_L", "Aileron_R", "Elevator", "Rudder", "Leg_L", "Leg_R", "TailFork"]:
		var q := body.find_child(n, true, false) as Node3D
		if q:
			_parts[n] = [q, q.transform]
	for n: String in DIALS:
		_at[n] = clampf(0.0, float(DIALS[n][1]), float(DIALS[n][2]))
	_dial = body.find_child("Gauges", true, false) as MeshInstance3D
	_lamp = body.find_child("Lamp_Warn", true, false) as MeshInstance3D
	if _dial:
		_dial.material_override = _dark

func show_it(dt: float) -> void:
	if not is_instance_valid(plane) or not plane.is_inside_tree():
		return
	var cam := plane.get_viewport().get_camera_3d()
	var d := cam.global_position.distance_to(plane.global_position) if cam else 0.0
	if d > 300.0:
		return
	_t = fmod(_t + dt, 1000.0)
	var s: Vector3 = plane.get("held")
	_stick = _stick.lerp(s, 1.0 - exp(-dt * 9.0))
	# Outside.
	_tip("Aileron_L", Basis(Vector3.RIGHT, _stick.x * 0.38))          # to the right: the left one goes down
	_tip("Aileron_R", Basis(Vector3.RIGHT, -_stick.x * 0.38))
	_tip("Elevator", Basis(Vector3.RIGHT, -_stick.y * 0.42))
	_tip("Rudder", Basis(Vector3.UP, _stick.z * 0.45))
	_stand()
	if d > FAR or plane.get("burnt") == true:
		return
	var power: bool = plane.get("engine_on") == true or plane.get("starting") == true
	for n: String in DIALS:
		if _parts.has(n):
			_needle(n, DIALS[n], power, dt)
	_gas = lerpf(_gas, float(plane.get("gas")), 1.0 - exp(-dt * 8.0))
	for n: String in ["Yoke_L", "Yoke_R"]:
		_tip(n, Basis(Vector3.BACK, -_stick.x * 1.15), Vector3(0, 0, 0.075 * _stick.y))
	_tip("Throttle", Basis(), Vector3(0, 0, -0.045 * _gas))
	for q: Array in [["Pedal_L1", 1.0], ["Pedal_R1", 1.0], ["Pedal_L2", -1.0], ["Pedal_R2", -1.0]]:
		_tip(q[0], Basis(Vector3.RIGHT, float(q[1]) * _stick.z * 0.30))
	var lit := 1 if power or plane.get("lights_on") == true and bool(plane.call("has_power")) else 0
	if _dial and lit != _lit:
		_lit = lit
		_dial.material_override = _light if lit == 1 else _dark
	# Low fuel: first it's on, then it blinks, then it blinks fast. Too slow in the air it flickers.
	var watch: Variant = plane.get("fuel_watch")
	var low: int = watch.get("level") if is_instance_valid(watch) else 0
	if plane.get("stalls") == true:
		low = 3
	var red := 1 if power and low > 0 and (low == 1 or fmod(_t, 0.7 if low == 2 else 0.3) < (0.4 if low == 2 else 0.17)) else 0
	if _lamp and red != _red:
		_red = red
		_lamp.material_override = _warn if red == 1 else null

# The legs give way under the wheels, and the tail wheel turns when it steers.
func _stand() -> void:
	if _legs.is_empty():
		for w: Node3D in plane.get("wheels"):
			var c: Vector3 = w.get_meta(&"centre", w.position)
			_legs.append(["TailFork" if c.z > 2.0 else "Leg_L" if c.x < 0.0 else "Leg_R", w, c])
	for l: Array in _legs:
		var w := l[1] as Node3D
		if not is_instance_valid(w):
			continue
		if l[0] == "TailFork":
			_tip(l[0], Basis(Vector3.UP, float(plane.get("steer"))), Vector3(0, w.position.y - (l[2] as Vector3).y, 0))
		else:
			_tip(l[0], Basis(Vector3.BACK, clampf((w.position.y - (l[2] as Vector3).y) / 0.78, -0.3, 0.3) * signf((l[2] as Vector3).x)))

func _needle(n: String, d: Array, power: bool, dt: float) -> void:
	var v := 0.0
	# Fuel and heat need electricity, the others don't.
	if power or not d[0] in ["fuel", "temp"]:
		v = float(plane.call("gauge", d[0]))
	v = clampf(v if is_finite(v) else 0.0, float(d[1]), float(d[2]))
	var now := lerpf(float(_at[n]), v, 1.0 - exp(-dt * 6.0))
	_at[n] = now
	var a := deg_to_rad(remap(now, d[1], d[2], d[3], d[4]))
	if d[0] == "rpm" and now > 400.0:           # it never stands quite still
		a += sin(_t * 31.0) * 0.012
	var p: Array = _parts[n]
	if is_instance_valid(p[0]):
		(p[0] as Node3D).transform = (p[1] as Transform3D) * Transform3D(Basis(Vector3.BACK, -a), Vector3.ZERO)

# Turned about its hinge, in the plane's directions.
func _tip(n: String, turn: Basis, by := Vector3.ZERO) -> void:
	if _parts.has(n) and is_instance_valid(_parts[n][0]):
		var x: Transform3D = _parts[n][1]
		(_parts[n][0] as Node3D).transform = Transform3D(turn * x.basis, x.origin + by)
