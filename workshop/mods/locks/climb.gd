extends Node3D
# The way into a locked car: through the hole where the windshield was, or a side window by the front seats that's broken out or
# wound all the way down. Look through it from close by and press the use key. The name makes the game show its seat icon.

const REACH := 2.7
const SMALL := 0.22          # a hole has to be bigger than this both ways, in metres

var car: Node3D
var vehicle: Node:
	get: return self
var _holes := []             # what the car has for glass: { mi, i, side }
var _for := []               # the glass it was worked out for
var _rest := {}              # pane: where it sits when it's wound up, in its holder
var _at := Vector3.ZERO
var _seat := -1

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")

func _glass() -> Node:
	var sc := get_tree().current_scene
	return sc.get_node_or_null(^"Glass") if sc else null

func _find_holes(glass: Node) -> void:
	var list: Array = glass.call("_glass_list", car)
	if list == _for:
		return
	_for = list.duplicate()
	_holes.clear()
	var inv := car.global_transform.affine_inverse()
	for mi: MeshInstance3D in list:
		var n: Node = mi
		while n and n != car and not n is CharacterController:
			n = n.get_parent()
		if n != car:
			continue
		var isl: Array = glass.call("_islands_of", mi)
		for i in isl.size():
			var b: AABB = inv * _up(mi) * (isl[i].aabb as AABB)
			var s := [b.size.x, b.size.y, b.size.z]
			s.sort()
			if s[1] > SMALL and s[2] > SMALL:
				_holes.append({ mi = mi, i = i })

# Where a pane is when it's shut. One that winds down or slides is somewhere else at the moment.
func _up(mi: MeshInstance3D) -> Transform3D:
	var door := mi.get_parent() as Node3D
	var reach := car.get_node_or_null(^"GloveboxReach")
	if reach and door is VehicleOpening:
		var slid := false
		var slides := false
		for p: Array in reach.get("panes"):
			var u: Variant = p[0]
			if not is_instance_valid(u) or p[1] != door:
				continue
			if u.slides:
				slides = true
				slid = slid or u.shown > 0.01
			elif not mi.visible and u.shown > 0.98:      # all the way down the handle's code stops drawing it
				return door.global_transform * Transform3D(mi.transform.basis, mi.transform.origin - (u.way as Vector3) * float(u.shown))
		if slides and not slid:
			_rest[mi] = mi.transform
		elif slid and _rest.has(mi):
			return door.global_transform * (_rest[mi] as Transform3D)
	var fit := car.get_node_or_null(^"Fit")
	if fit and fit.get("by_name") is Dictionary and (fit.get("by_name") as Dictionary).has(str(mi.name)):
		var e: Dictionary = (fit.get("list") as Array)[fit.get("by_name")[str(mi.name)]]
		if e.has("rest") and is_same(e.get("node"), mi):
			return door.global_transform * (e.rest as Transform3D)
	return mi.global_transform

# Is this one out of the way?
func _open(glass: Node, h: Dictionary) -> bool:
	var key := str(glass.call("_key_of", h.mi, h.i))
	if key != "" and int(((glass.get("_state") as Dictionary).get(key, [0]) as Array)[0]) >= 2:
		return true
	var up := _up(h.mi)
	var b: AABB = up * ((glass.call("_islands_of", h.mi) as Array)[h.i].aabb as AABB)
	var gone := up.origin.distance_to((h.mi as Node3D).global_position)
	return gone > 0.62 * minf(b.size.y, maxf(b.size.x, b.size.z)) and gone > SMALL

func aim_t(from: Vector3, dir: Vector3, _most: float) -> float:
	_seat = -1
	if not is_inside_tree() or not is_instance_valid(car):
		return INF
	var seats: Array = car.get("seats")
	if seats.is_empty() or car.global_position.distance_to(from) > 9.0 or absf(float(car.call("forward_speed"))) > 1.5 or car.global_basis.y.y < 0.4:
		return INF
	var glass := _glass()
	if glass == null or not glass.has_method("_seg_tris"):
		return INF
	var first := (seats[0] as Node3D).position
	var me := car.to_local(from)
	if me.distance_to(first) > 4.5:
		return INF
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true and int(car.call("seat_of", p)) >= 0:
			return INF
	_find_holes(glass)
	var to := from + dir * REACH
	var best := INF
	for h: Dictionary in _holes:
		if not is_instance_valid(h.mi):
			_for = []
			return INF
		var door := (h.mi as Node).get_parent()
		if door is VehicleOpening and (not door.mounted or door.amount > 0.3):
			continue
		var x := _up(h.mi)
		var inv := x.affine_inverse()
		var p: Dictionary = (glass.call("_islands_of", h.mi) as Array)[h.i]
		var lf := inv * from
		var lt := inv * to
		if not (p.aabb as AABB).grow(0.02).intersects_segment(lf, lt):
			continue
		var t := float(glass.call("_seg_tris", lf, lt, h.mi, p))
		if t > 1.0 or t * REACH >= best:
			continue
		var at := car.to_local(from.lerp(to, t))
		# By the front seats, and you're on the outside of it.
		var ahead := first.z - at.z
		if ahead < -0.5 or ahead > 2.2:
			continue
		var n := (car.global_basis.inverse() * (x.basis.inverse().transposed() * (p.n as Vector3))).normalized()
		var mid := car.to_local(x * (p.aabb as AABB).get_center())
		if n.dot(mid - Vector3(0.0, first.y - 0.2, first.z)) < 0.0:
			n = -n
		if n.dot(me - at) < 0.02 or not _open(glass, h):
			continue
		var s := _free_seat(at)
		if s < 0:
			continue
		best = t * REACH
		_seat = s
		_at = from.lerp(to, t)
	if _seat < 0:
		return INF
	# Nothing in between: another pane that's still whole, a wall, somebody else's car.
	var there := from + dir * (best + 0.12)
	if not (glass.call("_find", from, there) as Dictionary).is_empty():
		_seat = -1
		return INF
	var skip: Array[RID] = [(car as CollisionObject3D).get_rid()]
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is CollisionObject3D and p.get("remote") != true:
			skip.append((p as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * best, Layers.WORLD | Layers.PROPS | Layers.VEHICLES, skip)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and not car.is_ancestor_of(hit.collider as Node) and not is_same(hit.collider, car.get("ghost")):
		_seat = -1
		return INF
	global_position = _at
	return best

# The nearest free one in the front row.
func _free_seat(at: Vector3) -> int:
	var seats: Array = car.get("seats")
	var first := (seats[0] as Node3D).position
	var best := -1
	var bd := INF
	for i in seats.size():
		var p := (seats[i] as Node3D).position
		if absf(p.z - first.z) > 0.4 or not bool(car.call("is_free", i)):
			continue
		if p.distance_to(at) < bd:
			bd = p.distance_to(at)
			best = i
	return best

func can_interact(_by: Node) -> bool:
	return _seat >= 0

func get_interact_text() -> String:
	return "Climb in" if _seat >= 0 else ""

func use_press(by: Node) -> void:
	if _seat >= 0 and by is Node3D:
		car.call("request_seat", by, _seat)
		_seat = -1

func hand_target(_by: Node) -> Array:
	return [self, Vector3.ZERO]
