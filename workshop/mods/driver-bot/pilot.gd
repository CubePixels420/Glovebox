extends Node3D
# Sits in the driver seat for the robot and works the pedals and the wheel. Only the player whose game moves the car runs this.

const LANE := 1.8            # metres right of the middle of the road
const STOP_NEAR := 70.0      # a building this close to the road is one to stop at
const HARD := 2.6            # m/s2 it brakes with
const SIDEWAYS := 2.4        # m/s2 in bends
const SEG := 100.0

var car: RigidBody3D
var place: Node
var mod: Node

# What the game asks of a driver.
var remote := false
var intent := { move = Vector2.ZERO, jump = false }
func eye_position_physics() -> Vector3: return global_position
func look_basis_physics() -> Basis: return car.global_basis
func look_basis() -> Basis: return car.global_basis

var going := false
var way := 0.0               # 1 or -1: which way along the road
var road: Node
var stops: Array = []        # [how far along the road, the building]
var done := {}
var waiting := -1.0
var at_stop: Object
var _look_t := 0.0
var _key_t := 0.0
var _still := 0.0
var _back := 0.0
var _side := 1.0
var _side_t := 0.0
var _told := ""
var _long := 2.5
var _front := 2.0
var _nose := 0.6

func _ready() -> void:
	position = place.position + Vector3(0, 0.66, 0.05)
	process_physics_priority = -10     # before the car reads its driver

func _exit_tree() -> void:
	_leave()

func _seated() -> bool:
	var who: Array = car.get("occupants")
	return not who.is_empty() and is_same(who[0], self)

func _leave() -> void:
	if is_instance_valid(car) and _seated():
		(car.get("occupants") as Array)[0] = null
	intent.move = Vector2.ZERO
	going = false

func _aboard() -> bool:
	var who: Array = car.get("occupants")
	for i in range(1, who.size()):
		if is_instance_valid(who[i]):
			return true
	return int(car.get("_riders")) > 0

func _near() -> bool:
	for p: Node3D in get_tree().get_nodes_in_group(&"player"):
		if p.global_position.distance_squared_to(car.global_position) < 900.0:
			return true
	return false

func _physics_process(dt: float) -> void:
	if not place.mounted or car.freeze:
		if _seated():
			_leave()
		return
	remote = car.get("_remote") == true
	var who: Array = car.get("occupants")
	if who.is_empty() or (is_instance_valid(who[0]) and not is_same(who[0], self)):
		return
	if remote:
		# Another player's game drives it. Here it only keeps the seat taken.
		going = false
		intent.move = Vector2.ZERO
		if who[0] == null and _near():
			who[0] = self
		elif _seated() and not _near():
			who[0] = null
		return
	var on := _aboard()
	# With nobody around it lets go, so a parked car can rest.
	if not on and not _near():
		if _seated() and absf(car.call("forward_speed")) < 0.3:
			_hold()
			_leave()
		if not _seated():
			return
	if who[0] == null:
		who[0] = self
	intent.jump = false
	if not on:
		if going:
			say("Waiting. It only drives with someone inside.")
		going = false
		waiting = -1.0
		_stop(dt)
		return
	if not going and not _begin():
		_stop(dt)
		return
	_drive(dt)

func _hold() -> void:
	if "handbrake_on" in car:
		car.set("handbrake_on", true)

func _stop(_dt: float) -> void:
	var v: float = car.call("forward_speed")
	if absf(v) < 0.8:
		intent.move = Vector2.ZERO
		_hold()
	else:
		intent.move = Vector2(0, -0.7 * signf(v))

func say(t: String) -> void:
	if t != _told:
		_told = t
		get_node(^"/root/Core").call("toast", "Driver bot: " + t)

func _begin() -> bool:
	var scene := get_tree().current_scene
	road = scene.get_node_or_null(^"Road") if scene else null
	if road == null or not road.has_method("_line") or not road.has_method("_nearest"):
		say("There's no road here.")
		return false
	var z0 := INF
	var z1 := -INF
	for w: Node3D in car.get("wheels"):
		z0 = minf(z0, w.position.z)
		z1 = maxf(z1, w.position.z)
	_long = clampf(z1 - z0, 1.5, 8.0) if z1 > z0 else 2.5
	var box: AABB = car.get("_body_box")
	_front = -box.position.z
	_nose = box.position.y + minf(box.size.y * 0.35, 0.8)
	var s := _along()
	var d: Vector3 = _line(s)[1]
	way = 1.0 if d.dot(-car.global_basis.z) >= 0.0 else -1.0
	going = true
	_told = ""
	_find_stops(s)
	# The building you start at doesn't count.
	for e: Array in stops:
		if absf(float(e[0]) - s) < 40.0:
			done[(e[1] as Object).get_instance_id()] = true
	return true

func _along() -> float:
	var w := FloatingOrigin.to_world_of(car, car.global_position)
	var k: int = road.call("_nearest", 777000 + int(car.get_instance_id() % 1000), w)
	var a: Vector3 = (road.call("_frame", k) as Array)[0]
	var b: Vector3 = (road.call("_frame", k + 1) as Array)[0]
	var d := Vector2(b.x - a.x, b.z - a.z)
	var s := (float(k) + clampf(Vector2(w.x - a.x, w.z - a.z).dot(d) / maxf(d.length_squared(), 1.0), -0.5, 1.5)) * SEG
	# The road curves between two of its points: move to where it's really closest.
	for i in 3:
		var l := _line(s)
		s += clampf(((w - (l[0] as Vector3)) * Vector3(1, 0, 1)).dot(l[1]), -30.0, 30.0)
	return s

# The middle of the road and its direction, in world space.
func _line(s: float) -> Array:
	var i := floori(s / SEG)
	var l: Array = road.call("_line", i, s / SEG - float(i))
	return [l[0], ((l[1] as Vector3) * Vector3(1, 0, 1)).normalized()]

func _find_stops(s: float) -> void:
	stops.clear()
	for set_: Node in get_tree().get_nodes_in_group(&"tld_building_sets"):
		if set_.get("towers") == true or not set_.get("_built") is Dictionary:
			continue
		for j: Variant in set_.get("_built"):
			var b: Variant = set_.get("_built")[j]
			if not b is Node3D or not is_instance_valid(b) or not (b as Node3D).is_inside_tree():
				continue
			if (b as Node3D).global_position.distance_to(car.global_position) > 450.0:
				continue
			var w := FloatingOrigin.to_world_of(car, (b as Node3D).global_position)
			var best := INF
			var at := 0.0
			for n in range(-6, 45):
				var q := s + way * n * 10.0
				var p: Vector3 = _line(q)[0]
				var d := Vector2(p.x - w.x, p.z - w.z).length()
				if d < best:
					best = d
					at = q
			if best < STOP_NEAR:
				stops.append([at, b])

func _drive(dt: float) -> void:
	var v: float = car.call("forward_speed")
	if car.get("engine_on") != true:
		_key_t -= dt
		if _key_t <= 0.0 and car.get("starter") != true:
			_key_t = 5.0
			car.call("turn_key")
			if car.get("engine_on") != true and car.get("starter") != true:
				say("It won't start. Check the battery.")
			elif float(car.get("fuel")) < 0.05:
				say("The tank is empty.")
		_stop(dt)
		return
	var s := _along()
	_look_t -= dt
	if _look_t <= 0.0:
		_look_t = 2.0
		_find_stops(s)
	var want: float = float(mod.speed) / 3.6
	# Bends: as fast as the sideways push allows.
	var here: Vector3 = _line(s)[1]
	for ahead: float in [12.0, 25.0, 45.0, 75.0]:
		var turn := here.angle_to(_line(s + way * ahead)[1])
		if turn > 0.02:
			want = minf(want, sqrt(SIDEWAYS * ahead / turn) + ahead * 0.04)
	# The next building.
	if waiting >= 0.0:
		waiting -= dt
		want = 0.0
		if waiting < 10.0:
			say("Leaving in 10 seconds.")
		if waiting <= 0.0:
			waiting = -1.0
			if is_instance_valid(at_stop):
				done[at_stop.get_instance_id()] = true
			say("Here we go.")
	elif float(mod.wait) > 0.0:
		for e: Array in stops:
			if not is_instance_valid(e[1]) or done.has((e[1] as Object).get_instance_id()):
				continue
			var left := (float(e[0]) - s) * way
			if left < -8.0:
				continue
			want = minf(want, sqrt(2.0 * HARD * 0.6 * maxf(left - 1.0, 0.0)))
			if left < 4.0 and absf(v) < 0.8:
				waiting = float(mod.wait)
				at_stop = e[1]
				say("A building. Stopping for %d seconds." % int(waiting))
	# Anything in the way.
	var free := _free(v)
	want = minf(want, sqrt(2.0 * HARD * maxf(free - 3.0, 0.0)))
	_side_t = maxf(_side_t - dt, 0.0)
	if _side_t <= 0.0:
		_side = 1.0
	# Steering: at a point on the right lane, further away the faster it goes.
	var far := clampf(5.0 + absf(v) * 0.9 + _long * 0.6, 8.0, 38.0)
	var l := _line(s + way * far)
	var dir: Vector3 = (l[1] as Vector3) * way
	var right := dir.cross(Vector3.UP).normalized()
	var goal := car.to_local(FloatingOrigin.to_local_of(car, (l[0] as Vector3) + right * LANE * _side))
	var ang := atan2(goal.x, -goal.z)
	var lim: float = float(car.get("max_steer")) * clampf(1.0 - absf(v) / float(car.get("steer_fade_speed")), 0.35, 1.0)
	var turn_ := clampf(atan(2.0 * _long * sin(ang) / maxf(Vector2(goal.x, goal.z).length(), 3.0)) / maxf(lim, 0.05), -1.0, 1.0)
	if absf(ang) > 1.4:
		turn_ = signf(ang)
		want = minf(want, 4.0)
	if _back > 0.0:
		# Stuck: a little back, the other way round.
		_back -= dt
		_drop_brake()
		intent.move = Vector2(-turn_, -0.7)
		return
	if want < 0.3:
		if absf(v) < 0.8:
			intent.move = Vector2.ZERO
			_hold()
		else:
			intent.move = Vector2(turn_, -clampf(absf(v) * 0.25, 0.25, 0.8))
		# Blocked by something that doesn't move: hoot, then go round it.
		if waiting < 0.0 and free < 6.0:
			_still += dt
			if _still > 4.0:
				_still = 0.0
				_side = -_side
				_side_t = 7.0
				_back = 1.6
		return
	_drop_brake()
	var err := want - v
	var pedal := clampf(err * 0.35, 0.0, 1.0) if err > -0.6 else -clampf(-err * 0.22, 0.0, 0.9)
	if pedal < 0.0 and v < 1.2:
		pedal = 0.0
	intent.move = Vector2(turn_, pedal)
	if pedal > 0.3 and absf(v) < 0.4:
		_still += dt
		if _still > 5.0:
			_still = 0.0
			_back = 2.2
	else:
		_still = maxf(_still - dt, 0.0)

func _drop_brake() -> void:
	if "handbrake_on" in car:
		car.set("handbrake_on", false)

# How many metres are free in front of the car, looking along where it steers.
func _free(v: float) -> float:
	var reach := clampf(v * v / (2.0 * HARD) + 9.0, 9.0, 60.0)
	var out: Array[RID] = [car.get_rid()]
	for k: StringName in [&"ghost", &"cargo"]:
		var b: Variant = car.get(k)
		if is_instance_valid(b) and b is CollisionObject3D:
			out.append((b as CollisionObject3D).get_rid())
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is CollisionObject3D and (p.get("seat") != null or car.to_local((p as Node3D).global_position).z > -_front):
			out.append((p as CollisionObject3D).get_rid())
	var best := reach
	var space := car.get_world_3d().direct_space_state
	var dir := (-car.global_basis.z).rotated(car.global_basis.y.normalized(), float(car.get("steer")) * 0.5)
	for x: float in [-0.8, 0.0, 0.8]:
		var from := car.to_global(Vector3(x, _nose, -_front - 0.05))
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach, Layers.VEHICLES | Layers.PROPS | Layers.CHARACTERS, out)
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and not ((hit.collider as Node) is RigidBody3D and (hit.collider as RigidBody3D).mass < 12.0):
			best = minf(best, from.distance_to(hit.position))
	return best
