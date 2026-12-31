extends Node3D
# Laying a carpet: the first click sets one corner, then you see it on the floor, as big as it's going to be, and the second click sets
# the corner across. Scrolling turns it, the right button starts over. On a car's floor it lies square with the car, and next to a wall
# square with the wall.

const Look := preload("look.gd")
const Hand := preload("hand.gd")
const FAR := 5.0
const LEAST := 0.4           # metres, both ways
const LONGEST := 5.0
const WIDEST := 4.0
const FLOORS := Layers.WORLD | Layers.VEHICLE_CARGO
const N := 6                 # pieces of the preview, both ways
const TURN := 5.0            # degrees for a notch

var carpet: RigidBody3D
var going := false
var _host: Node3D            # the car whose floor it is, or null
var _in_car := false
var _a := Vector3.ZERO       # the first corner: in the car, or in the world and not where the game has moved the world to
var _yaw := 0.0              # in the car, or in the world
var _faces := false          # it turns with you, so it lies square in front of you
var _turned := 0.0           # and this far from that, by scrolling
var _ghost: MeshInstance3D
var _paint: ShaderMaterial
var _size: Label3D
var _small := false
var _now := []               # what it would be: [middle, which way, long, wide], or empty while it's too small

func _init() -> void:
	name = "Place"
	top_level = true

# ---------- where you point ----------

static func car_of(hit: Dictionary) -> Node3D:
	var c := hit.get("collider") as Node
	return c.get_meta(&"vehicle") as Node3D if c and c.has_meta(&"vehicle") else null

static func up_of(car: Node3D) -> Vector3:
	return car.global_basis.y.normalized() if car else Vector3.UP

# The floor you look at: { at, car }. Empty when it's a wall, the sky or too far away.
func _spot() -> Dictionary:
	var p := Hand.me(carpet)
	if p == null or not p.has_method("aim_ray"):
		return {}
	var r: Array = p.call("aim_ray")
	var skip: Array[RID] = [carpet.get_rid(), (p as CollisionObject3D).get_rid()]
	var from: Vector3 = r[0]
	var hit := Hand.ray(carpet, from, from + (r[1] as Vector3).normalized() * FAR, FLOORS, skip)
	if hit.is_empty():
		return {}
	var car := car_of(hit)
	# The inside of a car has its floor either way round, so it's only a floor when you look down at it.
	if absf((hit.normal as Vector3).dot(up_of(car))) < 0.7 or (r[1] as Vector3).dot(up_of(car)) > -0.02:
		return {}
	return { at = Hand.moved(car).affine_inverse() * (hit.position as Vector3), car = car }

func _corner() -> Vector3:
	return _host.global_transform * _a if _host else FloatingOrigin.to_local_of(carpet, _a)

func _frame() -> Basis:
	return (_host.global_basis.orthonormalized() if _host else Basis()) * Basis(Vector3.UP, _yaw)

func press() -> void:
	if going:
		_finish()
		return
	var s := _spot()
	if s.is_empty():
		Hand.toast("Look at the ground or a floor to set the first corner.")
		return
	_host = s.car
	_in_car = _host != null
	_a = _host.global_transform.affine_inverse() * (s.at as Vector3) if _host else FloatingOrigin.to_world_of(carpet, s.at)
	_turned = 0.0
	_faces = false
	_yaw = _start_yaw(s.at)
	going = true
	_make()
	_follow()
	Hand.hint("carpet corner", "Look where the other corner goes and click again. Scroll to turn it, right mouse button to start over.")

func cancel() -> void:
	going = false
	_now = []
	visible = false

func turn(notches: int) -> void:
	_turned += deg_to_rad(TURN) * notches
	_yaw = wrapf(_yaw + deg_to_rad(TURN) * notches, -PI, PI)
	_follow()

# From you to this spot.
func _away(at: Vector3) -> float:
	var way := (at - Hand.me(carpet).global_position) * Vector3(1, 0, 1)
	return atan2(-way.x, -way.z) if way.length() > 0.02 else 0.0

# The way you look. A car's floor or a wall close by makes it straight.
func _start_yaw(at: Vector3) -> float:
	if _host:
		return 0.0
	var yaw := _away(at)
	var near := 1.6
	var wall := NAN
	for i in 16:
		var d := Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 16.0)
		var hit := Hand.ray(carpet, at + Vector3.UP * 0.25, at + Vector3.UP * 0.25 + d * near, Layers.WORLD)
		if not hit.is_empty() and absf((hit.normal as Vector3).y) < 0.2:
			near = (hit.position as Vector3).distance_to(at + Vector3.UP * 0.25)
			wall = atan2((hit.normal as Vector3).x, (hit.normal as Vector3).z)
	_faces = is_nan(wall)
	if not _faces:
		yaw = wall + roundf(angle_difference(wall, yaw) / (PI * 0.5)) * PI * 0.5
	return yaw

# ---------- while you drag ----------

# Where the other corner is: on the same floor, or where you'd look through at its height.
func _other(a: Vector3) -> Vector3:
	var s := _spot()
	if not s.is_empty() and is_same(s.car, _host):
		return s.at
	var r: Array = Hand.me(carpet).call("aim_ray")
	var up := up_of(_host)
	var dir := (r[1] as Vector3).normalized()
	var down := dir.dot(up)
	var from: Vector3 = r[0]
	if down < -0.02:
		var t := (a - from).dot(up) / down
		if t > 0.0:
			return from + dir * minf(t, 9.0) if t < 9.0 else _flat(from + dir * 9.0, a, up)
	return _flat(from + dir * 7.0, a, up)

static func _flat(p: Vector3, a: Vector3, up: Vector3) -> Vector3:
	return p - up * (p - a).dot(up)

func _physics_process(_dt: float) -> void:
	if not going:
		return
	if not Hand.holds(carpet) or _in_car and (not is_instance_valid(_host) or not _host.is_inside_tree()):
		cancel()
		return
	_follow()

func _follow() -> void:
	var a := _corner()
	var d := _other(a) - a
	if _faces and (d * Vector3(1, 0, 1)).length() > 0.1:
		_yaw = wrapf(_away(a + d * 0.5) + _turned, -PI, PI)
	var b := _frame()
	var up := b.y
	var f := d.dot(-b.z)
	var r := d.dot(b.x)
	# Longer than it's wide, whichever way that is.
	if absf(f) >= absf(r):
		f = clampf(f, -LONGEST, LONGEST)
		r = clampf(r, -WIDEST, WIDEST)
	else:
		f = clampf(f, -WIDEST, WIDEST)
		r = clampf(r, -LONGEST, LONGEST)
	var rise := d.dot(up) if absf(d.dot(up)) < 1.6 else 0.0
	var mid := a - b.z * f * 0.5 + b.x * r * 0.5 + up * rise * 0.5
	var way := -b.z * (1.0 if f >= 0.0 else -1.0)
	var long := absf(f)
	var wide := absf(r)
	if wide > long:
		way = b.x * (1.0 if r >= 0.0 else -1.0)
		long = absf(r)
		wide = absf(f)
	var fine: bool = wide >= LEAST and bool(carpet.call("free_at", mid, way, long, wide, _host))
	_now = [mid, way, long, wide] if fine else []
	_small = wide < LEAST
	_draw(mid, way, up, maxf(long, 0.03), maxf(wide, 0.03), fine)

func _finish() -> void:
	_follow()
	if _now.is_empty():
		Hand.toast("Drag it bigger." if _small else "There's no room to roll it out here.")
		return
	var n := _now
	var car := _host
	cancel()
	carpet.call("lay_on", n[0], n[1], n[2], n[3], car)

# ---------- what you see ----------

func _make() -> void:
	visible = true
	if _ghost:
		return
	_paint = Look.ghost(str(carpet.get("style")))
	_ghost = MeshInstance3D.new()
	_ghost.material_override = _paint
	_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_ghost)
	_size = Label3D.new()
	_size.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_size.no_depth_test = true
	_size.fixed_size = true
	_size.pixel_size = 0.0011
	_size.font_size = 44
	_size.outline_size = 14
	_size.render_priority = 30
	_size.outline_render_priority = 29
	_size.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_size)

func _draw(mid: Vector3, way: Vector3, up: Vector3, long: float, wide: float, fine: bool) -> void:
	global_transform = Transform3D(Basis(way.cross(up).normalized(), up, -way), mid)
	reset_physics_interpolation()
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var ix := PackedInt32Array()
	var step := 0.14 if _host else 0.8
	var fr := Hand.moved(_host)
	var back := fr.affine_inverse()
	for k in N + 1:
		for i in N + 1:
			var p := Vector3((float(i) / N - 0.5) * wide, 0.0, (0.5 - float(k) / N) * long)
			var g := to_global(p)
			var hit := Hand.ray(carpet, fr * (g + up * step), fr * (g - up * step), Hand.floors(_host))
			if not hit.is_empty():
				p.y = to_local(back * (hit.position as Vector3)).y
			v.append(p + Vector3.UP * 0.012)
			uv.append(Vector2(float(k) / N, float(i) / N))
	for k in N:
		for i in N:
			var c := k * (N + 1) + i
			ix.append_array([c, c + N + 2, c + 1, c, c + N + 1, c + N + 2])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	_ghost.mesh = m
	_paint.set_shader_parameter("size", Vector2(long, wide))
	_paint.set_shader_parameter("fine", fine)
	_size.text = "%.1f x %.1f m" % [long, wide]
	_size.modulate = Color.WHITE if fine else Color(1.0, 0.45, 0.35)
	_size.position = Vector3(0, 0.22, 0)
