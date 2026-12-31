extends CanvasLayer
# Finds out which axis is the wheel and which are the pedals, by watching what moves most.

const STEPS := [["left", "Turn the wheel all the way to the left and hold it there."], ["right", "Now all the way to the right and hold it there."], ["gas", "Press the gas pedal all the way down, then let it go."],
	["brake", "Press the brake pedal all the way down, then let it go."], ["clutch", "Press the clutch all the way down, then let it go. No clutch? Press Space."]]

var mod: Node
var _step := 0
var _label: Label
var _low := {}               # [device, axis]: the lowest since this step began
var _high := {}
var _at := {}
var _still := 0.0
var _last := 0.0
var _found := {}
var _wait := 0.6
var _over := 0.0

func _ready() -> void:
	layer = 130
	process_mode = Node.PROCESS_MODE_ALWAYS
	var box := PanelContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(box)
	var pad := MarginContainer.new()
	for s: String in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + s, 22)
	box.add_child(pad)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 20)
	pad.add_child(_label)
	for d: int in mod.seen:
		for a: int in mod.seen[d]:
			_at[Vector2i(d, a)] = float(mod.seen[d][a])
	_begin()

func _begin() -> void:
	_low = _at.duplicate()
	_high = _at.duplicate()
	_still = 0.0
	_wait = 0.6
	_label.text = "%d / %d\n%s\n\n%s" % [_step + 1, STEPS.size(), tr(STEPS[_step][1]), tr("Esc: stop")]

func _input(e: InputEvent) -> void:
	if e is InputEventJoypadMotion:
		var k := Vector2i(e.device, int(e.axis))
		var v: float = e.axis_value
		_at[k] = v
		_low[k] = minf(_low.get(k, v), v)
		_high[k] = maxf(_high.get(k, v), v)
	elif e is InputEventKey and e.is_pressed() and not e.is_echo():
		if e.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			queue_free()
		elif e.physical_keycode == KEY_SPACE and STEPS[mini(_step, STEPS.size() - 1)][0] == "clutch":
			get_viewport().set_input_as_handled()
			_done()

# The axis that has moved most, of this wheel if it's known already, and not one that's taken.
func _most() -> Vector2i:
	var best := Vector2i(-1, -1)
	var by := 0.0
	for k: Vector2i in _low:
		if _found.has("device") and k.x != int(_found.device):
			continue
		if _step >= 2 and ["steer", "gas", "brake"].any(func(n: String) -> bool: return _found.has(n) and int(_found[n][0]) == k.y):
			continue
		if float(_high[k]) - float(_low[k]) > by:
			by = float(_high[k]) - float(_low[k])
			best = k
	return best if by > (0.35 if _step < 2 else 0.6) else Vector2i(-1, -1)

func _process(dt: float) -> void:
	if _over > 0.0:
		_over -= dt
		if _over <= 0.0:
			queue_free()
		return
	_wait -= dt
	if _wait > 0.0:
		return
	var k := _most() if _step != 1 else Vector2i(int(_found.device), int(_found.steer[0]))
	if k.x < 0:
		return
	var v := float(_at[k])
	_still = _still + dt if absf(v - _last) < 0.01 else 0.0
	_last = v
	if _still < 0.7:
		return
	match STEPS[_step][0]:
		"left":
			_found = { device = k.x, steer = [k.y, v, -v] }
		"right":
			if absf(v - float(_found.steer[1])) < 0.6:
				return               # still on the left
			_found.steer[2] = v
		var n:
			# It's up again now, and down was the end that's further away.
			var down: float = _low[k] if absf(float(_low[k]) - v) > absf(float(_high[k]) - v) else _high[k]
			if absf(down - v) < 0.6:
				return
			_found[n] = [k.y, v, down]
	_step += 1
	if _step >= STEPS.size():
		_done()
	else:
		_begin()

func _done() -> void:
	mod.call("learned", _found)
	_label.text = tr("Done. Your steering wheel is set up.")
	_over = 2.5
	set_process_input(false)
