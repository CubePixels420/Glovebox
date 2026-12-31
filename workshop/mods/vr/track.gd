extends RefCounted
# The headset and the two controllers as they are right now, in the room you stand in. Without a headset sim.gd fills this in instead.

const NAMES := ["left_hand", "right_hand"]

class Hand:
	var on := false
	var grip := Transform3D()        # in the palm: -Y along the fingers, -Z from the little finger to the thumb
	var aim := Transform3D()         # where the controller points
	var trigger := 0.0
	var squeeze := 0.0
	var stick := Vector2.ZERO        # right and up
	var low := false                 # A or X
	var top := false                 # B or Y
	var click := false
	var menu := false
	var speed := Vector3.ZERO
	var turning := Vector3.ZERO
	var still := 0.0                 # for how long it's been lying around
	var _was := Transform3D()

var head := Transform3D(Basis(), Vector3(0, 1.65, 0))
var hands := [Hand.new(), Hand.new()]
var sim: Node
var tilt := 0.0                       # degrees: controllers differ in where they point

func read(dt: float) -> void:
	if sim:
		sim.call("fill", self)
	else:
		var h := XRServer.get_tracker(&"head") as XRPositionalTracker
		var p := h.get_pose(&"default") if h else null
		if p and p.has_tracking_data:
			head = p.get_adjusted_transform()
		for i in 2:
			_hand(hands[i], XRServer.get_tracker(NAMES[i]) as XRPositionalTracker)
	for h: Hand in hands:
		if dt > 0.0:
			var v := (h.grip.origin - h._was.origin) / dt
			h.speed = h.speed.lerp(v, 0.5)
			var q := (h.grip.basis * h._was.basis.inverse()).get_rotation_quaternion()
			var a := wrapf(q.get_angle(), -PI, PI)
			h.turning = h.turning.lerp(q.get_axis() * a / dt if absf(a) > 0.0005 else Vector3.ZERO, 0.5)
			h.still = 0.0 if h.speed.length() > 0.06 or h.squeeze > 0.4 or h.trigger > 0.1 or h.stick.length() > 0.3 or h.top or h.low else h.still + dt
		h._was = h.grip

func _hand(h: Hand, t: XRPositionalTracker) -> void:
	var g := _pose(t, [&"grip", &"palm", &"default"])
	h.on = g != null
	if not h.on:
		h.trigger = 0.0
		h.squeeze = 0.0
		h.stick = Vector2.ZERO
		h.low = false
		h.top = false
		h.click = false
		h.menu = false
		return
	h.grip = _straight(g.get_adjusted_transform())
	var a := _pose(t, [&"aim", &"default"])
	h.aim = _straight(a.get_adjusted_transform()) if a else h.grip
	h.aim.basis *= Basis(Vector3.RIGHT, deg_to_rad(tilt))
	h.trigger = _much(t, [&"trigger", &"trigger_click"])
	h.squeeze = _much(t, [&"grip", &"grip_click", &"grip_force"])
	var s: Variant = t.get_input(&"primary")
	var s2: Variant = t.get_input(&"secondary")         # the touchpads of the old Vive
	h.stick = s if s is Vector2 else Vector2.ZERO
	if s2 is Vector2 and (s2 as Vector2).length() > h.stick.length():
		h.stick = s2
	h.low = _much(t, [&"ax_button"]) > 0.5
	h.top = _much(t, [&"by_button"]) > 0.5
	h.click = _much(t, [&"primary_click", &"secondary_click"]) > 0.5
	h.menu = _much(t, [&"menu_button"]) > 0.5

static func _straight(t: Transform3D) -> Transform3D:
	return Transform3D(t.basis.orthonormalized(), t.origin)

static func _pose(t: XRPositionalTracker, names: Array) -> XRPose:
	if t == null:
		return null
	for n: StringName in names:
		var p := t.get_pose(n)
		if p and p.has_tracking_data:
			return p
	return null

static func _much(t: XRPositionalTracker, names: Array) -> float:
	var m := 0.0
	for n: StringName in names:
		var v: Variant = t.get_input(n)
		if v is bool:
			m = maxf(m, 1.0 if v else 0.0)
		elif v is float or v is int:
			m = maxf(m, float(v))
	return m

func buzz(i: int, much := 0.4, long := 0.04) -> void:
	var x := XRServer.primary_interface
	if sim == null and x and x.is_initialized():
		x.trigger_haptic_pulse("haptic", NAMES[i], 0.0, clampf(much, 0.0, 1.0), long, 0.0)
