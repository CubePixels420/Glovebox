extends Node
# The SUV's needles, the gear lever and the white lamps at the back.

const RV := preload("res://glovebox/mods/rv/model.gd")
const NEEDLES := { "Needle_Speed": 4.712, "Needle_Rpm": 4.712, "Needle_Fuel": 2.094, "Needle_Temp": 2.094, "Needle_Oil": 2.094 }

var car: RigidBody3D
var _n := {}
var _rest := {}
var _now := {}
var _back: Array = []
var _lit := false
var _t := 0.0
static var _white: StandardMaterial3D

func _ready() -> void:
	for n: String in NEEDLES.keys() + ["GearLever"]:
		_n[n] = car.find_child(n, true, false)
		if _n[n]:
			_rest[n] = (_n[n] as Node3D).transform
	for s: String in ["L", "R"]:
		var m := car.find_child("reverse light " + s, true, false)
		if m:
			_back.append(m)
			m.set_meta(&"was", (m as MeshInstance3D).material_override)
	if _white == null:
		_white = StandardMaterial3D.new()
		_white.albedo_color = Color.WHITE
		_white.emission_enabled = true
		_white.emission = Color(1.0, 0.97, 0.9)
		_white.emission_energy_multiplier = 2.5

func _turn(n: String, to: float, e: float) -> void:
	var node := _n.get(n) as Node3D
	if node == null or not RV.moves.has(n):
		return
	var was: float = _now.get(n, 0.0)
	var angle := lerpf(was, to, e)
	if absf(angle - was) < 0.0004:
		return
	_now[n] = angle
	var a: Array = RV.moves[n].axis
	var r: Transform3D = _rest[n]
	node.transform = Transform3D(Basis(Vector3(a[0], a[1], a[2]).normalized(), angle) * r.basis, r.origin)

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.15
		var on: bool = car.call("has_power") == true and int(car.get("gear")) < 0 and car.get("engine_on") == true
		if on != _lit:
			_lit = on
			for m: MeshInstance3D in _back:
				m.material_override = _white if on else m.get_meta(&"was", null)
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_squared_to(car.global_position) > 100.0:
		return
	var ign: bool = car.get("ignition") == true
	var e := 1.0 - exp(-dt * 8.0)
	for q: Array in [["Needle_Speed", absf(float(car.call("forward_speed"))) * 3.6 / 160.0], ["Needle_Rpm", float(car.get("rpm")) / 6000.0 if ign else 0.0],
			["Needle_Fuel", float(car.get("fuel")) / maxf(float(car.get("fuel_cap")), 1.0) if ign else 0.0], ["Needle_Temp", (float(car.get("engine_temp")) - 30.0) / 100.0 if ign else 0.0],
			["Needle_Oil", (0.35 + 0.35 * clampf(float(car.get("rpm")) / 3000.0, 0.0, 1.0)) * clampf(float(car.get("oil")) / 2.0, 0.0, 1.0) if car.get("engine_on") == true else 0.0]]:
		_turn(q[0], clampf(q[1], 0.0, 1.03) * float(NEEDLES[q[0]]), e)
	_turn("GearLever", -0.38 if int(car.get("gear")) != 0 else 0.0, e)
