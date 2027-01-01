extends CanvasLayer
# The keys, for the first seconds in the pilot's seat, how much throttle there is, and what's wrong when something is.

const LONG := 12.0
const MEND := 4.0            # seconds to patch it up

var plane: Node3D
var _t := 0.0
var _mend := 0.0
var _gas := 0.0             # seconds the throttle is still shown
var _label: Label
var _text := ""
static var _shown := 0       # after a few times you know them

func _ready() -> void:
	layer = 5
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_label.offset_bottom = -90.0
	_label.offset_top = -90.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_label.add_theme_constant_override("outline_size", 5)
	_label.add_theme_font_size_override("font_size", 17)
	add_child(_label)
	visible = false

func sat(who: Variant) -> void:
	var mine: bool = who is Node and (who as Node).is_in_group(&"player") and (who as Node).get("remote") != true
	_mend = 0.0
	if not mine:
		_t = 0.0
	elif _shown < 4:
		_shown += 1
		_t = LONG
	else:
		_t = 0.0

func _pilot() -> bool:
	var d: Variant = plane.call("driver")
	return d is Node and (d as Node).is_in_group(&"player") and (d as Node).get("remote") != true

func _process(dt: float) -> void:
	if not is_instance_valid(plane) or not _pilot():
		if visible:
			visible = false
		return
	var c := plane.get("Controls") as GDScript
	var say := ""
	var landed: bool = plane.get("landed") == true
	var shot: bool = plane.call("shot_dead")
	var bad: bool = shot or bool(plane.call("tipped"))
	var lift := float(plane.get("collective"))
	if plane.get("burnt") == true:
		say = tr("It's burnt out. Nothing on it works any more.")
		_t = 0.0
	elif bad and landed and plane.linear_velocity.length() < 2.0:
		# More throttle does nothing now, so it mends.
		_mend = _mend + dt if lift > 0.1 else 0.0
		say = c.call("hint", tr("It's shot full of holes. Hold {vehicle_handbrake} to patch it up.") if shot else tr("It's lying on its roof. Hold {vehicle_handbrake} to put it back on its wheels."))
		if _mend > 0.0:
			say += "  %d%%" % mini(roundi(_mend / MEND * 100.0), 100)
		if _mend >= MEND:
			_mend = 0.0
			plane.call("mend_it", false)
	elif plane.get("broken") == true:
		var none: bool = (plane.get("prop") as Node).call("state") == -1
		say = tr("The propeller is broken! Glide down.") if not landed else tr("There's no propeller on it. Hold one in front of the nose and press {pick_up}.") if none else tr("The propeller is broken. Take it off and put another one on, or straighten it with the window hammer.")
		say = c.call("hint", say)
	else:
		_mend = 0.0
		if not plane.call("has_engine"):
			say = tr("There's no engine in it.")
		elif plane.get("_too_hot") == true:
			say = tr("The engine got too hot. Fill the radiator with water and let it cool down.")
		elif float(plane.get("fuel")) < 0.03:
			say = tr("The tank is empty.")
		elif plane.get("stalls") == true and float(plane.get("altitude")) > 2.0:
			say = tr("Too slow! Nose down and more throttle.")
		elif plane.get("engine_on") == true and (lift != 0.0 or _t > 0.0):
			_gas = 1.5
	_gas = maxf(_gas - dt, 0.0)
	if say == "" and float(plane.get("brakes")) > 0.2 and plane.linear_velocity.length() > 0.8:
		say = tr("Braking")
	elif _gas > 0.0 and say == "":
		say = tr("Throttle") + "  %d%%" % roundi(float(plane.get("gas")) * 100.0)
	if _t > 0.0:
		_t -= dt
		var keys: String = c.call("hint", tr("{vehicle_handbrake} more throttle   {crouch} less, and brakes   {vehicle_throttle} nose down   {vehicle_brake} nose up   {vehicle_steer_left} {vehicle_steer_right} roll   {heli_roll_left} {heli_roll_right} rudder"))
		say = keys if say == "" else say + "\n" + keys
	if say != _text:
		_text = say
		_label.text = say
	visible = say != "" and Core.mouse_should_be_captured()
