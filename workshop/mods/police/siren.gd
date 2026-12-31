extends Node
# The switches for the police lights of one vehicle, and what they're set to. Everybody in the game knows it. It works for the lights on
# any roof and for the police cars, which have theirs built in.

const LIGHTS := &"police_lights"
const TONE := &"police_tone"
const HOLD := 0.35           # seconds. Held longer than this it's the air horn
const Beacon := preload("beacon.gd")

var car: Node3D
var lights := false
var tone := 0                # 0 is off
var horn := false
var last := 1                # the tone it comes back with
var _until := 0
var _pressed := -1.0
var _sent_horn := false
var _was_horn: Variant = null
var _t := 0.0
static var _told := false

static func define() -> void:
	InputSetup.add_action(LIGHTS, [InputSetup.key(KEY_J)])
	InputSetup.set_label(LIGHTS, "Police lights")
	InputSetup.add_action(TONE, [InputSetup.key(KEY_COMMA)])
	InputSetup.set_label(TONE, "Next siren")

func _enter_tree() -> void:
	add_to_group(&"net_sync")

func _badge() -> Node:
	var p := car.get_node_or_null(^"GloveboxPolice")
	return p if p and p.get("on") == true else null

func beacon() -> Node3D:
	var p := _badge()
	if p:
		return p.get("beacon") as Node3D
	var r := car.get_node_or_null(^"GloveboxLightBar")
	return r.call("beacon") if r else null

func be(l: bool, t: int, h := false) -> void:
	lights = l
	tone = t
	horn = h
	if t > 0:
		last = t
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func _mine() -> bool:
	var d: Variant = car.call("driver") if car.has_method("driver") else null
	return is_instance_valid(d) and d.is_in_group(&"player") and d.get("remote") != true and Core.mouse_should_be_captured()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_echo() or not (e is InputEventKey or e is InputEventJoypadButton or e is InputEventMouseButton or e is InputEventAction):
		return
	var h := e.is_action(&"vehicle_horn")
	if not h and not e.is_action(LIGHTS) and not e.is_action(TONE) or not _mine() or beacon() == null:
		return
	if h:
		if e.is_pressed():
			_pressed = 0.0
		elif _pressed >= 0.0:
			if _pressed < HOLD:
				_press_siren()
			_pressed = -1.0
			if horn:
				be(lights, tone, false)
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(LIGHTS):
		be(not lights, 0 if lights else tone)
		_tell()
	elif e.is_action_pressed(TONE):
		if tone > 0:
			be(true, tone % 3 + 1)
		else:
			last = last % 3 + 1
			Core.toast([tr("Siren: wail"), tr("Siren: yelp"), tr("Siren: two tones")][last - 1])

func _press_siren() -> void:
	if tone > 0:
		be(false, 0)
	else:
		be(true, last)
		_tell()

func _tell() -> void:
	if _told:
		return
	_told = true
	var C := load("res://addons/tld_items/tld_controls.gd") as GDScript
	Core.toast(str(C.call("words", tr("{vehicle_horn} siren, hold it for the horn. {police_lights} only the lights. {police_tone} another siren."))))

func _process(dt: float) -> void:
	if _pressed >= 0.0:
		_pressed += dt
		if _pressed > HOLD and not horn:
			be(lights, tone, true)
		if not _mine():
			_pressed = -1.0
			be(lights, tone, false)
	var b := beacon()
	_quiet(b != null)
	if b == null:
		if lights or tone > 0:
			lights = false
			tone = 0
		return
	# An officer switches his on by himself (see mod.gd).
	var p := _badge()
	var his: bool = p != null and p.get("siren") == true
	b.set("lights", lights or his)
	b.set("tone", tone if tone > 0 else 1 if his else 0)
	b.set("horn", horn)

# With a siren on the roof the car's own horn is gone, the key is taken.
func _quiet(on: bool) -> void:
	if on == (_was_horn != null) or not "action_horn" in car:
		return
	if on:
		_was_horn = car.get("action_horn")
		if not InputMap.has_action(&"glovebox_no_horn"):
			InputMap.add_action(&"glovebox_no_horn")
		car.set("action_horn", &"glovebox_no_horn")
	else:
		car.set("action_horn", _was_horn)
		_was_horn = null

func get_net_state() -> Array:
	return [lights, tone, horn]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() >= 3 and Time.get_ticks_msec() >= _until:
		lights = s[0] == true
		tone = clampi(int(s[1]), 0, 3)
		horn = s[2] == true
