extends CanvasLayer
# The keys, for the first seconds in the pilot's seat, and what's wrong when something is.

const LONG := 12.0
const MEND := 4.0            # seconds to put new blades on

var heli: Node3D
var _t := 0.0
var _mend := 0.0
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
	var d: Variant = heli.call("driver")
	return d is Node and (d as Node).is_in_group(&"player") and (d as Node).get("remote") != true

func _process(dt: float) -> void:
	if not is_instance_valid(heli) or not _pilot():
		if visible:
			visible = false
		return
	var c := heli.get("Controls") as GDScript
	var say := ""
	var landed: bool = heli.get("landed") == true
	var shot: bool = heli.call("shot_dead")
	var bad: bool = heli.get("broken") == true or shot or bool(heli.call("tipped"))
	if heli.get("burnt") == true:
		say = tr("It's burnt out. Nothing on it works any more.")
		_t = 0.0
	elif bad and landed:
		# Up does nothing now, so it mends.
		_mend = _mend + dt if float(heli.get("collective")) > 0.1 else 0.0
		say = c.call("hint", tr("The rotor is broken. Hold {vehicle_handbrake} to put new blades on.") if heli.get("broken") == true else tr("The engine is shot to pieces. Hold {vehicle_handbrake} to mend it.") if shot else tr("It fell over. Hold {vehicle_handbrake} to set it up again."))
		if _mend > 0.0:
			say += "  %d%%" % mini(roundi(_mend / MEND * 100.0), 100)
		if _mend >= MEND:
			_mend = 0.0
			heli.call("mend_it")
	elif heli.get("broken") == true:
		say = tr("The rotor is broken!")
	elif shot:
		say = tr("It's shot down!")
	else:
		_mend = 0.0
		if not heli.call("has_engine"):
			say = tr("There's no engine in it.")
		elif heli.get("_too_hot") == true:
			say = tr("The engine got too hot. Fill the radiator with water and let it cool down.")
		elif float(heli.get("fuel")) < 0.03:
			say = tr("The tank is empty.")
		elif heli.get("brake") == true and (heli.get("asks") == true or not landed):
			say = tr("The rotor brake is on! Click the red lever over your head to let it go.")
		elif heli.get("starting") == true and float(heli.get("collective")) > 0.1:
			say = tr("The rotor is getting up to speed") + "  %d%%" % roundi(float(heli.get("rotor")) * 100.0)
	if _t > 0.0:
		_t -= dt
		var keys: String = c.call("hint", tr("{vehicle_handbrake} up   {crouch} down   {vehicle_throttle} {vehicle_brake} tilt   {vehicle_steer_left} {vehicle_steer_right} turn   {vehicle_ignition} engine\n{vehicle_lights} landing light   {heli_search} searchlight"))
		say = keys if say == "" else say + "\n" + keys
	if say != _text:
		_text = say
		_label.text = say
	visible = say != "" and Core.mouse_should_be_captured()
