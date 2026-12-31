extends Node3D
# Sits in the driver seat for the robot and works the pedals and the wheel. Only the player whose game moves the car runs this.

const Rig := preload("rig.gd")
const Box := preload("box.gd")
const Yard := preload("yard.gd")
const Wings := preload("wings.gd")
const LANE := 1.8            # metres right of the middle of the road
const STOP_NEAR := 70.0      # a building this close to the road is one to stop at
const HARD := 2.6            # m/s2 it brakes with
const SIDEWAYS := 2.4        # m/s2 in bends
const SEG := 100.0
const TRACKS: Array[StringName] = [&"tld_house_road", &"tld_lake_road"]     # the dirt tracks to houses and lakes
const ON_TRACK := 22.0       # this close to one he takes it

var car: RigidBody3D
var place: Node
var mod: Node

# What the game asks of a driver.
var remote := false
var intent := { move = Vector2.ZERO, jump = false, crouch = false, lift = 0.0 }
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
var rig: RefCounted          # his moving parts
var box: Node3D              # the button and the dial
var track := PackedVector2Array()     # the dirt track he's on, from the house to the road
var _run := PackedFloat32Array()      # how far along each of its points is
var yard: RefCounted         # works out how to get out of a tight spot
var _at := 0                 # how far along its path he is
var _wait := 0.0
var _axle := 1.2             # where the back wheels are
var _high := 0.6
var _slowing := false
var _pedal := 0.0
var _look_t := 0.0
var _scan_t := 0.0
var _bend := 99.0            # what the bends ahead allow, m/s
var _holds := Vector2(2.4, 2.6)      # m/s2 his tyres hold sideways, and when braking
var _holds_t := 0.0
var _key_t := 0.0
var _still := 0.0
var _clear := false
var _no_way := 0
var _side := 1.0
var _side_t := 0.0
var _told := ""
var _said := {}              # what he has said, and when
var _turns := 0              # how often he has been told to turn around so far
var _lost := Vector3.INF     # where he found no way out. He leaves it at that until the car is somewhere else
var _over := 0.0             # how long it has been lying on its side or roof
var _about := false          # has to go the other way
var _long := 2.5
var _front := 2.0
var _nose := 0.6
var minds := true            # he looks out for other cars. Farmers don't
var _to_side := 1.0          # where he's heading: 1 is his own lane, -1 the other one
var _pass: Node3D            # the car he's overtaking
var _by := -1.0              # and where he goes past it
var _hit_v := 0.0            # how fast the thing in front of him moves away, m/s
var _cap := INF              # how fast the traffic lets him go
var _traffic_t := 0.0
var _more := 0.0             # what he turns the wheels on top, rad
var _trust := 1.0            # how much of the grip he counts on. Less once it has slid wide in a bend
var wings: RefCounted        # flies it, if it's a helicopter

func _ready() -> void:
	position = place.position + Vector3(0, 0.66, 0.05)
	process_physics_priority = -10     # before the car reads its driver
	if Wings.fits(car):
		wings = Wings.new()
		wings.pilot = self
		wings.car = car
	box = Box.new()
	box.name = "Box"
	box.pilot = self
	add_child(box)

func _exit_tree() -> void:
	_leave()

func _process(dt: float) -> void:
	if not place.mounted:
		rig = null
		return
	if rig == null or not rig.fine():
		rig = Rig.of(place, car)
		if rig == null:
			return
		if _alone() and not box.touched:
			box.halted = true
			say("Press the red button behind him and he rides off.")
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_squared_to(car.global_position) < 1600.0:
		var push := float(car.get("throttle_input"))
		var v: float = car.call("forward_speed")
		rig.step(dt, push * v < -0.05 or car.get("handbrake_on") == true and absf(v) < 0.5, push * v >= 0.0 and absf(push) > 0.1)

func _seated() -> bool:
	var who: Array = car.get("occupants")
	return not who.is_empty() and is_same(who[0], self)

func _leave() -> void:
	if is_instance_valid(car) and _seated():
		(car.get("occupants") as Array)[0] = null
	intent.move = Vector2.ZERO
	intent.lift = 0.0
	going = false

# A motorbike with one saddle has no room for you, so he rides that on his own, while you're around.
func _alone() -> bool:
	return (car.get("seats") as Array).size() == 1

func _aboard() -> bool:
	if _alone():
		return not box.halted and _near(250.0)
	var who: Array = car.get("occupants")
	for i in range(1, who.size()):
		if is_instance_valid(who[i]):
			return true
	return int(car.get("_riders")) > 0

func _near(far := 30.0) -> bool:
	for p: Node3D in get_tree().get_nodes_in_group(&"player"):
		if p.global_position.distance_squared_to(car.global_position) < far * far:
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
		_turns = box.turns
		return
	if _turns != box.turns:
		_about = _about != (absi(box.turns - _turns) % 2 == 1) and not remote
		_turns = box.turns
		if _about:
			say("Okay, the other way." if going else "Okay, the other way, as soon as we go.")
	if remote:
		# Another player's game drives it. Here it only keeps the seat taken.
		going = false
		intent.move = Vector2.ZERO
		intent.lift = 0.0
		if who[0] == null and _near():
			who[0] = self
		elif _seated() and not _near():
			who[0] = null
		return
	if wings != null:
		_fly(dt, who)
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
	if not on or box.halted:
		_lost = Vector3.INF
		if going:
			say("Waiting. It only drives with someone inside." if not on and not _alone() else "Stopped. The red button makes him drive on.")
		going = false
		waiting = -1.0
		_stop()
		return
	if _crashed(dt):
		return
	if _lost != Vector3.INF:
		if _here().distance_to(_lost) < 5.0:
			_stop()
			return
		_lost = Vector3.INF
	if not going and not _begin():
		_stop()
		return
	_drive(dt)

# A helicopter. He doesn't let go of it before it's back on the ground.
func _fly(dt: float, who: Array) -> void:
	var on := _aboard()
	if not on and not wings.up() and not _near():
		if _seated():
			car.set("ignition", false)
			_leave()
		return
	if who[0] == null:
		who[0] = self
	intent.jump = false
	if wings.wrecked(dt):
		going = false
		return
	if car.get("brake") == true:          # somebody pulled the red lever
		going = false
		wings._still()
		return
	if waiting >= 0.0 and (not box.calls_in() or box.halted):
		waiting = -1.0                       # he doesn't have to wait any more
	if not on or box.halted:
		if going:
			say("Landing. It only flies with someone inside." if not on else "Landing. The red button makes him fly on.")
		going = false
		wings.land(dt)
		return
	if wings.dry():
		say("The tank is nearly empty, so I'm landing." if wings.up() else "Not enough fuel to fly. Fill it up.")
		going = false
		wings.land(dt)
		return
	if not going:
		var scene := get_tree().current_scene
		road = scene.get_node_or_null(^"Road") if scene else null
		if road == null or not road.has_method("_line") or not road.has_method("_nearest"):
			road = null
			say("There's no road here.")
			wings.land(dt)
			return
		going = true
		_told = ""
		_pick_way(_along())
		wings.begin()
		if not wings.up():                    # it's standing at one of them now
			_find_stops(_along())
			for e: Array in stops:
				if absf(float(e[0]) - _along()) < 90.0:
					done[(e[1] as Object).get_instance_id()] = true
	if _lands_at_stop(dt):
		return
	wings.go(dt)

# At a building he comes down, waits like he does with a car, and takes off again.
func _lands_at_stop(dt: float) -> bool:
	if waiting >= 0.0:
		if wings.up():
			wings.land(dt)
			return true
		if waiting == INF:
			waiting = box.wait()
			say("A building. Stopping for %d seconds." % int(waiting))
		waiting = maxf(waiting - dt, 0.0)
		if waiting < 10.0 and waiting > 0.0:
			say("Leaving in 10 seconds.")
		if waiting > 0.0:
			wings.land(dt)
			return true
		waiting = -1.0
		say("Here we go.")
		wings.begin()
		return false
	if not box.calls_in():
		return false
	var s := _along()
	_look_t -= dt
	if _look_t <= 0.0:
		_look_t = 1.0
		_find_stops(s)
	var e: Variant = wings.next_stop(s)
	if e == null:
		return false
	at_stop = e[1]
	done[(e[1] as Object).get_instance_id()] = true
	waiting = INF
	wings.at_building(float(e[0]))
	wings.land(dt)
	return true

# In the air, on its side or on its roof he keeps his hands still. Lying there for a few seconds it's put back on its wheels.
func _crashed(dt: float) -> bool:
	var up := car.global_basis.y.normalized().y
	var on := 0
	for w: Node in car.get("wheels"):
		on += int(w.get("mounted") == true and w.get("contact") == true)
	if on >= mini(2, (car.get("wheels") as Array).size() - 1) and up > 0.45:
		_over = 0.0
		return false
	intent.move = Vector2.ZERO
	yard = null
	_pedal = 0.0
	_clear = false
	_over = _over + dt if up < 0.45 and car.linear_velocity.length() < 1.0 else 0.0
	if _over > 3.5 and car.has_method("flip_upright"):
		_over = 0.0
		say("Oops. Back on the wheels.")
		car.call("flip_upright")
	return true

func _hold() -> void:
	if "handbrake_on" in car:
		car.set("handbrake_on", true)

func _drop_brake() -> void:
	if "handbrake_on" in car:
		car.set("handbrake_on", false)

func _stop() -> void:
	var v: float = car.call("forward_speed")
	if absf(v) < 0.8:
		intent.move = Vector2.ZERO
		_hold()
	else:
		# He keeps it on the road until it stands. What the bend needs of the grip isn't there for the brakes.
		var used := clampf(v * absf(car.angular_velocity.y) / maxf(_holds.x, 1.0), 0.0, 1.0)
		intent.move = Vector2(_keeps(v), -clampf(absf(v) * 0.12, 0.25, 0.7) * maxf(sqrt(1.0 - used * used), 0.3) * signf(v))

# How he turns the wheel to stay in his lane, or on the dirt track, when he isn't going anywhere any more.
func _keeps(v: float) -> float:
	if v < 0.8 or way == 0.0 or road == null or not is_instance_valid(road):
		return 0.0
	var s := _along()
	var spot: Vector3
	if track.is_empty():
		if _off_road(s) > 12.0:
			return 0.0
		spot = _lane(s + way * clampf(5.0 + v * 0.75 + _long * 0.6, 8.0, 78.0), _side)
	else:
		var p: Vector2 = _track_at(_track_pos() + clampf(4.0 + v * 0.8 + _long * 0.5, 6.0, 14.0))[0]
		spot = Vector3(p.x, 0.0, p.y)
	var a := _toward(spot, v)
	return a.x if absf(a.y) < 1.4 else 0.0

# How far he turns the wheel to get to a spot, and in which direction it is.
func _toward(spot: Vector3, v: float) -> Vector2:
	spot.y = _here().y
	var goal := car.to_local(FloatingOrigin.to_local_of(car, spot))
	var ang := atan2(goal.x, -goal.z)
	var lim: float = float(car.get("max_steer")) * clampf(1.0 - absf(v) / float(car.get("steer_fade_speed")), 0.35, 1.0)
	var off := maxf(Vector2(goal.x, goal.z).length(), 3.0)
	var angle := atan(2.0 * _long * sin(ang) / off)
	# Fast, the tyres slip and the car turns less than the wheels say. He feels that, and turns them until it comes round.
	if v > 10.0 and absf(ang) < 0.6 and str(car.get("vclass")) != "bike":
		var miss := 2.0 * v * sin(ang) / off + car.angular_velocity.dot(car.global_basis.y)
		_more = clampf(_more + miss * get_physics_process_delta_time() * 0.9, -0.09, 0.09)
		angle += clampf(miss * 0.30, -0.10, 0.10) + _more
	else:
		_more = 0.0
	return Vector2(clampf(angle / maxf(lim, 0.05), -1.0, 1.0), ang)

func say(t: String) -> void:
	# Never the same thing twice in a row, not even after he has said something else.
	if t != _told and (not _said.has(t) or Time.get_ticks_msec() - int(_said[t]) > 20000):
		_told = t
		_said[t] = Time.get_ticks_msec()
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
	_long = clampf(z1 - z0, 1.2, 8.0) if z1 > z0 else 2.5
	_axle = z1 if z1 > z0 else 1.2
	var b: AABB = car.get("_body_box")
	_front = -b.position.z
	_nose = b.position.y + minf(b.size.y * 0.35, 0.8)
	yard = null
	_wait = 0.0
	_still = 0.0
	_pedal = 0.0
	_slowing = false
	var s := _along()
	_find_track(s)
	_pick_way(s)
	if _about and track.is_empty():
		way = -way
		_about = false
	going = true
	_told = ""
	_clear = false           # looks before he sets off
	_no_way = 0
	_find_stops(s)
	# The building you start at doesn't count.
	for e: Array in stops:
		if absf(float(e[0]) - s) < 40.0:
			done[(e[1] as Object).get_instance_id()] = true
	return true

# ---- where the road is

func _here() -> Vector3:
	return FloatingOrigin.to_world_of(car, car.global_position)

# Which way along the road: the way the car looks, or forward if it looks across.
func _pick_way(s: float) -> void:
	way = 1.0 if (_line(s)[1] as Vector3).dot(-car.global_basis.z) > -0.3 else -1.0

func _off_road(s: float) -> float:
	var w := _here()
	var m: Vector3 = _line(s)[0]
	return Vector2(m.x - w.x, m.z - w.z).length()

func _along() -> float:
	var w := _here()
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

# At a house or a lake the dirt track leads to the road. Anywhere else off the road he heads straight for it.
func _find_track(s: float) -> void:
	track = PackedVector2Array()
	_run = PackedFloat32Array()
	var off := _off_road(s)
	if off < 9.0:
		return
	var w := _here()
	var at := Vector2(w.x, w.z)
	var best := minf(ON_TRACK, off)
	for g in TRACKS:
		for t: Node in get_tree().get_nodes_in_group(g):
			var line: PackedVector2Array = t.get("_xz")
			for i in line.size() - 1:
				var d := Geometry2D.get_closest_point_to_segment(at, line[i], line[i + 1]).distance_to(at)
				if d < best:
					best = d
					track = line.duplicate()
	if track.is_empty():
		var m: Vector3 = _line(s)[0]
		track = PackedVector2Array([at, Vector2(m.x, m.z)])
	elif _road_gap(track[0]) < _road_gap(track[track.size() - 1]):
		track.reverse()
	var n := 0.0
	for i in track.size():
		if i > 0:
			n += track[i].distance_to(track[i - 1])
		_run.append(n)

func _road_gap(p: Vector2) -> float:
	var k: int = road.call("_nearest", 778000 + int(car.get_instance_id() % 1000), Vector3(p.x, 0, p.y))
	var best := INF
	for i in range(k - 1, k + 2):
		var a: Vector3 = (road.call("_frame", i) as Array)[0]
		best = minf(best, Vector2(a.x, a.z).distance_to(p))
	return best

func _track_at(q: float) -> Array:
	for i in track.size() - 1:
		if q <= _run[i + 1] or i == track.size() - 2:
			var d := (track[i + 1] - track[i]).normalized()
			return [track[i] + d * (maxf(q, 0.0) - _run[i]), d]
	return [track[0], Vector2.RIGHT]

func _track_pos() -> float:
	var w := _here()
	var at := Vector2(w.x, w.z)
	var best := INF
	var q := 0.0
	for i in track.size() - 1:
		var c := Geometry2D.get_closest_point_to_segment(at, track[i], track[i + 1])
		if c.distance_to(at) < best:
			best = c.distance_to(at)
			q = _run[i] + track[i].distance_to(c)
	return q

func _find_stops(s: float) -> void:
	stops.clear()
	for set_: Node in get_tree().get_nodes_in_group(&"tld_building_sets"):
		if set_.get("towers") == true or not set_.get("_built") is Dictionary:
			continue
		for j: Variant in set_.get("_built"):
			var b: Variant = set_.get("_built")[j]
			if not b is Node3D or not is_instance_valid(b) or not (b as Node3D).is_inside_tree():
				continue
			if (b as Node3D).global_position.distance_to(car.global_position) > (1000.0 if wings else 450.0):
				continue
			var w := FloatingOrigin.to_world_of(car, (b as Node3D).global_position)
			var best := INF
			var at := 0.0
			for n in range(-6, 95 if wings else 45):
				var q := s + way * n * 10.0
				var p: Vector3 = _line(q)[0]
				var d := Vector2(p.x - w.x, p.z - w.z).length()
				if d < best:
					best = d
					at = q
			if best < STOP_NEAR:
				stops.append([at, b])

# ---- driving

# The spot on the right-hand lane this far along the road.
func _lane(s: float, side := 1.0) -> Vector3:
	var l := _line(s)
	return (l[0] as Vector3) + ((l[1] as Vector3) * way).cross(Vector3.UP).normalized() * LANE * side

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
		_stop()
		return
	var s := _along()
	_look_t -= dt
	if _look_t <= 0.0:
		_look_t = 2.0
		_find_stops(s)
	var want: float = box.aim() / 3.6
	var far := clampf(5.0 + absf(v) * 0.75 + _long * 0.6, 8.0, 78.0)
	_side_t = maxf(_side_t - dt, 0.0)
	if not minds:
		if _side_t <= 0.0:
			_side = 1.0
	else:
		_traffic_t -= dt
		if track.is_empty() and not _about:
			if _traffic_t <= 0.0:
				_traffic_t = 0.1
				_traffic(s, v, minf(want, _bend))
		else:
			_cap = INF
			_pass = null
			_to_side = 1.0
		if _side_t <= 0.0:
			_side = move_toward(_side, _to_side, dt * 0.85)
	if not track.is_empty() and _off_road(s) < 4.5:
		track = PackedVector2Array()
		_pick_way(s)
		if _about:
			way = -way
			_about = false
			_clear = false
			_find_stops(s)
	# Turning around: he stops first, then he looks how he gets the car round.
	if _about and track.is_empty():
		waiting = -1.0
		yard = null
		if absf(v) > 0.8:
			intent.move = Vector2(_keeps(v), -0.6 * signf(v))
			return
		_about = false
		way = -way
		_clear = false
		_no_way = 0
		_still = 0.0
		_pedal = 0.0
		_slowing = false
		_find_stops(s)
		for e: Array in stops:
			if absf(float(e[0]) - s) < 40.0:
				done[(e[1] as Object).get_instance_id()] = true
	var spot: Vector3        # where he steers to, in world space
	if track.is_empty():
		_scan_t -= dt
		if _scan_t <= 0.0:
			_scan_t = 0.08
			_bend = _bends(s, v)
		want = minf(minf(want, _bend), _cap)
		# Off his lane in a fast bend: a little slower until he's back on it.
		var off := absf(((_here() - _lane(s, _side)) * Vector3(1, 0, 1)).dot((_line(s)[1] as Vector3).cross(Vector3.UP)))
		if off > 1.3 and v > 12.0 and absf(v * car.angular_velocity.y) > _holds.x * 0.35:
			_trust = maxf(_trust - dt * 0.35, 0.5)
		else:
			_trust = minf(_trust + dt * 0.003, 1.0)
		if off > 1.0 and v > 15.0:
			want = minf(want, v * lerpf(1.0, 0.8, clampf(off - 1.0, 0.0, 1.0)))
		spot = _lane(s + way * far * lerpf(1.0, 0.7, clampf(off * 0.4 - 0.2, 0.0, 1.0)), _side)
	else:
		want = minf(want, 9.5)
		far = clampf(4.0 + absf(v) * 0.8 + _long * 0.5, 6.0, 14.0)
		var q := _track_pos()
		var bend := absf((_track_at(q)[1] as Vector2).angle_to(_track_at(q + 14.0)[1]))
		if bend > 0.1:
			want = minf(want, sqrt(SIDEWAYS * 14.0 / bend))
		var left := _run[_run.size() - 1] - q
		if left < far:
			want = minf(want, 4.5)     # onto the road
			spot = _lane(s + way * maxf(far - left, 3.0))
		else:
			var p: Vector2 = _track_at(q + far)[0]
			spot = Vector3(p.x, 0.0, p.y)
	# The next building.
	if waiting >= 0.0:
		waiting = waiting - dt if box.calls_in() else 0.0      # told not to stop any more
		want = 0.0
		if waiting < 10.0 and waiting > 0.0:
			say("Leaving in 10 seconds.")
		if waiting <= 0.0:
			waiting = -1.0
			if is_instance_valid(at_stop):
				done[at_stop.get_instance_id()] = true
			say("Here we go.")
	elif box.calls_in() and track.is_empty():
		for e: Array in stops:
			if not is_instance_valid(e[1]) or done.has((e[1] as Object).get_instance_id()):
				continue
			var left := (float(e[0]) - s) * way
			if left < -8.0:
				continue
			want = minf(want, sqrt(2.0 * HARD * 0.6 * maxf(left - 1.0, 0.0)))
			if left < 4.0 and absf(v) < 0.8:
				waiting = box.wait()
				at_stop = e[1]
				say("A building. Stopping for %d seconds." % int(waiting))
	# Steering: at that spot.
	var to_spot := _toward(spot, v)
	var ang := to_spot.y
	if yard == null and waiting < 0.0 and absf(v) < 1.5 and Time.get_ticks_msec() > _no_way and (absf(ang) > 1.0 or not _clear):
		_plan(s)
	if yard != null:
		_manoeuvre(dt, v)
		return
	var turn := to_spot.x
	if absf(ang) > 1.4:
		turn = signf(ang)
		want = minf(want, 4.0)
	# Anything in the way.
	var free := _free(v)
	if free < INF:
		# Something that drives off ahead of him isn't a wall: he only has to slow down to what it does.
		want = minf(want, sqrt(_hit_v * _hit_v + 2.0 * maxf(HARD, _holds.y * 0.5 * box.eager()) * maxf(free - 3.0 - _hit_v * 0.5, 0.0)))
	if want < 0.3:
		_pedal = 0.0
		if absf(v) < 0.8:
			intent.move = Vector2.ZERO
			_hold()
		else:
			intent.move = Vector2(turn, -clampf(absf(v) * 0.25, 0.25, 0.8))
		# Blocked by something that doesn't move: a little back, then round it.
		if waiting < 0.0 and (free < 6.0 or _cap < 0.3 and _pass == null):
			_still += dt
			if _still > 4.0:
				_still = 0.0
				_side = -1.0 if _side > 0.0 else 1.0
				_side_t = 9.0
				_plan(s)
		return
	_drop_brake()
	intent.move = Vector2(turn, _foot(want - v, want, v, dt))
	if _pedal > 0.3 and absf(v) < 0.4:
		_still += dt
		if _still > 4.0:
			_still = 0.0
			_plan(s)
	else:
		_still = maxf(_still - dt, 0.0)

# ---- other cars on the road

# Where another car is: [how far ahead of him, how far right of the middle, how fast it goes his way, half its length]
func _where(c: Node3D, s: float) -> Array:
	var w := FloatingOrigin.to_world_of(c, c.global_position)
	var q := s + (w - _here()).dot(_line(s)[1])
	var l := _line(q)
	for i in 3:
		q += (w - (l[0] as Vector3)).dot(l[1])
		l = _line(q)
	var dir := (l[1] as Vector3) * way
	var box_: Variant = c.get("_body_box")
	return [(q - s) * way, (w - (l[0] as Vector3)).dot(dir.cross(Vector3.UP).normalized()), (c as RigidBody3D).linear_velocity.dot(dir), clampf(box_.size.z * 0.5, 1.0, 9.0) if box_ is AABB else 2.3]

# Behind a slower car he keeps his distance, and goes round it when the other lane is free for long enough. Cars that come the
# other way get room, more of it when they cut the corner.
func _traffic(s: float, v: float, free_speed: float) -> void:
	_cap = INF
	_to_side = 1.0
	free_speed = minf(free_speed, maxf(v, 8.0) + 12.0)       # what he'll really get to while he's at it
	var mine := LANE * _side
	var lead := INF
	var lead_v := 0.0
	var lead_car: Node3D
	var lead_len := 2.3
	var lead_at := LANE          # how far right of the middle it is
	var oncoming := []           # [how far, how fast it comes]
	var passing := []
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if c == car or not c is RigidBody3D or (c as Node3D).global_position.distance_squared_to(car.global_position) > 422500.0:
			continue
		var w := _where(c as Node3D, s)
		if absf(w[1]) > 5.0 or w[0] < -40.0:
			continue
		if c == _pass:
			passing = w
		if w[2] < -1.5:
			if w[0] > 0.0:
				oncoming.append([w[0], -w[2]])
				# Coming at him: over to the right, and slower the further it's over the middle.
				if w[0] < 40.0 + (v - w[2]) * 3.0:
					_to_side = maxf(_to_side, 1.25 if w[1] < -1.0 else 1.75)
					if w[1] > -0.4 and w[0] < 25.0 + (v - w[2]) * 2.0:
						_cap = minf(_cap, maxf(free_speed * 0.45, 5.0))
			continue
		var gap: float = w[0] - w[3] - _front
		if w[0] > 0.0 and absf(w[1] - LANE) < 2.5 and gap < lead:
			lead = gap
			lead_v = maxf(w[2], 0.0)
			lead_car = c
			lead_len = w[3]
			lead_at = w[1]
	var hard := maxf(HARD, _holds.y * 0.5 * box.eager())
	# Still going round one?
	if _pass != null:
		if not is_instance_valid(_pass) or passing.is_empty() or passing[0] < -(passing[3] + _long + 7.0 + v * 0.3) or passing[2] > v + 4.0 and passing[0] > 25.0:
			_pass = null
		else:
			var left: float = passing[0] + passing[3] + _long + 8.0
			var t := left / maxf(maxf(free_speed, v) - maxf(passing[2], 0.0), 1.5)
			var meets := oncoming.any(func(o: Array) -> bool: return o[0] < (v + o[1]) * (t + 1.0) + 10.0)
			if meets and _by < 0.3 and passing[0] > passing[3] + _front * 0.5:
				_pass = null         # not enough room after all: back behind it
			else:
				_to_side = _by
	# One that just stands there, maybe right in the middle: past it where there's more room, over the edge of the road if need be.
	var room := 2.3
	if lead_v < 0.6 and lead < INF:
		var wide: float = ((car.get("_body_box") as AABB).size.x + _width(lead_car)) * 0.5 + 0.45
		room = wide - 0.2
		if _pass == null and lead < 45.0 + v * 2.5:
			var right := lead_at + wide
			var left := lead_at - wide
			if right <= 3.5:
				_pass = lead_car
				_by = maxf(right / LANE, 1.0)
				_to_side = _by
			elif left >= -3.5 and not oncoming.any(func(o: Array) -> bool: return o[0] < lead + 40.0 + o[1] * 6.0):
				_pass = lead_car
				_by = minf(left / LANE, 1.0)
				_to_side = _by
	if _pass == null and lead < INF:
		var gain := free_speed - lead_v
		if lead < 14.0 + v * 2.2 and gain > 2.5:
			var t := (lead + 2.0 * lead_len + 2.0 * _long + 12.0) / gain + 1.5
			if _lane_free(s, free_speed * t, oncoming, free_speed, t):
				_pass = lead_car
				_by = -1.0
				_to_side = -1.0
	# Behind it, or not yet out of its way: no closer than that.
	if lead < INF and (_pass == null or absf(mine - lead_at) < room):
		var keep := 5.0 + lead_v * 0.9
		var near := lead - (keep if _pass == null else 3.0)
		_cap = minf(_cap, sqrt(lead_v * lead_v + 2.0 * hard * 0.7 * near) if near > 0.0 else maxf(lead_v + near * 0.6, 0.0))
		if _pass != null and lead_v < 0.6 and lead > 0.8:
			_cap = maxf(_cap, 1.6)       # he can only get round it if he keeps rolling
	elif _pass != null and lead_v < 0.6 and lead < 12.0:
		_cap = minf(_cap, 11.0)          # close past it, not at full speed

func _width(c: Node) -> float:
	var b: Variant = c.get("_body_box") if c else null
	return (b as AABB).size.x if b is AABB else 1.9

# Nothing coming, and the road straight enough to see that, for as long as it takes.
func _lane_free(s: float, reach: float, oncoming: Array, speed: float, t: float) -> bool:
	if reach > 320.0:
		return false
	for o: Array in oncoming:
		if o[0] < (speed + o[1]) * t + 35.0:
			return false
	var bends := 0.0
	var was: Vector3 = _line(s)[1]
	var d := 15.0
	while d < reach + 30.0:
		var now: Vector3 = _line(s + way * d)[1]
		bends += was.angle_to(now)
		was = now
		d += 15.0
	if bends > 0.7:
		return false
	# Somebody standing in the other lane, or a car parked there.
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if c == car or not c is RigidBody3D:
			continue
		var w := _where(c as Node3D, s)
		if w[0] > 0.0 and w[0] < reach + 15.0 and w[2] > -1.5 and absf(w[1] + LANE) < 2.3:
			return false
	return true

# How hard the tyres that are on right now can push the car sideways and hold it back, on this ground, in this weather. High-grip
# wheels, worn tyres, a wheel that's missing: it's all in there. A tall car is limited by where it would tip over.
func _grip() -> Vector2:
	var hold := 0.0
	var side := 0.0
	var wide := 0.0
	var n := 0
	for w: Node3D in car.get("wheels"):
		wide = maxf(wide, absf(w.position.x))
		if w.get("mounted") != true:
			continue
		var ground := VehicleSurfaces.info(w.get("surface"))
		var g := maxf(float(ground.grip), float(car.get("min_ground_grip"))) * Vehicle.tyre_grip(w) * Vehicle.wet_grip(w.global_position)
		hold += g
		side += g * float(ground.side) * float(w.get_meta(&"side_k", 1.0))
		n += 1
	if n == 0:
		return _holds
	var k := float(car.get("grip")) * 9.81 / float(n)
	var most := side * k * float(car.get("side_grip"))
	if str(car.get("vclass")) != "bike":
		var tall := maxf(_height() + car.center_of_mass.y, 0.3)
		most = minf(most, 9.81 * wide / tall * 0.85)
	var stop := minf(hold * k, float(car.get("brake_force")) / maxf(car.mass, 1.0))
	return Vector2(clampf(most, 1.5, 40.0), clampf(stop, 1.5, 40.0))

# How fast he may be now so that he's slow enough for every bend he can reach. With the dial low he drives gently; the further it's
# turned the more of the grip he uses, and flat out nearly all of it.
func _bends(s: float, v: float) -> float:
	if Time.get_ticks_msec() / 1000.0 > _holds_t:
		_holds_t = Time.get_ticks_msec() / 1000.0 + 0.6
		_holds = _grip()
	var eager: float = box.eager()
	var side := lerpf(minf(SIDEWAYS, _holds.x * 0.6), _holds.x * 0.62, eager) * _trust
	var hard := lerpf(minf(HARD, _holds.y * 0.6), _holds.y * 0.68, eager)
	var full := maxf(_holds.x * _trust, side)
	var reach := clampf(v * v / (2.0 * hard) * 1.35 + 45.0, 60.0, 750.0)
	# First what every bit of road ahead allows by itself: [speed squared, how much it bends, how long it is].
	var most := PackedFloat32Array()
	var bent := PackedFloat32Array()
	var long := PackedFloat32Array()
	var step := 7.0
	var was: Vector3 = _line(s - way * step * 0.5)[1]
	var d := 0.0
	# The tops of hills: over a certain speed the car takes off there. It keeps at least a part of its weight on the wheels.
	var light := lerpf(0.35, 0.55, eager) * 9.81
	var y0: float = (_line(s - way * step)[0] as Vector3).y
	var y1: float = (_line(s)[0] as Vector3).y
	var slope := (y1 - y0) / step
	while d < reach:
		var top := 999.0 * 999.0
		var y2: float = (_line(s + way * (d + step))[0] as Vector3).y
		var after := (y2 - y1) / step
		if slope - after > 0.004:
			top = minf(top, light * step / (slope - after))
		slope = after
		y1 = y2
		var now: Vector3 = _line(s + way * (d + step * 0.5))[1]
		var turn := was.angle_to(now)
		if turn > 0.004:
			top = minf(top, side * step / turn)
		most.append(top)
		bent.append(turn / step)
		long.append(step)
		was = now
		d += step
		if d > 150.0:
			step = 11.0 if d < 350.0 else 16.0
	# Then back from the far end: before a bend he has to be slow enough, and in a bend the brakes only get what the bend leaves them.
	var q := 999.0 * 999.0
	for i in range(most.size() - 1, -1, -1):
		var used := clampf(q * bent[i] / full, 0.0, 1.0)
		q = minf(most[i], q + 2.0 * hard * (long[i] if i > 0 else 2.0) * maxf(sqrt(1.0 - used * used), 0.15))
	return sqrt(q)

# Gas and brake. Downhill he lets it roll a little over his speed, then brakes once, gently, until it's back under it. Never on and off.
func _foot(err: float, want: float, v: float, dt: float) -> float:
	var eager: float = box.eager()
	if err < -lerpf(maxf(1.4, want * 0.09), 0.8, eager):
		_slowing = true
	elif err > -0.2:
		_slowing = false
	var to := clampf(err * lerpf(0.35, 0.7, eager), 0.0, 1.0)
	if _slowing:
		to = -clampf(0.10 - err * 0.10, 0.12, 0.35) if err > -4.0 else -clampf(-err * 0.16, 0.35, 0.9)
		if eager > 0.2:
			to = minf(to, -clampf(-err * 0.35 * eager, 0.12, 1.0))
		# Braking hard in a bend pushes it straight on.
		var bend := clampf(v * absf(car.angular_velocity.y) / maxf(_holds.x * _trust, 1.0), 0.0, 1.0)
		to = -minf(-to, maxf(sqrt(1.0 - bend * bend), 0.18))
	if to > 0.0:
		# What the bend uses of the grip isn't there for the engine. And a wheel that spins gets less gas.
		var used := clampf(v * absf(car.angular_velocity.y) / maxf(_holds.x, 1.0), 0.0, 1.0)
		to = minf(to, maxf(sqrt(1.0 - used * used), 0.2))
		if car.has_method("wheel_spin"):
			to *= 1.0 - minf(used * 1.6, 1.0) * clampf(float(car.call("wheel_spin")), 0.0, 1.0) * 0.8
		# The tail comes round: off the gas until it follows again.
		var slides := absf(atan2(car.linear_velocity.dot(car.global_basis.x), maxf(v, 3.0)))
		to *= clampf(1.0 - (slides - 0.07) * 9.0, 0.0, 1.0)
	if to < 0.0 and _pedal > 0.0 or to > 0.0 and _pedal < 0.0:
		_pedal = 0.0
	_pedal = move_toward(_pedal, to, dt * (5.0 if to < -0.35 else 1.0 if to < 0.0 else lerpf(2.5, 5.0, eager)))
	return 0.0 if _pedal < 0.0 and v < 1.2 else _pedal

# ---- getting out of tight spots: a yard, a garage, facing the wrong way

func _plan(s: float) -> void:
	_clear = true
	var line := PackedVector2Array()
	if track.is_empty():
		for i in 14:
			var p := _lane(s + way * (4.0 + i * 5.0), _side)
			line.append(Vector2(p.x, p.z))
	else:
		var q := _track_pos()
		var end := _run[_run.size() - 1]
		for i in 14:
			if q + 3.0 + i * 4.0 < end:
				line.append(_track_at(q + 3.0 + i * 4.0)[0])
	if line.size() < 2:
		return
	yard = Yard.new()
	yard._stand = _height()
	yard.start(car, line, _long, _axle, float(car.get("max_steer")), _not_these())
	_at = 0
	_wait = 0.0

func _height() -> float:
	var at := car.global_position
	var hit := car.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN * 3.0, Layers.WORLD, _not_these()))
	return at.y - (hit.position as Vector3).y if not hit.is_empty() else 0.6

func _manoeuvre(dt: float, v: float) -> void:
	if yard.state == 1:
		_stop()
		yard.look()
		return
	if yard.state < 0:
		# No way out found, but he's on the road, pointed along it, and nothing's ahead: then he simply drives on.
		if _ahead_free() and (_here().distance_to(_tried_at) > 6.0 or _tried < 3):
			_tried = 1 if _here().distance_to(_tried_at) > 6.0 else _tried + 1
			_tried_at = _here()
			_clear = true
			yard = null
			return
		_lost = _here()
		going = false
		yard = null
		say("I'm stuck. Move the car to a clear spot, or press the red button twice to let me try again.")
		return
	var path: Array = yard.path
	var here := Yard.flat(FloatingOrigin.to_world_of(car, car.global_transform * Vector3(0, 0, _axle)))
	# The bit of the path up to where it changes direction.
	var dir: float = path[mini(_at + 1, path.size() - 1)][1]
	var last := _at
	while last + 1 < path.size() and float(path[last + 1][1]) == dir:
		last += 1
	while _at < last and here.distance_squared_to(path[_at + 1][0]) <= here.distance_squared_to(path[_at][0]):
		_at += 1
	var left := here.distance_to(path[last][0])
	for i in range(_at, last):
		left = maxf(left, 0.0)
	if last > _at + 1:
		left = 0.0
		for i in range(_at, last):
			left += (path[i][0] as Vector2).distance_to(path[i + 1][0])
	if last == path.size() - 1 and left < 0.7:
		yard = null
		_pedal = 0.0
		return
	if _at >= last or left < 0.35:
		# Stands still, then the other way.
		if absf(v) > 0.4:
			intent.move = Vector2(0, -0.5 * signf(v))
			return
		_at = last
		_wait = 0.0
		if last >= path.size() - 1:
			yard = null
			return
		_at += 1
		path[_at - 1][1] = path[_at][1]
		_at -= 1
		return
	if here.distance_to(path[_at][0]) > 2.2:
		yard = null
		_clear = false
		return
	# A point a little further on, driven to on a circle, forwards or backwards.
	var aim := _at
	var ahead := clampf(_long * 0.8, 1.6, 3.4)
	while aim < last and here.distance_to(path[aim][0]) < ahead:
		aim += 1
	var g2: Vector2 = path[aim][0]
	if here.distance_to(g2) < 1.2:
		g2 += ((path[last][0] as Vector2) - (path[maxi(last - 1, 0)][0] as Vector2)).normalized() * 1.5
	var goal := car.to_local(FloatingOrigin.to_local_of(car, Vector3(g2.x, _here().y, g2.y))) - Vector3(0, 0, _axle)
	var a := atan2(goal.x, -goal.z * dir)
	var turn := clampf(atan(2.0 * _long * sin(a) / maxf(Vector2(goal.x, goal.z).length(), 1.0)) / maxf(float(car.get("max_steer")), 0.05), -1.0, 1.0)
	_drop_brake()
	var want := clampf(sqrt(1.6 * left), 0.7, 2.6)
	# The wheels first, then the pedal.
	var turned: bool = absf(float(car.get("steer")) / maxf(float(car.get("max_steer")), 0.05) + turn) < 0.35 or absf(v) > 0.6
	var push := 0.0
	if turned:
		# Uphill it takes more gas, and still more when the car doesn't move.
		var climb := clampf(-car.global_basis.z.normalized().y * dir * 4.0, 0.0, 0.45) + clampf((_wait - 0.8) * 0.25, 0.0, 0.45)
		push = clampf((want - v * dir) * 0.45 + (climb if v * dir < want else 0.0), -0.35, minf(0.55 + climb, 1.0))
		if push < 0.0 and v * dir < 0.5:
			push = 0.0
	intent.move = Vector2(turn, push * dir)
	_wait = _wait + dt if absf(v) < 0.15 else 0.0
	if _wait > 5.0:
		_wait = 0.0
		yard = null
		_clear = false

var _tried := 0
var _tried_at := Vector3.INF

func _ahead_free() -> bool:
	if not track.is_empty() or _about:
		return false
	var s := _along()
	if _off_road(s) > 5.0 or (-car.global_basis.z).dot((_line(s)[1] as Vector3) * way) < 0.85 or _free(0.0) < INF:
		return false
	var space := car.get_world_3d().direct_space_state
	for x: float in [-0.8, 0.0, 0.8]:
		var from := car.to_global(Vector3(x, _nose, -_front))
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from - car.global_basis.z * 6.0, Layers.WORLD, _not_these())).is_empty():
			return false
	return true

# ---- what's around

func _not_these() -> Array[RID]:
	var out: Array[RID] = [car.get_rid()]
	for k: StringName in [&"ghost", &"cargo"]:
		var g: Variant = car.get(k)
		if is_instance_valid(g) and g is CollisionObject3D:
			out.append((g as CollisionObject3D).get_rid())
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is CollisionObject3D and (p.get("seat") != null or car.to_local((p as Node3D).global_position).length() < 2.0):
			out.append((p as CollisionObject3D).get_rid())
	return out

# How far it is to something in front of the car, looking along where it steers. INF when the way is clear.
func _free(v: float) -> float:
	var reach := clampf(v * v / (2.0 * maxf(HARD, _holds.y * 0.5 * box.eager())) + 9.0, 9.0, 260.0)
	var out := _not_these()
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is CollisionObject3D and (p.get("seat") != null or car.to_local((p as Node3D).global_position).z > -_front):
			out.append((p as CollisionObject3D).get_rid())
	var best := INF
	_hit_v = 0.0
	var space := car.get_world_3d().direct_space_state
	var dir := (-car.global_basis.z).rotated(car.global_basis.y.normalized(), float(car.get("steer")) * 0.5)
	for x: float in [-0.8, 0.0, 0.8]:
		var from := car.to_global(Vector3(x, _nose, -_front - 0.05))
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach, Layers.VEHICLES | Layers.PROPS | Layers.CHARACTERS, out)
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and not ((hit.collider as Node) is RigidBody3D and (hit.collider as RigidBody3D).mass < 12.0):
			var d := from.distance_to(hit.position)
			if d < best:
				best = d
				_hit_v = maxf((hit.collider as RigidBody3D).linear_velocity.dot(dir), 0.0) if minds and hit.collider is RigidBody3D else 0.0
	return best
