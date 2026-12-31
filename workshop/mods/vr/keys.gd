extends RefCounted
# Buttons of the controllers press the keys you have set in the game, so whatever a mod listens for, it hears it.

var _down := {}              # action: the event that has to end
var _taps: Array = []        # [action, seconds left]

# The events made up here carry a mark, so nobody takes them for your real keyboard and mouse.
static func is_mine(e: InputEvent) -> bool:
	return e.has_meta(&"vr")

func press(action: StringName) -> void:
	if _down.has(action) or not InputMap.has_action(action):
		return
	var e := _event(action, true)
	e.set_meta(&"vr", true)
	_down[action] = e
	Input.parse_input_event(e)

func lift(action: StringName) -> void:
	if not _down.has(action):
		return
	var e: InputEvent = (_down[action] as InputEvent).duplicate()
	e.set("pressed", false)
	e.set_meta(&"vr", true)
	_down.erase(action)
	Input.parse_input_event(e)

func hold(action: StringName, on: bool) -> void:
	if on:
		press(action)
	else:
		lift(action)

func tap(action: StringName, long := 0.12) -> void:
	press(action)
	_taps.append([action, long])

func update(dt: float) -> void:
	for t: Array in _taps:
		t[1] -= dt
		if t[1] <= 0.0:
			lift(t[0])
	_taps = _taps.filter(func(t: Array) -> bool: return t[1] > 0.0)

# Sticks and triggers: how far they're pushed counts. Everybody says what they want, then it's all pressed at once.
var _want := {}
var _axes := {}

func axis(action: StringName, k: float) -> void:
	if k > 0.02 and InputMap.has_action(action):
		_want[action] = maxf(float(_want.get(action, 0.0)), minf(k, 1.0))

func pair(low: StringName, high: StringName, k: float) -> void:
	axis(low, -k)
	axis(high, k)

func flush() -> void:
	for a: StringName in _axes.keys():
		if not _want.has(a):
			Input.action_release(a)
			_axes.erase(a)
	for a: StringName in _want:
		Input.action_press(a, _want[a])
		_axes[a] = true
	_want.clear()

func all_up() -> void:
	_want.clear()
	flush()
	for a: StringName in _down.keys():
		lift(a)
	_taps.clear()

static func _event(action: StringName, on: bool) -> InputEvent:
	for e: InputEvent in InputMap.action_get_events(action):
		if e is InputEventKey or e is InputEventMouseButton:
			var c := e.duplicate() as InputEvent
			c.set("pressed", on)
			if c.device < 0:
				c.device = InputEvent.DEVICE_ID_KEYBOARD if c is InputEventKey else InputEvent.DEVICE_ID_MOUSE
			if c is InputEventMouseButton:
				(c as InputEventMouseButton).position = _middle()
				(c as InputEventMouseButton).global_position = _middle()
			return c
	var a := InputEventAction.new()
	a.action = action
	a.pressed = on
	return a

static func _middle() -> Vector2:
	return Vector2((Engine.get_main_loop() as SceneTree).root.size) * 0.5

static func wheel(up: bool) -> void:
	for on: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.device = InputEvent.DEVICE_ID_MOUSE
		e.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		e.pressed = on
		e.factor = 1.0
		e.position = _middle()
		e.global_position = e.position
		e.set_meta(&"vr", true)
		Input.parse_input_event(e)

static func mouse(rel: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.device = InputEvent.DEVICE_ID_MOUSE
	e.relative = rel
	e.screen_relative = rel
	e.position = _middle()
	e.global_position = e.position
	e.set_meta(&"vr", true)
	Input.parse_input_event(e)
