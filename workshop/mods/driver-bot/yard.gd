extends RefCounted
# Works out how to get from where the car stands to the way it has to go: forwards and backwards, as often as it takes, round
# whatever is in the way. It tries short bits of driving in the car's own turning circle and keeps the ones that fit. A few of them
# each frame, so nobody notices.

const STEP := 0.9            # metres of driving per bit
const TURNS := 24.0          # directions it tells apart in a full circle
const CELL := 0.7
const MOST := 2600           # gives up after this many
const BUDGET := 1500         # millionths of a second for every picture the game draws
const BACK := 1.35           # driving backwards counts this much more
const SWITCH := 3.5          # changing direction counts as this many metres

var car: RigidBody3D
var state := 0               # 1 looking, 2 found, -1 there's no way
var path: Array = []         # [where the back axle is (Vector2, flat world space), 1 or -1: forwards or backwards]
var _line := PackedVector2Array()    # where it has to go
var _axle := 1.2
var _long := 2.5
var _radius := 5.0
var _shape: BoxShape3D
var _mid := Vector3.ZERO     # middle of the box, from the back axle
var _out: Array[RID] = []
var _open: Array = []        # heap of [cost, number]
var _nodes: Array = []       # [x, z, heading, direction, steer, cost so far, came from, height]
var _seen := {}
var _frame := -1

static func flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)

func start(of: RigidBody3D, line: PackedVector2Array, long: float, axle: float, steer: float, not_these: Array[RID]) -> void:
	car = of
	_line = line
	_long = long
	_axle = axle
	_out = not_these
	_radius = long / tan(clampf(steer * 0.88, 0.15, 1.0))
	path = []
	_open = []
	_nodes = []
	_seen = {}
	state = 1
	var b: AABB = car.get("_body_box")
	_shape = BoxShape3D.new()
	# From a kerb's height above the ground up to the roof, a hand wider than the car.
	var low := 0.34 - _stand
	_shape.size = Vector3(b.size.x + 0.25, maxf(b.end.y - low, 0.4), b.size.z + 0.3)
	_mid = Vector3(b.get_center().x, low + _shape.size.y * 0.5, b.get_center().z - axle)
	# Things he already stands in or on don't count, and if he's right up against a wall he measures himself a bit tighter.
	var space := car.get_world_3d().direct_space_state
	var s := PhysicsShapeQueryParameters3D.new()
	s.collision_mask = Layers.WORLD | Layers.VEHICLES | Layers.PROPS
	for i in 5:
		s.shape = _shape
		s.exclude = _out
		s.transform = car.global_transform * Transform3D(Basis(), Vector3(0, 0, axle) + _mid)
		var wall := false
		for h: Dictionary in space.intersect_shape(s, 24):
			if h.collider is RigidBody3D:
				_out.append((h.collider as RigidBody3D).get_rid())
			else:
				wall = true
		if not wall:
			break
		_shape.size -= Vector3(0.14, 0.1, 0.16)
	var w := FloatingOrigin.to_world_of(car, car.global_transform * Vector3(0, 0, axle))
	var f := -car.global_basis.z
	_add([w.x, w.z, atan2(f.x, f.z), 0.0, 0.0, 0.0, -1, car.global_position.y])

# Where on the line it is, how far off, and how it's pointed there.
func _to_line(p: Vector2, heading: float) -> Array:
	var best := INF
	var at := 0
	for i in _line.size() - 1:
		var d := Geometry2D.get_closest_point_to_segment(p, _line[i], _line[i + 1]).distance_squared_to(p)
		if d < best:
			best = d
			at = i
	var d2 := _line[at + 1] - _line[at]
	return [sqrt(best), absf(angle_difference(heading, atan2(d2.x, d2.y))), at]

func _guess(n: Array) -> float:
	var l := _to_line(Vector2(n[0], n[1]), n[2])
	return maxf(float(l[0]) - 1.5, 0.0) + maxf(float(l[1]) - 0.35, 0.0) * _radius * 0.9

func _add(n: Array) -> void:
	var key := Vector4i(roundi(float(n[0]) / CELL), roundi(float(n[1]) / CELL), posmod(roundi(float(n[2]) / TAU * TURNS), int(TURNS)), int(n[3]))
	if _seen.has(key) and float(_seen[key]) <= float(n[5]) + 0.01:
		return
	_seen[key] = n[5]
	_nodes.append(n)
	_push([float(n[5]) + _guess(n) * 1.25, _nodes.size() - 1])

func _push(e: Array) -> void:
	_open.append(e)
	var i := _open.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if _open[p][0] <= _open[i][0]:
			break
		var t: Array = _open[p]
		_open[p] = _open[i]
		_open[i] = t
		i = p

func _pop() -> Array:
	var top: Array = _open[0]
	var last: Array = _open.pop_back()
	if not _open.is_empty():
		_open[0] = last
		var i := 0
		while true:
			var c := i * 2 + 1
			if c >= _open.size():
				break
			if c + 1 < _open.size() and _open[c + 1][0] < _open[c][0]:
				c += 1
			if _open[i][0] <= _open[c][0]:
				break
			var t: Array = _open[c]
			_open[c] = _open[i]
			_open[i] = t
			i = c
	return top

# True when it's finished, one way or the other.
func look() -> bool:
	if state != 1:
		return true
	# Only a little at a time, and once per picture. When the game is slow it works out the physics several times for each one.
	if _frame == Engine.get_process_frames():
		return false
	_frame = Engine.get_process_frames()
	var space := car.get_world_3d().direct_space_state
	var until := Time.get_ticks_usec() + BUDGET
	while Time.get_ticks_usec() < until:
		if _open.is_empty() or _nodes.size() > MOST:
			state = -1
			_done()
			return true
		var i: int = _pop()[1]
		var n: Array = _nodes[i]
		var l := _to_line(Vector2(n[0], n[1]), n[2])
		if float(l[0]) < 2.2 and float(l[1]) < 0.5 and (float(n[3]) >= 0.0):
			_trace(i)
			return true
		for dir: float in [1.0, -1.0]:
			for steer: float in [0.0, -1.0, 1.0, -0.5, 0.5]:
				var h: float = float(n[2]) - steer * dir * STEP / _radius
				var m := (float(n[2]) + h) * 0.5
				var x := float(n[0]) + sin(m) * STEP * dir
				var z := float(n[1]) + cos(m) * STEP * dir
				var y := _fits(space, x, z, h, n[7])
				if is_nan(y):
					continue
				var cost := float(n[5]) + STEP * (1.0 if dir > 0.0 else BACK) + absf(steer - float(n[4])) * 0.25
				if float(n[3]) != 0.0 and float(n[3]) != dir:
					cost += SWITCH
				_add([x, z, h, dir, steer, cost, i, y])
	return false

# Its height there, or not a number if the car doesn't fit.
func _fits(space: PhysicsDirectSpaceState3D, x: float, z: float, heading: float, was: float) -> float:
	var at := FloatingOrigin.to_local_of(car, Vector3(x, 0.0, z))
	at.y = was
	var b := Basis(Vector3.UP, heading + PI)
	var mid := at + b * Vector3(0, 0, _mid.z)
	var ground := _ground(space, mid)
	if ground.is_empty() or (ground.normal as Vector3).y < 0.75:
		return NAN
	var foot: Vector3 = ground.position
	var y := foot.y + _stand
	if absf(y - was) > 0.6:
		return NAN
	# On a slope the car leans with it. A level box as long as a bus would dig its nose into the road. The slope is taken from under
	# the middle half of the car, so a low wall in front of it doesn't count as a hill.
	var half := b * Vector3(0, 0, _shape.size.z * 0.25)
	var back := _ground(space, mid + half)
	var front := _ground(space, mid - half)
	if not back.is_empty() and not front.is_empty():
		var along := (back.position as Vector3) - (front.position as Vector3)
		if absf(along.y) < 0.45 * _shape.size.z * 0.5:
			var lean := along.normalized()
			var right := Vector3.UP.cross(lean).normalized()
			b = Basis(right, lean.cross(right), lean)
	var s := PhysicsShapeQueryParameters3D.new()
	s.shape = _shape
	s.exclude = _out
	s.collision_mask = Layers.WORLD | Layers.VEHICLES | Layers.PROPS
	s.transform = Transform3D(b, foot + b * Vector3(_mid.x, _stand + _mid.y, 0.0))
	for h: Dictionary in space.intersect_shape(s, 6):
		var c := h.collider as Node
		if not (c is RigidBody3D and (c as RigidBody3D).mass < 12.0):
			return NAN
	return y

func _ground(space: PhysicsDirectSpaceState3D, p: Vector3) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.2, p + Vector3.DOWN * 4.0, Layers.WORLD, _out))

var _stand := 0.6            # how high the middle of the car is above the ground

func _trace(i: int) -> void:
	while i >= 0:
		var n: Array = _nodes[i]
		path.push_front([Vector2(n[0], n[1]), float(n[3])])
		i = n[6]
	if path.size() > 1:
		path[0][1] = path[1][1]
	state = 2
	_done()

func _done() -> void:
	_nodes = []
	_open = []
	_seen = {}
