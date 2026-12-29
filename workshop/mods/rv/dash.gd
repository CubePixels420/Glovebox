extends Node
# The RV's gauges, warning lights, interior lamps, wipers and the step under the door.

const Model := preload("model.gd")
const FAR := 60.0
# switch: [where (drawing), how far, how bright, lenses]
const ROOMS := {
	"SwitchLiving": [Vector3(0, 0.45, 2.62), 4.2, 1.5, ["Lamp_ceiling_living_lens"]], "SwitchKitchen": [Vector3(0, -1.27, 2.62), 3.6, 1.3, ["Lamp_ceiling_kitchen_lens"]],
	"SwitchBath": [Vector3(0.76, -1.72, 2.6), 2.2, 1.0, ["Lamp_ceiling_bath_lens"]], "SwitchBed": [Vector3(0, -2.62, 2.6), 3.2, 1.2, ["Lamp_ceiling_bed_lens"]],
	"SwitchPorch": [Vector3(1.38, -0.74, 2.0), 4.0, 1.4, ["Porch_lamp_lens"]], "DomeLampLens": [Vector3(0, 1.6, 1.88), 2.4, 0.9, ["DomeLampLens"]],
	"Lamp_read_dinette_lens": [Vector3(-0.88, 0.98, 1.80), 1.7, 0.8, ["Lamp_read_dinette_lens"]], "Lamp_read_bed_lens": [Vector3(-0.88, -3.24, 1.84), 1.6, 0.7, ["Lamp_read_bed_lens"]],
	"Lamp_read_bed2_lens": [Vector3(0.88, -3.24, 1.84), 1.6, 0.7, ["Lamp_read_bed2_lens"]], "Lamp_read_bunk_lens": [Vector3(-0.88, 2.0, 2.38), 1.6, 0.7, ["Lamp_read_bunk_lens"]] }
const NEEDLES := { "Needle_Speed": 4.712, "Needle_Rpm": 4.712, "Needle_Fuel": 2.094, "Needle_Temp": 2.094, "Needle_Oil": 2.094 }

static var _glows := {}

var car: RigidBody3D
var fit: Node3D
var _n := {}
var _rest := {}
var _now := {}
var _lamps := {}
var _hubs: Array = []
var _t := 0.0
var _slow := 0.0
var _power := false
var _wipe := 0.0
var _lit := {}
var _doors := 0.0
var _step := 0.0

func _find(n: String) -> Node3D:
	if not _n.has(n):
		_n[n] = car.find_child(n, true, false)
		if _n[n]:
			_rest[n] = (_n[n] as Node3D).transform
	return _n[n]

func _ready() -> void:
	for n: String in ["EntryStep", "GearLever", "IgnitionKey", "LightSwitch", "WiperL", "WiperR", "Hub_FL", "Hub_FR"] + NEEDLES.keys():
		_find(n)
	for k: String in ROOMS:
		var r: Array = ROOMS[k]
		var l := OmniLight3D.new()
		l.name = "RvLamp_" + k
		l.light_color = Color(1.0, 0.86, 0.64)
		l.omni_range = r[1]
		l.light_energy = float(r[2]) * 0.5
		l.omni_attenuation = 1.3
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 30.0
		l.distance_fade_length = 8.0
		l.visible = false
		car.add_child(l)
		l.position = car.at(r[0].x, r[0].y, r[0].z)
		_lamps[k] = l
	for w: Node3D in car.find_children("Wheel?", "Node3D", false, false):
		if w.get_meta(&"tld_wheel", "") in ["FL", "FR"]:
			_hubs.append([_find("Hub_" + str(w.get_meta(&"tld_wheel"))), w])
	# The handbrake sits on the engine cover and goes along when that slides back.
	var hb := car.get_node_or_null(^"Body/HandBrakeRot") as Node3D
	if hb:
		var home := hb.position
		fit.connect("changed", func(what: String, t: float) -> void:
			if what == "Doghouse":
				hb.position = home + Vector3(0, 0, 0.38 * t))
	_budget()

# Small things inside don't have to be drawn from far away.
func _budget() -> void:
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if not m.has_meta(&"tld_no_wear") or m.name == "BodyOut" or str(m.name).begins_with("Cradle"):
			continue
		var at := (car.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
		var inside: bool = AABB(car.at(-1.13, 2.5, 0.6), Vector3(2.26, 2.4, 6.0)).encloses(at)
		var big := at.size.length()
		if m.name == "BodyIn":
			m.visibility_range_end = 70.0
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif inside:
			m.visibility_range_end = clampf(big * 30.0, 9.0, 34.0)
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif big < 0.6:
			m.visibility_range_end = clampf(big * 160.0, 25.0, 120.0)
			if big < 0.3:
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _glow(c: Color, e: float) -> StandardMaterial3D:
	var k := "%s%.2f" % [c.to_html(), e]
	if not _glows.has(k):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
		_glows[k] = m
	return _glows[k]

func _light(n: String, on: bool, c := Color(1.0, 0.86, 0.64), e := 2.0) -> void:
	if _lit.get(n) == on:
		return
	_lit[n] = on
	var m := _find(n) as MeshInstance3D
	if m:
		m.material_override = _glow(c, e) if on else null

func _turn(n: String, angle: float) -> void:
	var node := _find(n)
	if node == null or absf(float(_now.get(n, 0.0)) - angle) < 0.0005:
		return
	_now[n] = angle
	var a: Array = Model.moves[n].axis
	var r: Transform3D = _rest[n]
	node.transform = Transform3D(Basis(Vector3(a[0], a[1], a[2]).normalized(), angle) * r.basis, r.origin)

func _process(dt: float) -> void:
	_t -= dt
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var d := cam.global_position.distance_squared_to(car.global_position)
	if d > FAR * FAR:
		if _t > 0.0:
			return
		_t = 0.5
	_slow -= dt
	if _slow <= 0.0:
		_slow = 0.15
		_lights()
	if d > FAR * FAR:
		return
	for h: Array in _hubs:
		if is_instance_valid(h[0]) and is_instance_valid(h[1]):
			_hub(h[0], h[1])
	# The step comes out when the house door opens.
	var door := 0.0
	var moved := 0.0
	for o in car.get("openings"):
		moved += float(o.amount)
		if str(o.name) == "Housedoor":
			door = 1.0 if o.amount > 0.03 else 0.0
	if moved != _doors:
		_doors = moved
		fit.call("doors_moved")
	_step = move_toward(_step, door, dt * 1.6)
	_turn("EntryStep", PI * _step)
	if d > 144.0:
		return
	var ign: bool = car.get("ignition")
	var e := 1.0 - exp(-dt * 8.0)
	_needle("Needle_Speed", absf(float(car.call("forward_speed"))) * 3.6 / 160.0, e)
	_needle("Needle_Rpm", float(car.get("rpm")) / 6000.0 if ign else 0.0, e)
	_needle("Needle_Fuel", float(car.get("fuel")) / maxf(float(car.get("fuel_cap")), 1.0) if ign else 0.0, e)
	_needle("Needle_Temp", (float(car.get("engine_temp")) - 30.0) / 100.0 if ign else 0.0, e)
	_needle("Needle_Oil", (0.35 + 0.35 * clampf(float(car.get("rpm")) / 3000.0, 0.0, 1.0)) * clampf(float(car.get("oil")) / 2.0, 0.0, 1.0) if car.get("engine_on") == true else 0.0, e)
	_turn("GearLever", lerpf(float(_now.get("GearLever", 0.0)), -0.38 if int(car.get("gear")) != 0 else 0.0, e))
	_turn("IgnitionKey", 1.4 if ign else 0.0)
	_turn("LightSwitch", 0.9 * float(car.get("light_mode")) if car.get("lights_on") == true else 0.0)
	# Wipers.
	if fit.call("is_on", "WiperSwitch") and _power or _wipe > 0.02:
		_wipe = fmod(_wipe + dt * 0.75, 1.0) if fit.call("is_on", "WiperSwitch") and _power else maxf(_wipe - dt, 0.0)
		var a := (0.5 - 0.5 * cos(_wipe * TAU)) * 1.4
		_turn("WiperL", a)
		_turn("WiperR", a)

func _hub(h: Node3D, w: Node3D) -> void:
	var model := w.get_node_or_null(^"Model") as Node3D
	if model == null:
		return
	var at := car.global_transform.affine_inverse() * model.global_position
	var o: Transform3D = _rest[h.name]
	h.transform = h.get_parent().global_transform.affine_inverse() * car.global_transform * Transform3D(Basis(Vector3.UP, float(car.get("steer"))), Vector3(o.origin.x, at.y, at.z))

func _needle(n: String, t: float, e: float) -> void:
	_turn(n, lerpf(float(_now.get(n, 0.0)), clampf(t, 0.0, 1.03) * float(NEEDLES[n]), e))

func _lights() -> void:
	_power = car.call("has_power") == true
	for k: String in _lamps:
		var on: bool = _power and fit.call("is_on", k)
		(_lamps[k] as Light3D).visible = on
		for n: String in ROOMS[k][3]:
			_light(n, on)
	var lights: bool = _power and car.get("lights_on") == true
	_light("Clearance_front_lens", lights, Color(1.0, 0.5, 0.08), 1.6)
	_light("Clearance_rear_lens", lights, Color(1.0, 0.07, 0.03), 1.4)
	_light("Side_markers_amber_lens", lights, Color(1.0, 0.5, 0.08), 1.4)
	_light("Side_markers_red_lens", lights, Color(1.0, 0.07, 0.03), 1.2)
	_light("InstrumentLampLens", lights, Color(1.0, 0.8, 0.5), 1.2)
	var back: bool = _power and int(car.get("gear")) < 0 and car.get("engine_on") == true
	_light("LensReverseL", back, Color(1.0, 0.97, 0.9), 2.5)
	_light("LensReverseR", back, Color(1.0, 0.97, 0.9), 2.5)
	var ign: bool = car.get("ignition") == true and _power
	var run: bool = car.get("engine_on") == true
	_light("Warn_Battery", ign and not run, Color(1.0, 0.12, 0.05), 3.0)
	_light("Warn_Oil", ign and (not run or float(car.get("oil")) < 1.5), Color(1.0, 0.12, 0.05), 3.0)
	_light("Warn_Engine", ign and float(car.get("engine_temp")) > 115.0, Color(1.0, 0.5, 0.05), 3.0)
	_light("Warn_HighBeam", lights and int(car.get("light_mode")) == 2, Color(0.2, 0.45, 1.0), 3.0)
