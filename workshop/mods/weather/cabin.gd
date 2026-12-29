extends RefCounted
# Finds the closed part of a car: the space under its roof around the seats. Open cars and bikes have none.

const KEY := &"glovebox_cabin"
const NONE := AABB()

static func of(car: Node3D, again := false) -> AABB:
	if car.has_meta(KEY) and not again:
		return car.get_meta(KEY)
	if not car.is_inside_tree() or not car.get("_body_box") is AABB or (car.get("_body_box") as AABB).size.length() < 0.5:
		return NONE
	var out := _measure(car)
	car.set_meta(KEY, out)
	return out

# The highest solid part of the car itself above a place, in the car's own coordinates.
static func _top(car: Node3D, x: float, z: float, from: float, to: float) -> float:
	var skip: Array[RID] = []
	var space := car.get_world_3d().direct_space_state
	for i in 6:
		var q := PhysicsRayQueryParameters3D.create(car.to_global(Vector3(x, from, z)), car.to_global(Vector3(x, to, z)), 0xffffffff, skip)
		q.hit_from_inside = false
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return -INF
		if hit.collider == car or car.is_ancestor_of(hit.collider as Node):
			return car.to_local(hit.position).y
		skip.append(hit.rid)
	return -INF

static func _measure(car: Node3D) -> AABB:
	if not car.get("seats") is Array:
		return NONE
	var box: AABB = car.get("_body_box")
	var high := box.end.y + 1.2
	var roof := INF     # the lowest one over a seat
	for s: Variant in car.get("seats"):
		if not is_instance_valid(s) or not s is Node3D:
			continue
		var p := car.to_local((s as Node3D).global_position)
		var y := _top(car, p.x, p.z, high, p.y + 0.05)     # a seat's place is where the head is
		if y > p.y + 0.08:
			roof = minf(roof, y)
	if roof == INF:
		return NONE
	var out := _under(car, box, high, roof, 0.28)
	# Reached the bumper: the hood is nearly as high as the roof. Vans and buses really do go that far.
	return out if out.position.z > box.position.z + 0.02 else _under(car, box, high, roof, 0.14)

static func _under(car: Node3D, box: AABB, high: float, roof: float, low: float) -> AABB:
	var got := NONE
	var first := true
	var top := roof
	var nx := 7
	var nz := maxi(8, ceili(box.size.z / 0.22))
	for ix in nx:
		for iz in nz:
			var x := box.position.x + box.size.x * (ix + 0.5) / nx
			var z := box.position.z + box.size.z * (iz + 0.5) / nz
			var y := _top(car, x, z, high, roof - low)
			if y > roof - low:
				top = maxf(top, y)
				var cell := AABB(Vector3(x - box.size.x / nx * 0.5, box.position.y, z - box.size.z / nz * 0.5), Vector3(box.size.x / nx, 0.1, box.size.z / nz))
				got = cell if first else got.merge(cell)
				first = false
	if first:
		return NONE
	# The glass slopes, so the inside goes on a little past the roof in front and behind.
	var a := got.position.z - 0.38
	var b := got.end.z + 0.25
	a = maxf(a, box.position.z)
	b = minf(b, box.end.z)
	return AABB(Vector3(got.position.x, box.position.y - 0.05, a), Vector3(got.size.x, minf(top, box.end.y) - box.position.y + 0.03, b - a))
