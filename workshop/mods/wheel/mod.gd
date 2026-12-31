extends Node
# Steering wheels with pedals, made for the Logitech G920 and good for others too. The car's wheel follows yours exactly, and the pedals
# count by how far they're down. The game itself takes a wheel for a gamepad: its pedals rest at the end of their way and not in the
# middle, so without this the car brakes all the time.

const KNOWN := ["g920", "g923", "g29", "g27", "g25", "driving force", "wheel", "thrustmaster", "t300", "t150", "t248", "tmx", "fanatec", "moza", "hori racing"]
const CLUTCH := &"car_clutch"
const NOBODY := 30           # a gamepad nobody has
const Setup := preload("setup.gd")

var glovebox: Node
var on := true
var turn := 540.0            # degrees from one end to the other, until the car's wheels are all the way round
var seen := {}               # device: { axis: value }
var layout := {}             # device, steer [axis, left, right], gas / brake / clutch [axis, up, down]
var _before: Callable
var _mine: Callable
var _t := 0.0
var _clutched := false
var _moved := {}             # [action, event]: the device it had
var _gas := 0.0
var _brake := 0.0
var _setup: CanvasLayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_mine = _drive
	Input.joy_connection_changed.connect(func(d: int, there: bool) -> void:
		if not there:
			seen.erase(d)
		_t = 0.0)
	glovebox.add_switch("wheel", "Steering wheel", "For a Logitech G920 and other steering wheels with pedals. Plug it in before you start the game. If something is mixed up, use Set up a steering wheel on the Tools tab.", true, func(v: bool) -> void:
		on = v
		_t = 0.0)
	glovebox.add_slider("wheel_turn", "Steering wheel: how far to turn it", "In degrees, from all the way left to all the way right. A lower number turns the car more with less turning.", 180.0, 900.0, 30.0, 540.0, func(v: float) -> void: turn = v)
	glovebox.add_tool("Set up a steering wheel", _start_setup, "Takes a minute: turn the wheel left and right and press each pedal once, and it knows which is which.")

func _start_setup() -> void:
	if is_instance_valid(_setup):
		_setup.queue_free()
	var m := get_node_or_null(^"/root/Menu")
	if m and m.has_method("close"):
		m.call("close")
	_setup = Setup.new()
	_setup.set("mod", self)
	add_child(_setup)

# What was found out about a wheel, for the next time. The numbers go into one text, that's what the settings can keep.
func learned(l: Dictionary) -> void:
	layout = l
	glovebox.kept("wheel/layout", "")
	glovebox.kept("wheel/name", "")
	glovebox.keep("wheel/layout", JSON.stringify(l))
	glovebox.keep("wheel/name", Input.get_joy_name(int(l.device)))
	_t = 0.0

func _input(e: InputEvent) -> void:
	if e is InputEventJoypadMotion:
		var m := e as InputEventJoypadMotion
		if not seen.has(m.device):
			seen[m.device] = {}
		seen[m.device][int(m.axis)] = m.axis_value

static func is_wheel(d: int) -> bool:
	var n := Input.get_joy_name(d).to_lower()
	if KNOWN.any(func(k: String) -> bool: return n.contains(k)):
		return true
	var i := Input.get_joy_info(d)
	return int(str(i.get("vendor_id", "0"))) == 0x046d and int(str(i.get("product_id", "0"))) in [0xc24f, 0xc260, 0xc261, 0xc262, 0xc266, 0xc267, 0xc26d, 0xc26e, 0xc29b, 0xc299]

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 1.5
		_look()
	var c := on and not layout.is_empty() and pedal("clutch") > 0.5 and Core.mouse_should_be_captured()
	if c != _clutched and InputMap.has_action(CLUTCH):
		_clutched = c
		if c:
			Input.action_press(CLUTCH)
		else:
			Input.action_release(CLUTCH)

# Which wheel is there, and is everything still the way it has to be?
func _look() -> void:
	var there := Input.get_connected_joypads()
	if not on:
		_give_back()
		layout = {}
	elif layout.is_empty() or not int(layout.device) in there and not seen.has(int(layout.device)):
		layout = {}
		for d in there:
			if is_wheel(d) or Input.get_joy_name(d) == str(glovebox.kept("wheel/name", "")) and str(glovebox.kept("wheel/name", "")) != "":
				layout = _known(d)
				glovebox.say("[Wheel] Found %s." % Input.get_joy_name(d))
				break
	if layout.is_empty():
		_give_back()
	else:
		_keep_apart(int(layout.device))
	# Steering with the mouse comes in the same way. It gets its turn when there's no wheel.
	if Vehicle.driver_extra != _mine:
		_before = Vehicle.driver_extra
		Vehicle.driver_extra = _mine

func _known(d: int) -> Dictionary:
	if str(glovebox.kept("wheel/name", "")) == Input.get_joy_name(d):
		var l: Variant = JSON.parse_string(str(glovebox.kept("wheel/layout", "")))
		if l is Dictionary and l.has("steer") and l.has("gas") and l.has("brake"):
			l["device"] = d
			return l
	if Input.is_joy_known(d):        # it comes as a gamepad: the pedals are its triggers
		return { device = d, steer = [JOY_AXIS_LEFT_X, -1.0, 1.0], gas = [JOY_AXIS_TRIGGER_RIGHT, 0.0, 1.0], brake = [JOY_AXIS_TRIGGER_LEFT, 0.0, 1.0] }
	return { device = d, steer = [0, -1.0, 1.0], gas = [1, 1.0, -1.0], brake = [2, 1.0, -1.0], clutch = [3, 1.0, -1.0] }

# The game's own use of sticks and triggers is for other gamepads only while there's a wheel. Its buttons still work everywhere, so they
# can be chosen in the controls.
func _keep_apart(wheel: int) -> void:
	var other := NOBODY
	for d in Input.get_connected_joypads():
		if d != wheel:
			other = d
			break
	for a in InputMap.get_actions():
		for e in InputMap.action_get_events(a):
			if e is InputEventJoypadMotion and e.device != other:
				_moved[e] = _moved.get(e, e.device)
				e.device = other

func _give_back() -> void:
	for e: InputEvent in _moved:
		e.device = _moved[e]
	_moved.clear()

func axis(a: int) -> float:
	return float((seen.get(int(layout.device), {}) as Dictionary).get(a, NAN))

# How far a pedal is down. One that hasn't moved yet says nothing, and then it's up.
func pedal(n: String) -> float:
	var p: Variant = layout.get(n)
	if not p is Array or (p as Array).size() < 3:
		return 0.0
	var v := axis(int(p[0]))
	if is_nan(v) or is_equal_approx(float(p[1]), float(p[2])):
		return 0.0
	var k := clampf(inverse_lerp(float(p[1]), float(p[2]), v), 0.0, 1.0)
	return clampf((k - 0.04) / 0.92, 0.0, 1.0)

# -1 all the way to the left, 1 to the right.
func steering() -> float:
	var s: Variant = layout.get("steer")
	if not s is Array or (s as Array).size() < 3:
		return 0.0
	var v := axis(int(s[0]))
	if is_nan(v):
		return 0.0
	return clampf((inverse_lerp(float(s[1]), float(s[2]), v) * 2.0 - 1.0) * 900.0 / maxf(turn, 90.0), -1.0, 1.0)

func _drive(car: Object, steer: float, gas: float, brake: float) -> Array:
	if not on or layout.is_empty() or is_instance_valid(_setup):
		return _before.call(car, steer, gas, brake) if _before.is_valid() else []
	if Core.is_moving_blocked():
		return [0.0, 0.0, 0.0]
	var s := -steering()                 # the game counts to the left
	# The keys still work.
	return [steer if absf(steer) > absf(s) and absf(steer) > 0.5 else s, maxf(gas, pedal("gas")), maxf(brake, pedal("brake"))]
