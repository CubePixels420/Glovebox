extends Node
# VR for people without a headset: a made-up headset and two made-up controllers, moved with the mouse. Hold Z for the left hand and X for
# the right one, then the mouse moves that hand, the wheel brings it nearer or further away, the left button is its trigger and the right
# one closes and opens the fist. With C as well it turns the hand, and E is the button on top. Q opens the board with all the keys. Without Z and X you play like always.

const REACH := 0.78
var mod: Node
var pitch := 0.0
var at := [Vector3(-0.24, -0.42, -0.34), Vector3(0.24, -0.42, -0.34)]      # from the head
var turned := [Vector2.ZERO, Vector2.ZERO]
var fist := [false, false]
var pull := [false, false]
var top := [false, false]
var _head: XRPositionalTracker
var _which := [false, false]
var _t := 0.0
var off := Vector3.ZERO      # the head from where it was, for trying things out

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_head = XRPositionalTracker.new()
	_head.name = "head"
	_head.type = XRServer.TRACKER_HEAD
	XRServer.add_tracker(_head)

func _exit_tree() -> void:
	XRServer.remove_tracker(_head)

func nod(by: float) -> void:
	pitch = clampf(pitch + by, -1.4, 1.4)

func moving() -> bool:
	return _which[0] or _which[1]

func _input(e: InputEvent) -> void:
	if not Core.mouse_should_be_captured():
		_which = [false, false]
		return
	if e is InputEventKey and not e.is_echo():
		var k := (e as InputEventKey).physical_keycode if (e as InputEventKey).physical_keycode != 0 else (e as InputEventKey).keycode
		if k == KEY_Z or k == KEY_X:
			_which[0 if k == KEY_Z else 1] = e.is_pressed()
			if not e.is_pressed():
				pull[0 if k == KEY_Z else 1] = false
			get_viewport().set_input_as_handled()
		elif k == KEY_Q and mod.running():
			if e.is_pressed():
				mod.ui.board(not mod.ui.board_on)
			get_viewport().set_input_as_handled()
		elif moving() and k == KEY_E and not mod.keys.is_mine(e):
			for i in 2:
				top[i] = e.is_pressed() and _which[i]
			get_viewport().set_input_as_handled()
		return
	if not moving() or mod.keys.is_mine(e):
		return
	if e is InputEventMouseMotion:
		var d := (e as InputEventMouseMotion).screen_relative * 0.0011
		for i in 2:
			if not _which[i]:
				continue
			if Input.is_physical_key_pressed(KEY_C):
				turned[i] = (turned[i] - d * 2.5).clamp(Vector2(-1.6, -1.4), Vector2(1.6, 1.4))
			else:
				var p: Vector3 = at[i] + Basis(Vector3.RIGHT, pitch) * Vector3(d.x, -d.y, 0)
				at[i] = p.limit_length(REACH)
		get_viewport().set_input_as_handled()
	elif e is InputEventMouseButton:
		var b := e as InputEventMouseButton
		for i in 2:
			if not _which[i]:
				continue
			match b.button_index:
				MOUSE_BUTTON_LEFT:
					pull[i] = b.pressed
				MOUSE_BUTTON_RIGHT:
					if b.pressed:
						fist[i] = not fist[i]
				MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
					if b.pressed:
						at[i] = (at[i] + Basis(Vector3.RIGHT, pitch) * Vector3(0, 0, -0.04 if b.button_index == MOUSE_BUTTON_WHEEL_UP else 0.04)).limit_length(REACH)
		get_viewport().set_input_as_handled()

func fill(t: Object) -> void:
	_t += get_process_delta_time()
	# Nobody holds their head perfectly still.
	var sway := Vector3(sin(_t * 0.7) * 0.004, sin(_t * 1.3) * 0.002, 0)
	var h := Transform3D(Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, sin(_t * 0.5) * 0.012), Vector3(0, 1.65, 0) + sway + off)
	t.set("head", h)
	_head.set_pose(&"default", h, Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	var hands: Array = t.get("hands")
	for i in 2:
		var o: Object = hands[i]
		var b := Basis(Vector3.UP, (turned[i] as Vector2).x) * Basis(Vector3.RIGHT, (turned[i] as Vector2).y)
		var p: Vector3 = h.origin + at[i] + Vector3(sin(_t * 0.9 + i), cos(_t * 1.1 + i), 0) * 0.002
		o.set("on", true)
		o.set("aim", Transform3D(b, p))
		o.set("grip", Transform3D(b * Basis(Vector3.RIGHT, Vector3(0, 0, 1), Vector3(0, -1, 0)), p))
		o.set("trigger", 1.0 if pull[i] else 0.0)
		o.set("squeeze", 1.0 if fist[i] else 0.0)
		o.set("top", top[i])
		o.set("stick", Vector2.ZERO)
