extends "res://glovebox/mods/farmers/wheel.gd"
# An officer at the wheel. With nobody to catch he stands beside the road with the engine off. After somebody he takes the road while
# it's far and goes straight for him when it's near. When that's over he pulls over and waits again.

class Hot extends Calm:
	var hot := 0.0
	func eager() -> float: return hot

const PUSH := 3.2            # m/s² on top of what the engine gives
const VERGE := 6.0           # metres from the middle of the road
const TOP := 54.0            # m/s

var farmers: Node
var quarry: Node3D
var _rev := 0.0
var _rev_x := 0.0
var _side_of := 1.0
var _q_t := 0.0
var _on_line := false
var _q_s := 0.0
var _q_off := 0.0
var parked := false
var _key := 0.0
var _pulls := 0.0

func _ready() -> void:
	super()
	minds = true
	var h := Hot.new()
	h.speed = box.speed
	box.queue_free()
	box = h
	mod = h
	add_child(h)

func _physics_process(dt: float) -> void:
	if not is_instance_valid(quarry):
		quarry = null
	if parked and quarry == null:
		intent.move = Vector2.ZERO
		_hold()
		return
	parked = false
	intent.jump = false
	stuck = false
	spun = false
	if not is_instance_valid(car) or not is_instance_valid(man) or car.freeze or car.get("_remote") == true or not is_same(car.call("driver"), man):
		intent.move = Vector2.ZERO
		going = false
		return
	if car.get("engine_on") != true:
		_start(dt)
		return
	_key = 0.0
	if halt and quarry:
		going = false
		_stop()
		return
	if _crashed(dt):
		return
	if not going and not _begin():
		_stop()
		return
	_lost = Vector3.INF
	if quarry == null:
		_pull_over(dt)
		return
	_pulls = 0.0
	_hunt(dt)
	_push()

# Somewhere else on the road all of a sudden: nothing he knew about the road there is of any use.
func fresh() -> void:
	going = false
	halt = false
	_on_line = false
	_about = false
	_rev = 0.0
	_still = 0.0
	yard = null
	track = PackedVector2Array()

func _start(dt: float) -> void:
	_stop()
	if _key == 0.0:
		car.set("ignition", true)
		if car.get("starter") != true:
			car.call("turn_key")
	_key += dt
	if _key > 1.6:
		car.set("engine_on", true)

# It's over: off the road, onto the verge on his side, engine off.
func _pull_over(dt: float) -> void:
	_pulls += dt
	_about = false
	yard = null
	track = PackedVector2Array()
	var v: float = car.call("forward_speed")
	var s := _along()
	if _on_line or _pulls < dt * 1.5:
		way = 1.0 if (_line(s)[1] as Vector3).dot(-car.global_basis.z) >= 0.0 else -1.0
		_on_line = false
	var right := ((_line(s)[1] as Vector3) * way).cross(Vector3.UP).normalized()
	var off := absf((_here() - (_line(s)[0] as Vector3)).dot(right))
	if off > VERGE - 0.7 or _pulls > 14.0:
		_stop()
		if absf(v) < 0.5:
			park()
		return
	if absf(v) > 9.0:
		_stop()
		return
	_drop_brake()
	var g := car.to_local(FloatingOrigin.to_local_of(car, (_line(s + way * 13.0)[0] as Vector3) + right * (VERGE + 1.0)))
	intent.move = Vector2(clampf(atan2(g.x, -g.z) * 1.6, -1.0, 1.0), clampf((6.0 - v) * 0.3, -0.5, 0.7))

func park() -> void:
	parked = true
	going = false
	intent.move = Vector2.ZERO
	_hold()
	car.set("engine_on", false)
	car.set("ignition", false)

# What the police have under the bonnet that the plain car doesn't: only in a chase, only while he's on the throttle.
func _push() -> void:
	var gas: float = intent.move.y
	var v: float = car.call("forward_speed")
	if gas <= 0.2 or v < 1.0 or v > TOP or car.global_basis.y.y < 0.7:
		return
	var at := car.global_position
	if car.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at - car.global_basis.y * 1.3, Layers.WORLD, _not_these())).is_empty():
		return
	var b := car as RigidBody3D
	b.apply_central_force(-car.global_basis.z * b.mass * PUSH * gas * clampf((TOP - v) / 12.0, 0.0, 1.0))

func _hunt(dt: float) -> void:
	var p := quarry.global_position
	var flat := (p - car.global_position) * Vector3(1, 0, 1)
	var d := flat.length()
	var tv: Vector3 = farmers.call("_moving", quarry)
	var v: float = car.call("forward_speed")
	_q_t -= dt
	if _q_t <= 0.0:
		_q_t = 0.4
		var w := FloatingOrigin.to_world_of(quarry, p)
		_q_s = farmers.call("_along", w, int(quarry.get_instance_id()))
		_q_off = Vector2(w.x, w.z).distance_to(Vector2(_line(_q_s)[0].x, _line(_q_s)[0].z))
	var s := _along()
	if d > 75.0 and _q_off < 45.0 and _off_road(s) < 9.0 and track.is_empty():
		var to := 1.0 if _q_s > s else -1.0
		# Fresh from the open: whichever way he points is the way he's going.
		if not _on_line:
			_on_line = true
			way = 1.0 if (_line(s)[1] as Vector3).dot(-car.global_basis.z) >= 0.0 else -1.0
		if way != to and not _about and absf(_q_s - s) > 25.0:
			_about = true
		box.speed = minf(clampf(tv.length() * 3.6 + 50.0, 110.0, 190.0), 3.6 * sqrt(tv.length_squared() + 2.0 * 3.2 * maxf(d - 30.0, 1.0)))
		box.hot = 0.75
		_drive(dt)
		return
	_about = false
	_on_line = false
	yard = null
	track = PackedVector2Array()
	var aim := p + tv * clampf(d / 26.0, 0.0, 1.3)
	# Far off and beside the road: onto the road first.
	if d > 75.0 and _q_off < 45.0:
		var on := signf(_q_s - s)
		aim = FloatingOrigin.to_local_of(car, _line(s + on * clampf(_off_road(s) * 1.6, 18.0, 45.0))[0])
	# Straight at him, a bit ahead of where he is. Next to a car that drives, he tries to get beside and in front of it.
	var seat: Variant = quarry.get("seat")
	var his: Variant = (seat as Node).get("vehicle") if is_instance_valid(seat) and seat is Node else null
	if d < 34.0 and tv.length() > 2.0 and is_instance_valid(his):
		var x := (his as Node3D).global_basis.x
		var on := (car.global_position - p).dot(x)
		if absf(on) > 0.8:
			_side_of = signf(on)
		aim = p + tv * 0.35 + x * _side_of * (2.7 if d > 6.0 else 1.6) - (his as Node3D).global_basis.z * 4.0
	var g := car.to_local(aim)
	var ang := atan2(g.x, -g.z)
	if _rev > 0.0:
		_rev -= dt
		_drop_brake()
		intent.move = Vector2(_rev_x, -1.0)
		return
	if absf(ang) > 1.9 and absf(v) < 3.5 and d < 60.0:
		_back_up(ang, 1.4)
		return
	var lim: float = float(car.get("max_steer")) * clampf(1.0 - absf(v) / float(car.get("steer_fade_speed")), 0.35, 1.0)
	var turn := clampf(atan(2.0 * _long * sin(ang) / clampf(Vector2(g.x, g.z).length(), 4.0, 22.0)) / maxf(lim, 0.05), -1.0, 1.0)
	if absf(ang) > 0.3:
		turn = signf(ang) * maxf(absf(turn), clampf((absf(ang) - 0.1) * 2.0, 0.0, 1.0))
	var want := minf(tv.length() + clampf((d - 5.0) * 0.55, 0.0, 15.0), 40.0 if _off_road(s) < 6.0 else 24.0)
	if tv.length() < 1.5:
		want = minf(want, sqrt(2.0 * 3.4 * maxf(d - 10.0, 0.0)))
	if absf(ang) > 0.55:
		want = minf(want, lerpf(13.0, 6.5, clampf(absf(ang) - 0.55, 0.0, 1.0)))
	var free := _free(v)
	if free < INF:
		want = minf(want, sqrt(_hit_v * _hit_v + 2.0 * 4.0 * maxf(free - 2.0 - _hit_v * 0.2, 0.0)))
	# Houses and rocks: away from the side that's blocked.
	var space := car.get_world_3d().direct_space_state
	var reach := 6.0 + absf(v) * 0.9
	var walls := [0.0, 0.0]
	for i in 2:
		for a: float in [0.08, 0.35]:
			var from := car.to_global(Vector3(-0.6 if i == 0 else 0.6, _nose + 0.25, -_front))
			var dir := -car.global_basis.z.rotated(Vector3.UP, a if i == 0 else -a)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * reach, Layers.WORLD, _not_these()))
			if not hit.is_empty() and absf((hit.normal as Vector3).y) < 0.5:
				walls[i] = maxf(walls[i], 1.0 - from.distance_to(hit.position) / reach)
	if walls[0] > 0.0 or walls[1] > 0.0:
		turn = clampf(turn + (walls[0] - walls[1]) * 1.6 + (0.4 if walls[0] == walls[1] else 0.0), -1.0, 1.0)
		want = minf(want, lerpf(14.0, 3.0, maxf(walls[0], walls[1])))
	if want < 0.4:
		_stop()
		_still = 0.0
		return
	_drop_brake()
	box.hot = 0.6
	intent.move = Vector2(turn, _foot(want - v, want, v, dt))
	if absf(v) < 0.6 and want > 1.5:
		_still += dt
		if _still > 1.6:
			_still = 0.0
			_back_up(ang if absf(ang) > 0.1 else randf_range(-1, 1), 1.5)
	else:
		_still = maxf(_still - dt, 0.0)

func _back_up(ang: float, time: float) -> void:
	_rev = time
	_rev_x = -signf(ang)
	_pedal = 0.0
