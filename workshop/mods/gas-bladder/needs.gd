extends "res://addons/tld_items/tld_needs.gd"
# The game's own needs, plus gas in the pee bar. The gas comes out first, and it's still gas.

static var gas_on := true
static var pee_on := true      # engines run on pee
const SHADE := { "fuel": Color(0.45, 0.85, 0.25), "diesel": Color(0.55, 0.36, 0.12) }
const OILY := 0.03           # what a two-stroke wants in it
const EVERY := 0.05          # litres at a time go into the tank or onto the ground

var gas := {}                # kind: litres
var _out := {}               # on its way
var _told := false
var _yellow: Color
var _jet := ""

func _ready() -> void:
	super()
	if _hud:
		_hud.draw.connect(_draw_gas)

func gas_litres() -> float:
	var n := 0.0
	for k: String in gas:
		n += float(gas[k])
	return n

func take_gas(kind: String, litres: float) -> void:
	var a := minf(litres, (100.0 - pee) / 100.0 * MAX_PISS)
	if a <= 0.0:
		return
	pee = minf(pee + a / MAX_PISS * 100.0, 100.0)
	gas[kind] = float(gas.get(kind, 0.0)) + a
	_stats_t = STATS_SHOW
	_np_t = STATS_SHOW
	if not _told and gas_litres() > 0.15:
		_told = true
		Core.toast("The gas is in your pee bar. Aim at an open tank or can and pee to put it back.")

func _process(dt: float) -> void:
	super(dt)
	# There's never more gas than there is in the bar.
	var most := pee / 100.0 * MAX_PISS
	var have := gas_litres()
	if have > most + 0.0001 or have > 0.0 and _dead_t >= 0.0:
		for k: String in gas:
			gas[k] = float(gas[k]) * (most / have if _dead_t < 0.0 else 0.0)
	if have > 0.0005:
		# A little is enough to start, the game wants a tenth of the bar.
		if gas_on and not _peeing and _dead_t < 0.0 and _down_t < 0.0 and pee > 0.0 and pee <= PEE_AT and Input.is_action_pressed(ACTION_PEE) and Core.mouse_should_be_captured() and not Input.is_action_pressed(Controls.PERF):
			_pee_on(dt)
	elif not gas.is_empty():
		gas.clear()

func _pee_on(dt: float) -> void:
	var before := pee
	super(dt)
	var litres := (before - pee) / 100.0 * MAX_PISS
	var kind := ""
	for k: String in gas:
		if float(gas[k]) > 0.0:
			kind = k
			break
	_colour(kind)
	if kind == "":
		_flush_gas()
		_pee_in_tank(litres)
		return
	litres = minf(litres, float(gas[kind]))
	gas[kind] = float(gas[kind]) - litres
	_pee_l = 0.0             # this isn't pee, so no yellow puddle
	_out[kind] = float(_out.get(kind, 0.0)) + litres
	var fl := _fluids()
	var to: Array = fl.call("gas_target", kind) if fl else []
	if not to.is_empty() and _stream:
		var from := _stream.global_position
		var way := (to[2] as Vector3) - from
		way.y = 0.0
		if way.length() > 0.05:
			_stream.global_transform = Transform3D(Basis.looking_at(way.normalized()), from)
	if float(_out[kind]) >= EVERY or gas_litres() <= 0.0005:
		_give(kind, fl, to)

# Ordinary pee, aimed at an open fuel tank: it goes in, and the engine takes it for what it burns.
var _tank_l := 0.0
var _tank_to: Array = []
func _pee_in_tank(litres: float) -> void:
	var fl := _fluids() if pee_on else null
	var to: Array = fl.call("pee_target") if fl else []
	if to.is_empty() or float(to[1]) <= 0.001:
		_give_pee(fl)
		return
	_pee_l = 0.0             # it's in the tank, not on the ground
	_tank_l += litres
	_tank_to = to
	if _stream:
		var from := _stream.global_position
		var way := (to[2] as Vector3) - from
		way.y = 0.0
		if way.length() > 0.05:
			_stream.global_transform = Transform3D(Basis.looking_at(way.normalized()), from)
	if _tank_l >= EVERY:
		_give_pee(fl)
	if not _said_pee:
		_said_pee = true
		Core.toast("Filling the tank with pee. The engine runs on it.")

var _said_pee := false
func _give_pee(fl: Node) -> void:
	if fl and _tank_l > 0.0 and not _tank_to.is_empty() and is_instance_valid(_tank_to[0]):
		var a := minf(_tank_l, float(_tank_to[1]))
		var car := _tank_to[0] as Node
		var oil := a * OILY if car.has_method("two_stroke") and bool(car.call("two_stroke")) else 0.0
		fl.call("gas_into", car, fl.call("burns", car), a - oil)
		if oil > 0.0:
			fl.call("gas_into", car, "oil", oil)
	_tank_l = 0.0
	_tank_to = []

func _pee_off() -> void:
	super()
	_give_pee(_fluids())
	_flush_gas()

func _flush_gas() -> void:
	for k: String in _out.keys():
		if float(_out[k]) > 0.0:
			var fl := _fluids()
			_give(k, fl, fl.call("gas_target", k) if fl else [])
	_out.clear()

func _give(kind: String, fl: Node, to: Array) -> void:
	var a := float(_out.get(kind, 0.0))
	_out.erase(kind)
	var into := minf(a, float(to[1])) if not to.is_empty() else 0.0
	if into > 0.0:
		fl.call("gas_into", to[0], kind, into)
	if a - into > 0.001:
		var pud := get_tree().current_scene.get_node_or_null(^"Puddles") if get_tree().current_scene else null
		if pud and pud.has_method("pour"):
			pud.call("pour", player.global_position - player.global_basis.z * 1.1 + Vector3.UP * 0.6, a - into, kind)

func _fluids() -> Node:
	var f := get_parent().get_node_or_null(^"Fluids")
	return f if f and f.has_method("gas_target") else null

func _colour(kind: String) -> void:
	if kind == _jet or _stream == null or not _stream.draw_pass_1 is SphereMesh:
		return
	var m := (_stream.draw_pass_1 as SphereMesh).material as StandardMaterial3D
	if m == null:
		return
	if _yellow.a == 0.0:
		_yellow = m.albedo_color
	_jet = kind
	m.albedo_color = Color(SHADE[kind], 0.75) if SHADE.has(kind) else _yellow

# The part of the bar that is gas.
func _draw_gas() -> void:
	var a := float(_shown_a.get("piss", 0.0))
	var have := gas_litres()
	if a <= 0.01 or have <= 0.001 or _dead_t >= 0.0:
		return
	var s := _hud.size
	var k := s.y / 1080.0
	var tall := Vector2(12.0, 150.0) * k
	var low := s.y - 28.0 * k
	for g: String in gas:
		var h := tall.y * clampf(float(gas[g]) / MAX_PISS, 0.0, 1.0)
		_hud.draw_rect(Rect2(Vector2(s.x - 34.0 * k - tall.x * 0.5, low - h), Vector2(tall.x, h)), Color(SHADE.get(g, SHADE.fuel), a))
		low -= h

func save_data() -> Dictionary:
	var d := super()
	if gas_litres() > 0.001:
		d["glovebox_gas"] = gas.duplicate()
	return d

func load_data(d: Dictionary) -> void:
	super(d)
	gas.clear()
	var g: Variant = d.get("glovebox_gas", {})
	if g is Dictionary:
		for k: Variant in g:
			if k is String and SHADE.has(k) and (g[k] is float or g[k] is int):
				gas[k] = clampf(float(g[k]), 0.0, MAX_PISS)
