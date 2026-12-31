extends RefCounted
# What you hold at the wheel: the steering wheel, the gear stick, the handbrake, handlebars, the stick and the lever of the helicopter
# and the yoke of the plane.

const Air := preload("air.gd")
const NEAR := 0.17           # metres from the palm to a knob
const PUSH := 0.11           # how far a stick goes until it's all the way over

var mod: Node
var pl: Node3D
var car: Node3D              # the one I'm driving
var held := [{}, {}]         # what each hand has: kind, node, at (in the node), more
var angle := 0.0             # how far the wheel is turned, in radians, left is positive
var most := 4.7              # and how far it goes
var steers := false          # the wheel counts
var gas := 0.0
var brake := 0.0
var _lock := 0.0
var _prev: Callable
var _mine: Callable
var _t := 0.0
var _gear := 99

func _init() -> void:
	_mine = _drive

func driving() -> Node3D:
	if not is_instance_valid(pl) or not mod.body.seated():
		return null
	var n: Node = pl.get("seat")
	while n and not n is Vehicle:
		n = n.get_parent()
	return n as Node3D if n and n.call("driver") == pl else null

func flying() -> bool:
	return is_instance_valid(car) and (car.has_method("acro") or car.has_method("tail_dead"))

func plane() -> bool:
	return is_instance_valid(car) and car.has_method("tail_dead")

# A real steering wheel with pedals on your desk.
func real() -> bool:
	var w := mod.get_node_or_null(^"/root/Glovebox/wheel")
	return w != null and w.get("on") == true and not (w.get("layout") as Dictionary).is_empty()

func update(dt: float) -> void:
	var c := driving()
	if c != car:
		_leave()
		car = c
		if car:
			_lock = float(car.get("wheel_lock"))
	_t -= dt
	if _t <= 0.0:
		_t = 0.5
		if Vehicle.driver_extra != _mine:
			_prev = Vehicle.driver_extra
			Vehicle.driver_extra = _mine
	if car == null:
		return
	if car.get("_steering_wheel") != null:
		most = deg_to_rad(float(mod.glovebox.kept("wheel_turn", 540.0)) if real() else mod.wheel_turn) * 0.5
		car.set("wheel_lock", most)
	var palms := [mod.hands.palm(0, true), mod.hands.palm(1, true)]
	var turned := 0.0
	var n := 0
	for i in 2:
		var h: Dictionary = held[i]
		if h.is_empty():
			continue
		if not is_instance_valid(h.node) or not mod.track.hands[i].on:
			let_go(i)
			continue
		match str(h.kind):
			"wheel":
				var a := _round(h.pivot, palms[i])
				turned += wrapf(a - float(h.angle), -PI, PI)
				h.angle = a
				n += 1
			"bars":
				var p: Vector3 = car.get_global_transform_interpolated().affine_inverse() * palms[i]
				turned += (p.z - float(h.z)) * float(h.side) * 3.5
				h.z = p.z
				n += 1
			"gear":
				_shift(palms[i])
			"brake":
				mod.keys.axis(Vehicle.HANDBRAKE, 1.0)
			"stick":
				var d := _moved(h, palms[i])
				var x := _soft(d.x / PUSH)
				var y := _soft(d.z / PUSH)
				if car.has_method("acro") and bool(car.call("acro")):
					mod.keys.pair(Air.ROLL_LEFT, Air.ROLL_RIGHT, x)
				else:
					mod.keys.pair(Vehicle.STEER_LEFT, Vehicle.STEER_RIGHT, x)
				mod.keys.pair(car.get("action_throttle"), car.get("action_brake"), y)
			"lever":
				mod.keys.pair(Air.DOWN, Vehicle.HANDBRAKE, _soft(_moved(h, palms[i]).y / PUSH))
			"yoke":
				var d := _moved(h, palms[i])
				var y := _soft(d.z / PUSH)
				var x := _soft(d.y * float(h.side) / 0.13)
				var other: Dictionary = held[1 - i]
				if not other.is_empty() and str(other.kind) == "yoke":
					h.x = x
					h.y = y
					x = (x + float(other.get("x", x))) * 0.5
					y = (y + float(other.get("y", y))) * 0.5
				mod.keys.pair(Vehicle.STEER_LEFT, Vehicle.STEER_RIGHT, x)
				mod.keys.pair(car.get("action_throttle"), car.get("action_brake"), y)
	steers = n > 0 and not real()
	if n > 0:
		var was := angle
		angle = clampf(angle + turned / n, -most, most)
		if absf(angle) >= most and absf(was) < most:
			for i in 2:
				if str((held[i] as Dictionary).get("kind", "")) == "wheel":
					mod.track.buzz(i, 0.7, 0.05)
	elif angle != 0.0:
		# Let go of, it runs back to the middle while you're rolling.
		var v := absf(float(car.call("forward_speed")))
		angle = move_toward(angle, 0.0, dt * (1.0 + minf(v, 20.0) * 0.45))
		steers = absf(angle) > 0.02 and not real()

static func _soft(v: float) -> float:
	var a := absf(v)
	return 0.0 if a < 0.12 else signf(v) * clampf((a - 0.12) / 0.88, 0.0, 1.0)

# How far the hand is from where it took hold, as the car sees it.
func _moved(h: Dictionary, palm: Vector3) -> Vector3:
	return car.get_global_transform_interpolated().affine_inverse() * palm - (h.from as Vector3)

static func _round(pivot: Node3D, at: Vector3) -> float:
	var p := pivot.get_global_transform_interpolated().affine_inverse() * at
	return atan2(p.x, p.z)

# ---------- taking hold ----------

# Everything there is to hold: [how far from the palm, what].
func _around(palm: Vector3) -> Dictionary:
	var best := {}
	var far := INF
	if car == null:
		return best
	var wheel: Variant = car.get("_steering_wheel")
	if is_instance_valid(wheel) and wheel is Node3D and (wheel as Node3D).is_visible_in_tree() and not flying():
		var w := wheel as Node3D
		var p := w.get_global_transform_interpolated().affine_inverse() * palm
		var hands: Variant = car.get("_hands")
		var r := 0.17
		if hands is Array and (hands as Array).size() == 2:
			r = clampf(((hands[1] as Vector3) * Vector3(1, 0, 1)).length(), 0.12, 0.32)
		var flat := Vector2(p.x, p.z).length()
		var d := Vector2(flat - r, p.y).length()
		if flat > 0.05 and d < 0.13:
			far = d
			best = { kind = "wheel", node = w, pivot = w.get_parent(), at = Vector3(p.x, 0, p.z) * (r / flat), angle = _round(w.get_parent(), palm) }
	var seat := pl.get("seat") as Node
	var list: Array = seat.call("hand_targets", pl) if seat and seat.has_method("hand_targets") else []
	for i in list.size():
		var t: Variant = list[i]
		if not (t is Array and (t as Array).size() == 2 and is_instance_valid(t[0])):
			continue
		var n := t[0] as Node3D
		var at := n.get_global_transform_interpolated() * (t[1] as Vector3)
		var d := at.distance_to(palm)
		var name := str(n.name)
		var kind := "stick" if name.begins_with("Cyclic") else "lever" if name.begins_with("Collective") else "yoke" if name.begins_with("Yoke") else "bars" if car.get("vclass") == "bike" else ""
		if kind != "" and d < NEAR and d < far:
			far = d
			var here := car.get_global_transform_interpolated().affine_inverse() * palm
			best = { kind = kind, node = n, at = t[1], from = here, z = here.z, side = 1.0 if i == 0 else -1.0 }
	var works: Variant = car.get("works")
	var knob: Array = works.call("stick_knob") if is_instance_valid(works) and works.has_method("stick_knob") and not flying() else []
	if knob.size() == 2 and is_instance_valid(knob[0]):
		var d := ((knob[0] as Node3D).get_global_transform_interpolated() * (knob[1] as Vector3)).distance_to(palm)
		if d < 0.13 and d < far:
			far = d
			best = { kind = "gear", node = knob[0], at = knob[1] }
	var hb := car.find_child("HandBrakeHandPos", true, false) as Node3D if not flying() else null
	if hb:
		var d := hb.get_global_transform_interpolated().origin.distance_to(palm)
		if d < 0.12 and d < far:
			best = { kind = "brake", node = hb, at = Vector3.ZERO }
	return best

func has(kind: String) -> bool:
	return str((held[0] as Dictionary).get("kind", "")) == kind or str((held[1] as Dictionary).get("kind", "")) == kind

func near(i: int) -> bool:
	return not _around(mod.hands.palm(i, true)).is_empty()

func take(i: int) -> bool:
	var h := _around(mod.hands.palm(i, true))
	if h.is_empty() or str(h.kind) == "wheel" and real():
		return false
	if str(h.kind) in ["wheel", "bars"] and str((held[1 - i] as Dictionary).get("kind", "")) != str(h.kind) and not steers:
		var full := float(car.get("max_steer"))
		angle = clampf(float(car.get("steer")) / maxf(full, 0.01), -1.0, 1.0) * most
	held[i] = h
	_gear = 99
	mod.track.buzz(i)
	return true

func let_go(i: int) -> void:
	held[i] = {}

func _leave() -> void:
	held = [{}, {}]
	if is_instance_valid(car) and car.get("_steering_wheel") != null:
		car.set("wheel_lock", _lock)
	car = null
	angle = 0.0
	steers = false

# ---------- driving ----------

func after_wheel() -> void:      # the steering wheel mod looks for this
	pass

# Your real wheel, or the mouse, comes first in here. Then what the hands and the triggers do.
func _drive(c: Object, steer: float, g: float, b: float) -> Array:
	var before: Array = _prev.call(c, steer, g, b) if _prev.is_valid() else []
	if c != car or not mod.running():
		return before
	var out := before if before.size() == 3 else [steer, g, b]
	if steers and not real():
		out[0] = angle / most
	out[1] = maxf(out[1], gas)
	out[2] = maxf(out[2], brake)
	return out

# The stick goes to whichever gear the hand is closest to.
func _shift(palm: Vector3) -> void:
	var works: Object = car.get("works")
	var spots: Array = works.get("_gear_at")
	var stick := works.get("_stick") as Node3D
	if stick == null or spots.is_empty():
		return
	var up := (stick.get_parent() as Node3D).get_global_transform_interpolated()
	var knob: Vector3 = works.get("_knob")
	var now := int(car.get("gear"))
	var best := now
	var far := INF
	for k in spots.size():
		var at: Vector3 = up * ((spots[k][1] as Transform3D) * knob)
		var d := at.distance_to(palm) - (0.012 if k - 1 == now else 0.0)
		if d < far:
			far = d
			best = k - 1
	if best == now or best == _gear:
		return
	_gear = best
	var a := StringName("car_gear_" + ("r" if best < 0 else "n" if best == 0 else str(best)))
	mod.keys.tap(&"car_clutch", 0.5)
	mod.keys.tap(a, 0.3)
	for i in 2:
		if str((held[i] as Dictionary).get("kind", "")) == "gear":
			mod.track.buzz(i, 0.6, 0.03)

func stop() -> void:
	_leave()
	if Vehicle.driver_extra == _mine:
		Vehicle.driver_extra = _prev
