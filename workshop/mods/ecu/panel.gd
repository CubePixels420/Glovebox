extends CanvasLayer
# The ECU's menu. The game goes on behind it, so with the engine running you hear every change.

const Ecu := preload("ecu.gd")
const TABS := ["Backfire", "Sound", "Gears", "Engine", "Steering"]

var ecu: Node
var mod: Node
var _tab := 0
var _body: VBoxContainer
var _live: Label
var _keys: Array[Button] = []
var _far := 0.0

func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	Core.request_free_mouse(self)
	Core.block_moving(self)
	var box := PanelContainer.new()
	box.name = "Box"
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.offset_right = -30
	var room := get_viewport().get_visible_rect().size
	box.custom_minimum_size = Vector2(minf(610.0, room.x - 40.0), minf(600.0, room.y - 50.0))
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.055, 0.075, 0.06, 0.94)
	st.border_color = Color(0.20, 0.48, 0.27)
	st.set_border_width_all(2)
	st.set_corner_radius_all(6)
	st.set_content_margin_all(14)
	box.add_theme_stylebox_override("panel", st)
	box.theme = _look()
	add_child(box)
	var all := VBoxContainer.new()
	all.add_theme_constant_override("separation", 10)
	box.add_child(all)
	var head := HBoxContainer.new()
	all.add_child(head)
	var t := Label.new()
	t.text = "ECU"
	t.add_theme_font_size_override("font_size", 26)
	t.add_theme_color_override("font_color", Color(0.55, 0.95, 0.62))
	head.add_child(t)
	_live = Label.new()
	_live.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_live.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_child(_live)
	_button(head, "Close", "", queue_free)
	var pre := HFlowContainer.new()
	pre.add_theme_constant_override("h_separation", 6)
	all.add_child(pre)
	for p: Array in [["Stock", "Everything like it came out of the factory."], ["Street", "Shifts later, and pops a few times when you let off the gas."], ["Crackle", "Crackles for a long time when you let off the gas."],
			["Drag", "Launch control, hard limiter, bangs when it shifts, late shifts and more power."], ["Drift", "Made for cars with rear-wheel drive: the back steps out on the gas, the front wheels turn far and quickly, and it counter steers for you."], ["Economy", "Shifts early and holds back, to use less fuel."]]:
		_button(pre, p[0], p[1], _preset.bind(str(p[0])))
	_button(pre, "Copy", "Remembers everything that's set in this one.", func() -> void: mod.copied = ecu.kept.duplicate(true))
	_button(pre, "Paste", "Sets what you copied from another one.", func() -> void:
		if mod.copied.is_empty():
			Core.toast(tr("Copy one first."))
		else:
			ecu.set_all(mod.copied)
			_show())
	var row := HBoxContainer.new()
	all.add_child(row)
	for i in TABS.size():
		var b := _button(row, TABS[i], "", func() -> void:
			_tab = i
			_show())
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_keys.append(b)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	all.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 5)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", 14)
	scroll.add_child(pad)
	pad.add_child(_body)
	_show()

static func _look() -> Theme:
	var t := Theme.new()
	t.default_font_size = 15
	for q: Array in [["normal", Color(0.11, 0.17, 0.12), Color(0.19, 0.36, 0.22)], ["hover", Color(0.15, 0.25, 0.17), Color(0.30, 0.62, 0.38)], ["pressed", Color(0.17, 0.42, 0.24), Color(0.42, 0.85, 0.52)], ["hover_pressed", Color(0.20, 0.48, 0.28), Color(0.42, 0.85, 0.52)]]:
		var b := StyleBoxFlat.new()
		b.bg_color = q[1]
		b.border_color = q[2]
		b.set_border_width_all(1)
		b.set_corner_radius_all(4)
		b.content_margin_left = 11
		b.content_margin_right = 11
		b.content_margin_top = 4
		b.content_margin_bottom = 4
		for k: String in ["Button", "OptionButton"]:
			t.set_stylebox(q[0], k, b)
	for k: String in ["Button", "OptionButton"]:
		t.set_stylebox("focus", k, StyleBoxEmpty.new())
	return t

func _exit_tree() -> void:
	Core.release_free_mouse(self)
	Core.block_moving(self, false)

func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"tld_grab") or event is InputEventKey and event.is_pressed() and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		queue_free()

func _process(_dt: float) -> void:
	if not is_instance_valid(ecu) or not ecu.is_inside_tree() or not bool(ecu.get("_in")):
		queue_free()
		return
	var g := int(ecu.car.get("gear")) if ecu.car.get("gear") != null else 0
	_live.text = "%d rpm    %s    %d km/h" % [roundi(ecu.revs() / 10.0) * 10, "R" if g < 0 else "N" if g == 0 else str(g), roundi(absf(float(ecu.car.call("forward_speed"))) * 3.6)] if ecu.car.get("engine_on") == true else tr("Engine off")

# ---------- what's on the pages ----------

func _show() -> void:
	for i in _keys.size():
		_keys[i].set_pressed_no_signal(i == _tab)
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	var red: float = ecu.red()
	var rpm := func(v: float) -> String: return "%d rpm" % roundi(v)
	var cent := func(v: float) -> String: return "%d %%" % roundi(v * 100.0)
	var k: Dictionary = ecu.kept
	match _tab:
		0:
			_pick("Kind", "Pops: single ones. Crackle: lots of small sharp ones. Bangs: few and big. Burble: deep and soft, without fire. Machine gun: quick and even.", "kind", Ecu.KINDS.map(func(q: Array) -> String: return q[0]), true)
			if int(k.kind) == 0:
				return
			_button(_body, "Try it", "One backfire, right now.", func() -> void:
				for i in 6:
					if not is_instance_valid(ecu) or int(ecu.tune.kind) == 0:
						return
					ecu.bang(1.0)
					await get_tree().create_timer(float(ecu.tune.gap) * lerpf(1.0, randf_range(0.25, 1.9), float(ecu.tune.mess))).timeout)
			_slide("Time between two", "", "gap", 0.03, 1.5, 0.01, func(v: float) -> String: return "%.2f s" % v)
			_slide("How uneven", "At 0 they come like clockwork.", "mess", 0.0, 1.0, 0.05, cent)
			_slide("How long it goes on", "After you let off the gas.", "long", 0.1, 5.0, 0.1, func(v: float) -> String: return "%.1f s" % v)
			_slide("From", "Below these revs nothing happens.", "from", 1000.0, maxf(red, 2000.0), 100.0, rpm)
			_slide("Loudness", "", "loud", 0.1, 3.0, 0.05, cent)
			_slide("Pitch", "Lower sounds like a bigger engine.", "tone", 0.5, 2.0, 0.05, cent)
			_slide("Fire", "How big the flames are. 0 is none.", "fire", 0.0, 2.5, 0.05, cent)
			_switch("When you let off the gas", "", "off_gas")
			_switch("When it changes up", "", "shifts")
			_switch("At the rev limiter and at launch", "", "red")
		1:
			_slide("Engine pitch", "", "pitch", 0.5, 2.0, 0.01, cent)
			_slide("Engine loudness", "", "volume", 0.1, 3.0, 0.05, cent)
			_note("The sound itself stays the engine's own. Start the engine and you hear it while you move the sliders.")
		2:
			if not ecu.has_gearbox():
				_note("This one has no gears to set.")
				return
			var n: int = ecu.ratios().size()
			_slide("Gears it uses", "Never more than the gearbox has.", "gears", 1.0, float(n), 1.0, func(v: float) -> String: return "%d / %d" % [roundi(v), n], float(ecu.gears()))
			_switch("My own shift points", "For the automatic. Off: the car decides.", "own", true)
			if bool(k.own):
				for g in range(1, ecu.gears()):
					_gear(g, red, rpm)
				_switch("Shift earlier with little gas", "Calm when you cruise. With the gas down your own shift points count.", "calm")
			_slide("Changes down below", "0: the car decides.", "down", 0.0, minf(red * 0.8, 9000.0), 100.0, func(v: float) -> String: return tr("Car's own") if v <= 0.0 else rpm.call(v))
		3:
			_slide("Rev limiter", "", "limit", roundf(red * 0.4 / 50.0) * 50.0, roundf(red * 1.15 / 50.0) * 50.0, 50.0, rpm, ecu.top(), red)
			_switch("Hard limiter", "Cuts the spark, so the revs bounce.", "hard")
			_slide("Idle", "", "idle", 500.0, 2500.0, 50.0, rpm, float(k.idle) if float(k.idle) > 0.0 else ecu.info("idle_rpm", 800.0), ecu.info("idle_rpm", 800.0))
			_slide("Launch control", "Hold the gas and the brake while you stand: the revs stay here. Let go of the brake and it goes. With a manual, hold the clutch and the gas.", "launch", 0.0, minf(roundf(red / 100.0) * 100.0, 9000.0), 100.0, func(v: float) -> String: return tr("Off") if v <= 0.0 else rpm.call(v))
			_slide("Top speed", "", "speed", 0.0, 300.0, 5.0, func(v: float) -> String: return tr("No limit") if v <= 0.0 else "%d km/h" % roundi(v))
			_slide("Power", "", "power", 0.3, 1.5, 0.05, cent)
			_slide("Engine braking", "For manual gears: how hard the engine slows the car down when you let off the gas.", "brake", 0.0, 3.0, 0.1, cent)
		4:
			if not "max_steer" in ecu.car:
				_note("This one has no steering to set.")
				return
			var own := roundf(ecu.own_turn())
			_slide("Steering angle", "How far the front wheels turn.", "turn", 10.0, 65.0, 1.0, func(v: float) -> String: return "%d°" % roundi(v), float(k.turn) if float(k.turn) > 0.0 else own, own)
			_slide("Steering speed", "How quickly the wheels turn when you press the keys.", "quick", 0.2, 4.0, 0.05, cent)
			_switch("Full angle at any speed", "Off: the faster you go, the less the wheels turn, like in the plain game. On: easier to drift, and easier to spin.", "far")
			_slide("Auto counter steer", "When the back steps out, the front wheels turn to where the car is going. 0 is off. Your keys still count.", "counter", 0.0, 1.5, 0.05, func(v: float) -> String: return tr("Off") if v <= 0.0 else cent.call(v))
			_slide("Loose back", "On the gas the back tires hold less sideways, so the car slides. Off the gas they grip again. 0 is off.", "loose", 0.0, 1.0, 0.05, func(v: float) -> String: return tr("Off") if v <= 0.0 else cent.call(v))
			_note("With a real steering wheel, or your hands on the wheel in VR, the steering speed and the counter steer do nothing. Your hands do that.")
			_note("A big angle helps in drifts and tight turns. If the car gets twitchy, lower the steering speed.")

func _gear(g: int, red: float, rpm: Callable) -> void:
	var ups: Array = ecu.kept.ups
	var now := float(ups[g - 1]) if g <= ups.size() else red * 0.88
	_row("%d > %d" % [g, g + 1], "", minf(now, ecu.top()), 1000.0, ecu.top(), 50.0, rpm, func(v: float) -> void: ecu.set_up(g, v))

func _slide(t: String, tip: String, key: String, low: float, high: float, step: float, says: Callable, now := NAN, stock := NAN) -> void:
	_row(t, tip, float(ecu.kept[key]) if is_nan(now) else now, low, high, step, says, func(v: float) -> void:
		ecu.choose(key, 0.0 if not is_nan(stock) and absf(v - stock) < step * 0.5 else 0 if key == "gears" and roundi(v) >= ecu.ratios().size() else v)
		if key == "gears" and bool(ecu.kept.own):
			_show.call_deferred())

func _row(t: String, tip: String, now: float, low: float, high: float, step: float, says: Callable, set_: Callable) -> void:
	var row := HBoxContainer.new()
	row.tooltip_text = tr(tip)
	_body.add_child(row)
	var l := Label.new()
	l.text = t
	l.custom_minimum_size.x = 215
	l.tooltip_text = tr(tip)
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = step
	s.value = now
	s.custom_minimum_size = Vector2(230, 30)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.tooltip_text = tr(tip)
	row.add_child(s)
	var n := Label.new()
	n.text = says.call(now)
	n.custom_minimum_size.x = 95
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(n)
	s.value_changed.connect(func(v: float) -> void:
		n.text = says.call(v)
		set_.call(v))

func _switch(t: String, tip: String, key: String, again := false) -> void:
	var row := HBoxContainer.new()
	row.tooltip_text = tr(tip)
	_body.add_child(row)
	var l := Label.new()
	l.text = t
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.tooltip_text = tr(tip)
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(l)
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.button_pressed = bool(ecu.kept[key])
	b.text = "On" if b.button_pressed else "Off"
	b.custom_minimum_size.x = 95
	b.tooltip_text = tr(tip)
	b.toggled.connect(func(v: bool) -> void:
		b.text = "On" if v else "Off"
		ecu.choose(key, v)
		if again:
			_show.call_deferred())
	row.add_child(b)

func _pick(t: String, tip: String, key: String, names: Array, again := false) -> void:
	var row := HBoxContainer.new()
	_body.add_child(row)
	var l := Label.new()
	l.text = t
	l.custom_minimum_size.x = 215
	row.add_child(l)
	var o := OptionButton.new()
	for n: String in names:
		o.add_item(n)
	o.selected = int(ecu.kept[key])
	o.tooltip_text = tr(tip)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.item_selected.connect(func(i: int) -> void:
		ecu.choose(key, i)
		if again:
			_show.call_deferred())
	row.add_child(o)
	_note(tip)

func _note(t: String) -> void:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 13)
	l.modulate = Color(1, 1, 1, 0.7)
	_body.add_child(l)

func _button(to: Control, t: String, tip: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.tooltip_text = tr(tip)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(f)
	to.add_child(b)
	return b

func _preset(n: String) -> void:
	var d: Dictionary = Ecu.STOCK.duplicate(true)
	var red: float = ecu.red()
	var ups := func(k: float) -> Array: return range(maxi(ecu.ratios().size() - 1, 0)).map(func(_i: int) -> float: return roundf(red * k / 50.0) * 50.0)
	match n:
		"Street":
			d.merge({ "kind": 1, "gap": 0.2, "long": 0.7, "from": roundf(red * 0.55), "own": true, "calm": true, "ups": ups.call(0.85) }, true)
		"Crackle":
			d.merge({ "kind": 2, "gap": 0.055, "mess": 0.9, "long": 1.8, "from": roundf(red * 0.4), "own": true, "calm": true, "ups": ups.call(0.88), "red": true }, true)
		"Drag":
			d.merge({ "kind": 3, "gap": 0.3, "mess": 0.35, "long": 0.6, "from": roundf(red * 0.5), "shifts": true, "red": true, "own": true, "ups": ups.call(0.94), "hard": true, "launch": roundf(red * 0.6 / 100.0) * 100.0, "power": 1.15 }, true)
		"Drift":
			# Tried out with the game's rear-driven cars: less and they just grip, more and they spin.
			d.merge({ "kind": 1, "gap": 0.18, "long": 0.7, "from": roundf(red * 0.5), "red": true, "own": true, "ups": ups.call(0.95), "power": 1.5, "brake": 0.5, "turn": 55.0, "quick": 1.8, "far": true, "counter": 1.1, "loose": 0.8 }, true)
		"Economy":
			d.merge({ "own": true, "ups": ups.call(0.45), "power": 0.8, "speed": 110.0 }, true)
	ecu.set_all(d)
	_show()
