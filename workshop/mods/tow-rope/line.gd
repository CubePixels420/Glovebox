extends Node
# The rope between two cars. Every player's game pulls only the car it moves itself, so the owner of a car stays the owner.
# An empty car that hangs on a car you drive becomes yours for as long as you drive, like the game's trailers.

const LONG := 5.0            # metres
const PIECE := 0.15          # one turn of the rope's model
const HOOK := 0.15           # from the hook's mouth to where the rope starts
const LOST := 4.0            # stretched this far, somebody got teleported
const TRAILER := "res://addons/tld_items/tld_trailer.gd"
const DRAW := 150.0

var rope: RigidBody3D
var ends: Array = ["", Vector3.ZERO, "", Vector3.ZERO]   # path of a car, place on it, and the same for the other end
var cars: Array = [null, null]
var _was: Array = [null, null]        # did it hold its brakes when empty?
var _old: Array = [Vector3.INF, Vector3.INF]
var _speed: Array = [Vector3.ZERO, Vector3.ZERO]
var _until := 0
var _asked := 0
var _look := 0.0
var _gone := 0.0
var _drop := 0.0             # how far the middle hangs
var _floor := -INF
var _hooks: Array = [null, null]
var _line: MultiMeshInstance3D

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	rope = get_parent()
	process_physics_priority = 5     # after the cars

# ---------- where it goes on a car ----------

# The front bumper, or the hitch. Cars without a hitch have the rear bumper.
static func place_on(car: Node3D, front: bool) -> Vector3:
	var key := &"glovebox_rope_front" if front else &"glovebox_rope_back"
	if car.has_meta(key):
		return car.get_meta(key)
	var out := Vector3.INF
	if not front:
		var h: Vector3 = (load(TRAILER) as Script).call("hook_of", car)
		if h.is_finite():
			out = h
	if not out.is_finite():
		out = _bumper(car, front)
	car.set_meta(key, out)
	return out

static func _bumper(car: Node3D, front: bool) -> Vector3:
	var box: AABB = car.get("_body_box") if car.get("_body_box") is AABB else AABB(Vector3(-0.8, 0, -2), Vector3(1.6, 1.2, 4))
	var way := -1.0 if front else 1.0
	var from := (box.position.z if front else box.end.z) + way
	var best := Vector3(0, box.position.y + minf(0.35, box.size.y * 0.35), box.position.z if front else box.end.z)
	var far := -INF
	var space := car.get_world_3d().direct_space_state
	for i in 8:
		var y := box.position.y + 0.10 + i * 0.07
		if y > box.get_center().y + 0.1:
			break
		var skip: Array[RID] = []
		for k in 4:
			var q := PhysicsRayQueryParameters3D.create(car.to_global(Vector3(0, y, from)), car.to_global(Vector3(0, y, 0)), Layers.VEHICLES, skip)
			var hit := space.intersect_ray(q)
			if hit.is_empty():
				break
			if hit.collider == car or car.is_ancestor_of(hit.collider as Node):
				var at := car.to_local(hit.position)
				if at.z * way > far + 0.02:
					far = at.z * way
					best = at
				break
			skip.append(hit.rid)
	return best + Vector3(0, 0, way * 0.01)

func at(i: int, smooth := false) -> Vector3:
	var c: Node3D = cars[i]
	return (c.get_global_transform_interpolated() if smooth else c.global_transform) * (ends[i * 2 + 1] as Vector3)

func held(i: int) -> bool:
	return is_instance_valid(cars[i]) and (cars[i] as Node).is_inside_tree()

func both() -> bool:
	return held(0) and held(1)

# ---------- hooking on and off ----------

func hook(i: int, car: Node3D, where: Vector3) -> void:
	_claim()
	var e := ends.duplicate()
	e[i * 2] = str(get_tree().current_scene.get_path_to(car))
	e[i * 2 + 1] = where
	_take(e)

func let_go() -> void:
	_claim()
	_take(["", Vector3.ZERO, "", Vector3.ZERO])

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for n: Node in [self, rope]:
		for c in n.get_children():
			if c.has_method("take_control"):
				c.call("take_control")

func get_net_state() -> Array:
	return ends

func apply_net_state(s: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() >= _until:
		_take(s)

func save_data() -> Dictionary:
	return { rope = ends } if ends[0] != "" and ends[2] != "" else {}

func load_data(d: Dictionary) -> void:
	if d.get("rope") is Array:
		_take(d.rope)

func _take(s: Array) -> void:
	if s.size() != 4 or not s[0] is String or not s[1] is Vector3 or not s[2] is String or not s[3] is Vector3 or not (s[1] as Vector3).is_finite() or not (s[3] as Vector3).is_finite():
		return
	if s == ends:
		return
	for i in 2:
		if s[i * 2] != ends[i * 2]:
			_free(i)
	ends = s.duplicate()
	_gone = 0.0
	_look = 0.0
	_find()

func _free(i: int) -> void:
	if held(i) and _was[i] != null:
		cars[i].set("brakes_when_empty", _was[i])
	cars[i] = null
	_was[i] = null
	_old[i] = Vector3.INF

func _find() -> void:
	for i in 2:
		if ends[i * 2] == "" or held(i):
			continue
		_free(i)
		var c := get_tree().current_scene.get_node_or_null(NodePath(ends[i * 2]))
		if c is RigidBody3D and c.is_in_group(&"vehicle") and not c.is_queued_for_deletion():
			cars[i] = c
			_was[i] = c.get("brakes_when_empty")
			(c as RigidBody3D).sleeping = false
	if both():
		for i in 2:
			# An empty car can't be pulled with its handbrake on.
			if _mine(i) and cars[i].call("driver") == null and cars[i].get("handbrake_on") == true:
				cars[i].set("handbrake_on", false)

func _exit_tree() -> void:
	for i in 2:
		_free(i)

# ---------- pulling ----------

func _mine(i: int) -> bool:
	return bool(cars[i].call("is_simulated_here"))

func _physics_process(dt: float) -> void:
	_look -= dt
	if _look <= 0.0:
		_look = 0.5
		_find()
		# The car is gone for good, or far away while the rope is here.
		if ends[0] != "" and ends[2] != "" and not both() and _keeper():
			_gone += 0.5
			if _gone > 60.0:
				let_go()
		else:
			_gone = 0.0
	for i in 2:
		if held(i):
			var p := at(i)
			var v: Vector3 = (p - _old[i]) / dt if (_old[i] as Vector3).is_finite() else Vector3.ZERO
			if v.length() < 90.0:
				_speed[i] = (_speed[i] as Vector3).lerp(v, 0.35)
			_old[i] = p
	if not both() or (cars[0] as RigidBody3D).freeze or (cars[1] as RigidBody3D).freeze:
		return
	var a := at(0)
	var b := at(1)
	var d := a.distance_to(b)
	if d < 0.05:
		return
	if d > LONG + LOST:
		if _keeper():
			let_go()
		return
	var dir := (b - a) / d
	var drives := [cars[0].call("driver"), cars[1].call("driver")]
	var mine := [_mine(0), _mine(1)]
	for i in 2:
		var o := 1 - i
		if drives[i] != null and mine[i] and drives[o] == null and not mine[o] and Time.get_ticks_msec() - _asked > 400:
			_asked = Time.get_ticks_msec()
			var net := get_node_or_null(^"/root/Net")
			var ent: Node = net.call("entity_of", cars[o]) if net else null
			if ent:
				ent.call("take_control")
		if mine[i] and drives[i] == null:
			cars[i].set("brakes_when_empty", false)
	var moves := maxf((_speed[0] as Vector3).length(), (_speed[1] as Vector3).length()) > 0.15
	for i in 2:
		if mine[i] and moves and (cars[i] as RigidBody3D).sleeping:
			(cars[i] as RigidBody3D).sleeping = false
	var va := _point_speed(0, a, mine[0])
	var vb := _point_speed(1, b, mine[1])
	var apart := (vb - va).dot(dir)
	var ma := (cars[0] as RigidBody3D).mass
	var mb := (cars[1] as RigidBody3D).mass
	if d > LONG:
		# Stiff when both cars are here. Softer when the other one is somebody else's: it's always a little late.
		var here: bool = mine[0] and mine[1]
		# Both sides pull equally hard, whoever works it out. Otherwise a helicopter feels a car with a driver as heavy as itself.
		var m := ma * mb / (ma + mb)
		var w := 13.0 if here else 5.5
		var f := clampf(m * w * w * (d - LONG) + m * w * (1.3 if here else 2.0) * apart, 0.0, m * 55.0)
		for i in 2:
			cars[i].set_meta(&"rope_pull", [Engine.get_physics_frames(), dir * f if i == 0 else -dir * f])      # the helicopter carries that
		if mine[0]:
			(cars[0] as RigidBody3D).apply_force(dir * f, a - (cars[0] as Node3D).global_position)
		if mine[1]:
			(cars[1] as RigidBody3D).apply_force(-dir * f, b - (cars[1] as Node3D).global_position)
	for i in 2:
		if mine[i] and drives[i] == null and drives[1 - i] != null:
			_follow(i, dir if i == 0 else -dir, d, -apart, dt)

# Nobody sits in it: it steers after the rope, and brakes before it runs into the car in front.
func _follow(i: int, to: Vector3, d: float, closing: float, dt: float) -> void:
	var c := cars[i] as RigidBody3D
	var front := (ends[i * 2 + 1] as Vector3).z < 0.0
	if front and "max_steer" in c:
		var l := c.global_basis.inverse() * to
		var want := clampf(atan2(-l.x, -l.z), -float(c.get("max_steer")), float(c.get("max_steer")))
		c.set("steer", move_toward(float(c.get("steer")), want, dt * 5.0))
	var ahead := c.linear_velocity.dot(to)
	if ahead <= 0.05 or c.global_basis.y.y < 0.5:
		return
	var near := clampf((LONG * 0.92 - d) / (LONG * 0.5), 0.0, 1.0)
	var brake := clampf(maxf(closing, 0.0) * 2.2 + near * near * ahead * 1.5, 0.0, 7.0) if d < LONG * 0.97 else 0.0
	c.apply_central_force(-to * c.mass * minf(brake, ahead / dt * 0.5))

func _point_speed(i: int, p: Vector3, real: bool) -> Vector3:
	var c := cars[i] as RigidBody3D
	if not real:
		return _speed[i]
	return c.linear_velocity + c.angular_velocity.cross(p - c.global_transform * c.center_of_mass)

# The one whose word counts when it comes to letting go.
func _keeper() -> bool:
	var net := get_node_or_null(^"/root/Net")
	return net == null or not bool(net.call("is_online")) or bool(net.call("is_server"))

# ---------- what you see ----------

func _process(dt: float) -> void:
	var show_it := held(0) or held(1)
	var cam := get_viewport().get_camera_3d()
	if show_it and cam:
		show_it = at(0 if held(0) else 1).distance_to(cam.global_position) < DRAW
	if not show_it:
		if _line:
			_line.visible = false
			for h: Node3D in _hooks:
				h.visible = false
		return
	if _line == null and not _build():
		return
	var p: Array[Vector3] = []
	for i in 2:
		p.append(at(i, true) if held(i) else rope.get_global_transform_interpolated().origin)
	var d := p[0].distance_to(p[1])
	if d < 0.4:
		return
	var way := (p[1] - p[0]) / d
	for i in 2:
		var h: Node3D = _hooks[i]
		h.visible = held(i)
		if held(i):
			var x := way if i == 0 else -way
			var z := x.cross(Vector3.UP).normalized() if absf(x.y) < 0.98 else Vector3.BACK
			h.global_transform = Transform3D(Basis(x, z.cross(x), z), p[i])
			p[i] += x * HOOK
	_line.visible = true
	_floor_look -= dt
	var mid := (p[0] + p[1]) * 0.5
	if _floor_look <= 0.0:
		_floor_look = 0.15
		var hit := rope.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(mid + Vector3.UP * 0.1, mid + Vector3.DOWN * 3.0, Layers.WORLD))
		_floor = (hit.position as Vector3).y - mid.y if not hit.is_empty() else -INF
	var span := p[0].distance_to(p[1])
	var free := maxf(LONG - HOOK * 2.0 - span, 0.0)
	_drop = lerpf(_drop, sqrt(0.375 * span * free), 1.0 - exp(-dt * 12.0))
	var n := _line.multimesh.instance_count
	var last: Vector3 = p[0]
	_line.global_transform = Transform3D(Basis(), mid)
	for k in n:
		var t := (k + 1.0) / n
		var q := p[0].lerp(p[1], t)
		var line_y := q.y
		q.y -= _drop * 4.0 * t * (1.0 - t)
		# What hangs lower than the ground lies on it.
		if _floor > -INF:
			q.y = maxf(q.y, minf(mid.y + _floor + 0.02, line_y))
		var x := q - last
		var l := maxf(x.length(), 0.001)
		var u := x / l
		var side := u.cross(Vector3.UP)
		side = side.normalized() if side.length() > 0.02 else Vector3.BACK
		_line.multimesh.set_instance_transform(k, Transform3D(Basis(u * (l / PIECE) * 1.02, side.cross(u), side), last - mid))
		last = q

var _floor_look := 0.0

# How far down the middle is, and it's never in the ground.
func sag() -> float:
	return minf(_drop, maxf(-_floor - 0.05, 0.0))

# The rope the way it hangs, from hook to hook.
func curve() -> PackedVector3Array:
	var out := PackedVector3Array()
	if not both():
		return out
	var a := at(0)
	var b := at(1)
	var mid := (a.y + b.y) * 0.5
	for k in 9:
		var t := k / 8.0
		var q := a.lerp(b, t)
		var straight := q.y
		q.y -= _drop * 4.0 * t * (1.0 - t)
		if _floor > -INF:
			q.y = maxf(q.y, minf(mid + _floor + 0.02, straight))
		out.append(q)
	return out

func _build() -> bool:
	var m: Node3D = rope.get_script().call("model")
	if m == null:
		return false
	var piece := m.find_child("Piece", true, false) as MeshInstance3D
	var hk := m.find_child("Hook", true, false) as MeshInstance3D
	if piece == null or hk == null:
		return false
	_line = MultiMeshInstance3D.new()
	_line.name = "Line"
	_line.top_level = true
	_line.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = piece.mesh
	mm.instance_count = ceili((LONG - HOOK * 2.0) / PIECE)
	_line.multimesh = mm
	_line.custom_aabb = AABB(Vector3.ONE * -LONG, Vector3.ONE * LONG * 2.0)
	_line.set_meta(&"tld_no_wear", true)
	rope.add_child(_line)
	for i in 2:
		var h := MeshInstance3D.new()
		h.mesh = hk.mesh
		h.name = "Hook%d" % i
		h.top_level = true
		h.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		h.set_meta(&"tld_no_wear", true)
		rope.add_child(h)
		_hooks[i] = h
	return true
