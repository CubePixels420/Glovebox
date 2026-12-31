extends RefCounted
# How he flies a helicopter: up over the wires, then along the road as fast as it goes, always so high over the ground as his dial says.
# He looks at what's ahead of him, so he's over a hill, a tower or a mountain before he gets there. pilot.gd asks for this every step.

const LOW := 15.0            # metres over the ground: just over the wires along the road
const HIGH := 300.0
const START := 60.0
const FAST := 61.0           # m/s with the nose all the way down
const CLIMB := 9.0           # m/s it can go up, and down
const SINK := 7.0
const UP := 7.0              # what he counts on
const EARLY := 7.6          # and what he reckons with far ahead
const LEAD := 1.4            # seconds it takes him to follow the ground
const SIDE := 9.0            # m/s2 in bends
const BRAKE := 3.2
const OVER := 5.0            # metres his skids stay over things
const STEP := 12.0           # so finely he looks at the way ahead,
const NEAR := 420.0          # up to here for everything that stands there,
const FAR := 2600.0          # and up to here for the ground
const WIDE := 15.0           # a bit more than the rotor
const POLES := 11.6          # how high the wires along the road are, and the ones between the big towers
const TOWERS := 41.0

var pilot: Node3D
var car: RigidBody3D
var _tops := {}              # which bit of the way: [where, the ground, what stands there, when he looked, did he look closely]
var _when := 0.0
var _rises := false
var _spot := Vector3.INF     # where he lands
var _down := 0.0
var _bad := 0.0
var _look := 0.0
var _roof := false
var _t := 0.0
var _dry := false

static func fits(c: Object) -> bool:
	return "collective" in c and "rotor" in c and "landed" in c and "height" in c

# Before the tank is empty he looks for a place to land, while there's still enough for that.
func dry() -> bool:
	var full := float(car.get("fuel")) / maxf(float(car.get("fuel_cap")), 1.0)
	_dry = full < (0.09 if _dry else 0.06)
	return _dry

func up() -> bool:
	return car.get("landed") != true

func _still() -> void:
	pilot.intent.move = Vector2.ZERO
	pilot.intent.lift = 0.0

# When it's broken or lies on its side there's nothing to fly. On the ground he puts it right after a while, like he does with a car.
func wrecked(dt: float) -> bool:
	if car.get("broken") != true and not bool(car.call("tipped")) and not (car.has_method("shot_dead") and car.call("shot_dead")):
		_bad = 0.0
		return false
	_still()
	_spot = Vector3.INF
	_rises = false
	if car.get("burnt") == true:
		return true
	_bad = _bad + dt if not up() and car.linear_velocity.length() < 1.0 else 0.0
	if _bad > 6.0:
		_bad = 0.0
		car.call("mend_it")
		pilot.say("Oops. It's mended.")
	return true

# The next building to land at: the one that's so near that he has to begin with it now. Or null.
func next_stop(s: float) -> Variant:
	var v := maxf(car.linear_velocity.dot(-(car.global_basis.z * Vector3(1, 0, 1)).normalized()), 0.0)
	for e: Array in pilot.stops:
		if not is_instance_valid(e[1]) or pilot.done.has((e[1] as Object).get_instance_id()):
			continue
		var left: float = (float(e[0]) - s) * pilot.way
		if left > -60.0 and left < v * v / (2.0 * BRAKE) + 60.0:
			return e
	return null

# Lands there and not where he is now.
func at_building(q: float) -> void:
	# With room to spare first: there are people, signs and fences around a building.
	_spot = _place(pilot._line(q)[0], q, 11.0, 26)
	if _spot == Vector3.INF:
		_spot = _place(pilot._line(q)[0], q)
	_down = 0.0
	_rises = false

func begin() -> void:
	_tops.clear()
	_spot = Vector3.INF
	_rises = true
	_down = 0.0
	_look = 0.0

# ---------- along the road ----------

func go(dt: float) -> void:
	_t += dt
	_spot = Vector3.INF
	_down = 0.0
	if _dead_stick():
		return
	if pilot._about:
		pilot._about = false
		pilot.way = -pilot.way
		_tops.clear()
	var w: Vector3 = pilot._here()
	var s: float = pilot._along()
	var way: float = pilot.way
	var road: Object = pilot.road
	var end := float(road.get("last_segment") + 1 if way > 0.0 else road.get("first_segment")) * 100.0 if "last_segment" in road and "first_segment" in road else way * INF
	var left := (end - s) * way - 30.0
	var flat := Vector3(-car.global_basis.z.x, 0, -car.global_basis.z.z).normalized()
	var v := car.linear_velocity.dot(flat)
	var fast := maxf(v, 0.0)
	# He comes back to the middle of the road little by little.
	var off := (w - (pilot._line(s)[0] as Vector3)) * Vector3(1, 0, 1)
	var fade := maxf(70.0, off.length() * 0.8)
	var high: float = pilot.box.metres()
	# What the ground and the bends ahead ask for.
	var x := 0.0
	var aim_y := -INF
	var floor_y := -INF          # never lower than this
	var want := FAST + 9.0
	var closely := 2             # looks per step
	var roughly := 14
	var here_y := 0.0
	var was: Vector3 = pilot._line(s)[1]
	while x < FAR:
		var q := s + way * x
		var wide := STEP if x < NEAR else 60.0
		var p: Vector3 = (pilot._line(q)[0] as Vector3) + off * exp(-x / fade)
		var key := roundi(q / wide) + (0 if x < NEAR else 1 << 30)
		var e: Array = _tops.get(key, [])
		var close := x < NEAR
		var fresh: bool = not e.is_empty() and (e[0] as Vector3).distance_squared_to(p) < wide * wide
		if not fresh or close and (not e[4] or _t - float(e[3]) > (0.8 if x < 150.0 else 3.0)):
			if close and closely > 0 or not fresh and (roughly > 0 or x < 60.0):
				var well := close and closely > 0
				closely -= int(well)
				roughly -= 1
				e = _see(p, q, well, e if fresh else [])
				_tops[key] = e
		if e.is_empty():
			x += wide
			continue
		var nice := maxf(float(e[1]) + high, float(e[2]) + OVER)
		var safe := maxf(float(e[1]) + minf(high, 14.0), float(e[2]) + OVER * 0.8)
		if x < STEP:
			here_y = e[1]
		var t := x / maxf(fast, 12.0)
		aim_y = maxf(aim_y, nice - EARLY * maxf(t - LEAD, 0.0)) if t >= LEAD * 0.7 or fast < 4.0 else aim_y
		floor_y = maxf(floor_y, safe - UP * maxf(t - 1.0, 0.0))
		# A mountain he can't climb that fast.
		var rise := (maxf(float(e[1]) + 6.0, float(e[2]) + 2.0) - w.y) / UP
		if rise > 0.2:
			want = minf(want, maxf(x - 14.0, 0.0) / rise)
		if x < 700.0:
			var now: Vector3 = pilot._line(q + way * 40.0)[1]
			if x > 0.0:
				var bend := was.angle_to(now) / wide
				if bend > 0.0008:
					want = minf(want, sqrt(SIDE / bend + 2.0 * BRAKE * maxf(x - 20.0, 0.0)))
			was = now
		x += wide
	if left < 900.0:
		want = minf(want, sqrt(2.0 * BRAKE * 0.7 * maxf(left, 0.0)))
		if left < 5.0 and absf(v) < 2.0:
			pilot.say("The road ends here.")
	if _tops.size() > 600:
		_tops.clear()
	# Straight up first, until he's over everything around.
	if _rises:
		_rise(dt, w, maxf(floor_y, here_y + minf(high, LOW)), v)
		return
	var far := clampf(fast * 1.6, 25.0, 110.0)
	var goal: Vector3 = (pilot._line(s + way * minf(far, maxf(left, 1.0)))[0] as Vector3) + off * exp(-far / fade)
	_steer(goal, want, v, far)
	_height(maxf(aim_y, floor_y), w.y)

func _rise(dt: float, w: Vector3, to: float, v: float) -> void:
	_look -= dt
	if not up() and _look <= 0.0:
		_look = 1.0
		_roof = _blocked()
		if _roof:
			pilot.say("There's something over the rotor. Move it out into the open.")
	pilot.intent.move = Vector2(0, clampf(-v * 0.12, -0.4, 0.4) if absf(v) > 2.0 else 0.0)
	pilot.intent.lift = 0.0 if _roof and not up() else 1.0
	if up() and w.y > to - 3.0:
		_rises = false

func _blocked() -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var c := CylinderShape3D.new()
	c.radius = 4.72         # what the blades break on
	c.height = 14.0
	q.shape = c
	q.transform = Transform3D(Basis(), car.global_position + Vector3(0, 3.0 + 7.0, 0))
	q.collision_mask = Layers.WORLD | Layers.VEHICLES
	q.exclude = [car.get_rid()]
	return not car.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

# Nose, turn and speed.
func _steer(goal: Vector3, want: float, v: float, far: float) -> void:
	var to: Vector3 = ((goal - pilot._here()) as Vector3) * Vector3(1, 0, 1)
	var flat := -car.global_basis.z * Vector3(1, 0, 1)
	# Fast, it slides a little in bends, so it counts where it's going and not where its nose is.
	var goes := car.linear_velocity * Vector3(1, 0, 1)
	flat = flat.normalized().lerp(goes.normalized(), smoothstep(12.0, 25.0, v) * 0.85)
	var ang := -flat.signed_angle_to(to, Vector3.UP)
	want = minf(want, lerpf(FAST + 9.0, 7.0, smoothstep(0.35, 1.3, absf(ang))))
	var most := clampf(13.0 / maxf(absf(v), 0.1), 0.24, 1.15)
	var rate := 2.0 * v * sin(ang) / maxf(far, 5.0) if v > 12.0 and absf(ang) < 1.2 else ang * 1.3
	var tilt := clampf(want * want / (FAST * FAST), 0.0, 1.0) + (want - v) * 0.10
	pilot.intent.move = Vector2(clampf(rate / most, -1.0, 1.0), clampf(tilt, -1.0, 1.0))

func _height(to: float, y: float) -> void:
	var vy := clampf((to - y) / LEAD, -SINK, CLIMB)
	if absf(vy) < 0.3:
		pilot.intent.lift = 0.0
	elif vy > 0.0:
		pilot.intent.lift = clampf(vy / CLIMB, 0.06, 1.0)
	else:
		pilot.intent.lift = clampf(vy / SINK, -1.0, -0.06)

# The highest thing on this bit of the way: the ground, and whatever stands on it. Wires can't be felt, so he knows where they are.
func _see(p: Vector3, s: float, well: bool, had: Array) -> Array:
	var land: Object = car.get("_terrain")
	if not is_instance_valid(land):
		land = car.get_tree().get_first_node_in_group(&"alapok_terrain")
	var at := FloatingOrigin.to_local_of(car, p)
	var ground := p.y
	if is_instance_valid(land) and land.has_method("height_at"):
		for q: Vector3 in [Vector3.ZERO, Vector3(5, 0, 0), Vector3(-5, 0, 0), Vector3(0, 0, 5), Vector3(0, 0, -5)] if well else [Vector3.ZERO]:
			var h := float(land.call("height_at", at + q))
			if not is_nan(h):
				ground = maxf(ground, FloatingOrigin.to_world_of(car, Vector3(at.x, h, at.z)).y)
	var top := ground
	var road_ := (pilot._line(s)[0] as Vector3)
	if absf(road_.y - ground) < 20.0 and Vector2(road_.x - p.x, road_.z - p.z).length() < 16.0:
		top = maxf(road_.y, ground) + POLES - OVER + 4.0
	top = maxf(top, ground + _big(p))
	if well:
		var q := PhysicsShapeQueryParameters3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(WIDE, 1.0, WIDE)
		q.shape = b
		q.collision_mask = Layers.WORLD
		var from := ground + 140.0
		q.transform = Transform3D(Basis(), FloatingOrigin.to_local_of(car, Vector3(p.x, from, p.z)))
		q.motion = Vector3(0, -137.0, 0)
		var hit := car.get_world_3d().direct_space_state.cast_motion(q)
		if hit.size() == 2 and hit[0] < 1.0:
			var y := from - 0.5 - 137.0 * hit[0]
			if y > ground + 3.5:
				top = maxf(top, y)
	elif had.size() > 4 and had[4]:
		top = maxf(top, had[2])
	return [p, ground, top, _t, well]

# The high-voltage line now and then crosses the road.
func _big(p: Vector3) -> float:
	var scene := car.get_tree().current_scene
	var big := scene.get_node_or_null(^"BigPower") if scene else null
	var lines: Variant = big.get("_lines") if big else null
	if not lines is Dictionary:
		return 0.0
	var at := Vector2(p.x, p.z)
	for line: PackedVector3Array in (lines as Dictionary).values():
		if line.size() < 2 or at.distance_squared_to(Vector2(line[0].x, line[0].z)) > 36000000.0:
			continue
		for i in line.size() - 1:
			var a := Vector2(line[i].x, line[i].z)
			if a.distance_squared_to(at) < 40000.0 and Geometry2D.get_closest_point_to_segment(at, a, Vector2(line[i + 1].x, line[i + 1].z)).distance_squared_to(at) < 900.0:
				return TOWERS
	return 0.0

# No fuel left in the air: it comes down turning by itself, and at the end he pulls it up.
func _dead_stick() -> bool:
	if not up() or car.get("engine_on") == true or car.get("starter") == true:
		return false
	if float(car.get("fuel")) > 0.05:
		if car.get("ignition") != true:
			car.call("turn_key")
		return false
	pilot.say("The tank is empty.")
	# He gets the speed off while he's high. Near the ground, pulling the nose up would use up the last swing of the rotor.
	var v := car.linear_velocity.dot(-(car.global_basis.z * Vector3(1, 0, 1)).normalized())
	var h := float(car.get("height"))
	pilot.intent.move = Vector2(0, clampf((clampf((h - 30.0) * 0.4, 0.0, 20.0) - v) * 0.12, -1.0, 0.5) if h > 23.0 else 0.0)
	pilot.intent.lift = 1.0 if h < 8.0 else 0.0
	return true

# ---------- down again ----------

# Stops, looks for a clear and level place nearby, and sets it down there.
func land(dt: float) -> void:
	_t += dt
	_rises = false
	if not up():
		_still()
		_spot = Vector3.INF
		_down += dt
		if _down > 3.0 and car.get("engine_on") == true:
			car.set("ignition", false)
		return
	if _dead_stick():
		return
	var w: Vector3 = pilot._here()
	var v := car.linear_velocity.dot(-car.global_basis.z)
	var flat := (car.linear_velocity * Vector3(1, 0, 1)).length()
	if _spot == Vector3.INF:
		_down = 0.0
		pilot.intent.move = Vector2(0, clampf(-v * 0.12, -1.0, 1.0) if absf(v) > 3.0 else 0.0)
		pilot.intent.lift = 0.0
		if flat < 4.0:
			_spot = _place(w)
		return
	var to := (_spot - w) * Vector3(1, 0, 1)
	_down += dt
	var over := to.length() < 2.6 or _down > 150.0
	if over or float(car.get("height")) < 6.0 and to.length() < (7.0 if _down > 60.0 else 3.4):
		_still()
		pilot.intent.lift = -1.0 if flat < 1.8 or float(car.get("height")) < 4.0 else 0.0
		return
	var far := to.length()
	_steer(_spot, clampf(minf(far * 0.28, sqrt(4.0 * far)), 1.2, 45.0), v, far)
	# On the way there as high as it is, or over what's in between.
	var need := w.y
	if pilot.road:
		var s: float = pilot._along()
		var road_y := (pilot._line(s)[0] as Vector3).y      # the ground, and not how high he is himself
		for x: float in [0.0, 20.0, 45.0, 80.0, 130.0, 200.0]:
			if x < far + 20.0:
				var e := _see(Vector3(w.x, road_y, w.z) + to.normalized() * minf(x, far), s, x > 0.0 and x < 50.0, [])
				need = maxf(need, maxf(float(e[1]) + 9.0, float(e[2]) + OVER) - UP * 0.7 * maxf(x / maxf(v, 8.0) - 1.0, 0.0))
	_height(need, w.y)

# Here, or the nearest place along the road. In the mountains that can be a while.
func _place(w: Vector3, at := NAN, room := 7.6, tries := 220) -> Vector3:
	var s: float = at if not is_nan(at) else pilot._along() if pilot.road else 0.0
	if _clear(w, s, room) or pilot.road == null:
		return w
	for i in tries:
		var q := s + ceilf(i * 0.5) * 9.0 * (1.0 if i % 2 == 0 else -1.0)
		var l: Array = pilot._line(q)
		if _slope(l[0]) > 0.13:
			continue
		for side: float in [3.4, -3.4, 0.0]:
			var p := (l[0] as Vector3) + (l[1] as Vector3).cross(Vector3.UP) * side
			if _clear(p, q, room):
				return p
	return w if room < 8.0 else Vector3.INF

# How steep the ground is there. Quick to find out, so it goes first.
func _slope(p: Vector3) -> float:
	var land_: Object = car.get("_terrain")
	if not is_instance_valid(land_) or not land_.has_method("height_at"):
		return 0.0
	var at := FloatingOrigin.to_local_of(car, p)
	return Vector2(float(land_.call("height_at", at + Vector3(3, 0, 0))) - float(land_.call("height_at", at - Vector3(3, 0, 0))), float(land_.call("height_at", at + Vector3(0, 0, 3))) - float(land_.call("height_at", at - Vector3(0, 0, 3)))).length() / 6.0

# Room for the rotor and the tail, no wires, and level enough.
func _clear(p: Vector3, s: float, room := 7.6) -> bool:
	var land_: Object = car.get("_terrain")
	var at := FloatingOrigin.to_local_of(car, p)
	var space := car.get_world_3d().direct_space_state
	var lo := INF
	var hi := -INF
	for q: Vector3 in [Vector3.ZERO, Vector3(2, 0, 2), Vector3(-2, 0, 2), Vector3(2, 0, -2), Vector3(-2, 0, -2), Vector3(6, 0, 0), Vector3(-6, 0, 0), Vector3(0, 0, 6), Vector3(0, 0, -6)]:
		var from := Vector3(at.x + q.x, at.y, at.z + q.z)
		if is_instance_valid(land_) and land_.has_method("height_at"):
			from.y = maxf(from.y, float(land_.call("height_at", from)))
		from.y += 60.0
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 120.0, Layers.WORLD | Layers.VEHICLES, [car.get_rid()]))
		var y := NAN
		if not hit.is_empty():
			y = hit.position.y
		elif is_instance_valid(land_) and land_.has_method("height_at"):
			y = float(land_.call("height_at", from))
		if is_nan(y):
			return false
		if q.length() < 3.0:
			lo = minf(lo, y)
			hi = maxf(hi, y)
		elif y > lo + 1.2:
			return false
	if hi - lo > 0.7:
		return false
	var shape := PhysicsShapeQueryParameters3D.new()
	var c := CylinderShape3D.new()
	c.radius = room
	c.height = 14.0
	shape.shape = c
	shape.transform = Transform3D(Basis(), Vector3(at.x, hi + 1.7 + 7.0, at.z))
	shape.collision_mask = Layers.WORLD | Layers.VEHICLES
	shape.exclude = [car.get_rid()]
	return space.intersect_shape(shape, 1).is_empty() and not _wires(p, s) and _big(p) == 0.0

func _wires(p: Vector3, s: float) -> bool:
	var scene := car.get_tree().current_scene
	var power := scene.get_node_or_null(^"Power") if scene else null
	if power == null or pilot.road == null or not power.has_method("_pole_world"):
		return false
	var n := roundi(s / 50.0)
	var at := Vector2(p.x, p.z)
	var was := Vector2.INF
	for i in range(n - 3, n + 4):
		var o: Vector3 = (power.call("_pole_world", i) as Transform3D).origin
		var now := Vector2(o.x, o.z)
		if was != Vector2.INF and Geometry2D.get_closest_point_to_segment(at, was, now).distance_to(at) < 6.8:
			return true
		was = now
	return false
