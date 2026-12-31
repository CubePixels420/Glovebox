extends RefCounted
# Finds a car's floor and cuts a carpet to its shape: the floor's own triangles, a few millimetres higher. So it goes from wall to wall,
# over the tunnel and every step, and nothing that stands on the floor is any deeper in it than before.

const Hand := preload("hand.gd")
const OVER := 0.005          # above the floor
const FLAT := 0.6            # how level it has to be to be a floor
const STEP := 0.26           # the highest step it goes over
const GAP := 0.30            # and the widest gap between two bits of the same floor
const LEAST := 0.15          # square metres
const WELD := 400.0          # corners closer than 2.5 mm are the same one

# Everything in the car that could be floor: [corners of the level triangles, corners of the steep ones], in the car, near this height.
static func _faces(car: Node3D, lo: float, hi: float) -> Array:
	var flat := PackedVector3Array()
	var steep := PackedVector3Array()
	var inv := car.global_transform.affine_inverse()
	var list: Array = car.call("_cargo_meshes") if car.has_method("_cargo_meshes") else []
	for m: MeshInstance3D in list:
		if m.skin != null or m.has_meta(&"glovebox_floor"):
			continue
		var to := inv * m.global_transform
		var box := to * m.get_aabb()
		if box.position.y > hi or box.end.y < lo or absf(to.basis.determinant()) < 1e-9:
			continue
		var v := to * m.mesh.get_faces()
		var turned := to.basis.determinant() < 0.0
		for i in range(0, v.size() - 2, 3):
			var a := v[i]
			if a.y < lo or a.y > hi:
				continue
			var b := v[i + 1]
			var c := v[i + 2]
			if b.y < lo or b.y > hi or c.y < lo or c.y > hi:
				continue
			var n := (c - a).cross(b - a)
			if turned:
				n = -n
			var l := n.length()
			if l < 1e-7:
				continue
			var level := n.y / l
			if level > FLAT:
				flat.append(a)
				flat.append(c if turned else b)
				flat.append(b if turned else c)
			elif level > -0.1 and maxf(a.y, maxf(b.y, c.y)) - minf(a.y, minf(b.y, c.y)) <= STEP:
				steep.append(a)
				steep.append(c if turned else b)
				steep.append(b if turned else c)
	return [flat, steep]

# Where this carpet is, for the next one.
static func places(g: Dictionary, into: Dictionary) -> void:
	var f: PackedVector3Array = g.get("faces", PackedVector3Array())
	for i in range(0, f.size() - 2, 3):
		into[_key((f[i] + f[i + 1] + f[i + 2]) / 3.0)] = true

static func _key(p: Vector3) -> Vector3i:
	return Vector3i(roundi(p.x * WELD), roundi(p.y * WELD), roundi(p.z * WELD))

# Which of them hang together: a number for every triangle.
static func _patches(v: PackedVector3Array) -> PackedInt32Array:
	var up := PackedInt32Array()
	up.resize(v.size() / 3)
	for t in up.size():
		up[t] = t
	var root := func(t: int) -> int:
		while up[t] != t:
			up[t] = up[up[t]]
			t = up[t]
		return t
	var at := {}
	for i in v.size():
		var k := _key(v[i])
		if at.has(k):
			var a: int = root.call(at[k])
			var b: int = root.call(i / 3)
			if a != b:
				up[b] = a
		else:
			at[k] = i / 3
	for t in up.size():
		up[t] = root.call(t)
	return up

# The carpet for the floor around this spot of the car: { mesh, faces, area, box }, or empty when there's none.
# `taken` is where other carpets of this car already are.
static func cut(car: Node3D, spot: Vector3, taken := {}) -> Dictionary:
	# You may be looking at the tunnel or at a step. How high the floor really is, the biggest level bit around there says.
	var some := _around(car, spot, spot.y - STEP, spot.y + STEP)
	if some.is_empty() or not _is_floor(car, spot, some):
		return {}
	var most: float = some.bits[some.first].area * 2.5
	var y: float = some.bits[some.first].high if most > 0.4 else spot.y
	if most <= 0.4:
		most = 0.0
	for k: int in some.use:
		var b: Dictionary = some.bits[k]
		if b.area > most:
			most = b.area
			y = b.high
	return _trim(car, y, taken, _around(car, spot, minf(y - 0.36, spot.y - 0.03), maxf(y + 0.245, spot.y + 0.03), false, y))

# In front of the pedals there's the engine, and behind the last seat the trunk or the bed: 0 the engine, 1 the cabin, 2 the back.
static func _zone(car: Node3D, b: AABB) -> int:
	var seats: Variant = car.get("seats")
	if not seats is Array or (seats as Array).is_empty() or not is_instance_valid(seats[0]):
		return 1
	var last := -INF
	for s: Variant in seats:
		if is_instance_valid(s):
			last = maxf(last, (s as Node3D).position.z)
	return 0 if b.end.z < _front(car) else 2 if b.position.z > last - 0.15 and b.get_center().z > last + 0.35 else 1

static func _front(car: Node3D) -> float:
	var seats: Variant = car.get("seats")
	if not seats is Array or (seats as Array).is_empty() or not is_instance_valid(seats[0]):
		return -INF
	var long: float = (car.get("_body_box") as AABB).size.z if car.get("_body_box") is AABB else 4.0
	return (seats[0] as Node3D).position.z - (1.0 if long < 5.6 else 1.7)

# Not a seat, a shelf or the lid of the trunk.
static func _is_floor(car: Node3D, spot: Vector3, got: Dictionary) -> bool:
	var fr := Hand.moved(car) * car.global_transform
	var b: Dictionary = got.bits[got.first]
	if _zone(car, b.box) == 0:
		return false
	# A flat bed without walls is one too.
	if not _inside(car, fr, got.flat, b, true) and not (b.area > 1.0 and (b.box as AABB).size.y < 0.03):
		return false
	var low := _around(car, spot, spot.y - 1.9, spot.y - 0.15, true)
	return low.is_empty() or not _inside(car, fr, low.flat, low.bits[low.first])

# { flat, steep, bits, use, first }: the level bits that belong to the same floor as this spot.
static func _around(car: Node3D, spot: Vector3, lo: float, hi: float, any := false, main := -INF) -> Dictionary:
	var got := _faces(car, lo, hi)
	var flat: PackedVector3Array = got[0]
	var steep: PackedVector3Array = got[1]
	var of := _patches(flat)
	var fr := Hand.moved(car) * car.global_transform
	var bits := {}               # number: { tris, area, low, high, box, in, edge }
	for t in of.size():
		var a := flat[t * 3]
		var b := flat[t * 3 + 1]
		var c := flat[t * 3 + 2]
		var q: Dictionary
		if bits.has(of[t]):
			q = bits[of[t]]
		else:
			q = { tris = PackedInt32Array(), area = 0.0, high = 0.0, box = AABB(a, Vector3.ZERO), ok = false, seen = false }
			bits[of[t]] = q
		q.tris.append(t)
		var big := (b - a).cross(c - a).length() * 0.5
		q.high = (q.high * q.area + (a.y + b.y + c.y) / 3.0 * big) / maxf(q.area + big, 1e-9)
		q.area += big
		q.box = (q.box as AABB).expand(a).expand(b).expand(c)
	# The one you look at.
	var first := -1
	var near := 1.0 if any else 0.06
	for t in of.size():
		var a := flat[t * 3]
		var b := flat[t * 3 + 1]
		var c := flat[t * 3 + 2]
		if minf(a.x, minf(b.x, c.x)) > spot.x or maxf(a.x, maxf(b.x, c.x)) < spot.x or minf(a.z, minf(b.z, c.z)) > spot.z or maxf(a.z, maxf(b.z, c.z)) < spot.z:
			continue
		var hit: Variant = Geometry3D.ray_intersects_triangle(spot + Vector3.UP, Vector3.DOWN, a, b, c)
		if hit is Vector3 and absf((hit as Vector3).y - spot.y) < near:
			near = absf((hit as Vector3).y - spot.y)
			first = of[t]
	if first < 0:
		return {}
	if any:
		return { flat = flat, bits = bits, first = first }
	var zone := _zone(car, bits[first].box)
	bits[first].ok = true
	bits[first].seen = true
	_corners(flat, bits[first])
	var use := [first]
	var todo := [first]
	while not todo.is_empty():
		var a: Dictionary = bits[todo.pop_back()]
		for k: int in bits:
			var b: Dictionary = bits[k]
			if b.ok or b.area < 0.006 or _zone(car, b.box) != zone or not (a.box as AABB).grow(GAP).intersects(b.box):
				continue
			if not b.seen:
				b.seen = true
				b.bad = not _inside(car, fr, flat, b, false, main)
				_corners(flat, b)
			if b.bad or not _joined(car, fr, a, b):
				continue
			b.ok = true
			use.append(k)
			todo.append(k)
	return { flat = flat, steep = steep, bits = bits, use = use, first = first }

static func _trim(car: Node3D, y: float, taken: Dictionary, got: Dictionary) -> Dictionary:
	if got.is_empty():
		return {}
	var flat: PackedVector3Array = got.flat
	var steep: PackedVector3Array = got.steep
	var bits: Dictionary = got.bits
	var use: Array = got.use
	var first: int = got.first
	# Not the door sills: narrow, higher than the floor and at the very side.
	var wide := 0.0
	for k: int in use:
		wide = maxf(wide, maxf(absf(bits[k].box.position.x), absf(bits[k].box.end.x)))
	var all := PackedVector3Array()
	var area := 0.0
	var mine := {}
	var low: float = bits[first].box.position.y
	var end := _front(car)
	var fr := Hand.moved(car) * car.global_transform
	# With walls all around, what's outside of them doesn't belong to it: running boards for example.
	var walled := _zone(car, bits[first].box) == 1 and _inside(car, fr, flat, bits[first], true)
	for k: int in use:
		var b: Dictionary = bits[k]
		var box: AABB = b.box
		var thin: float = b.area / maxf(maxf(box.size.x, box.size.z), 0.01)
		var side := absf(box.get_center().x) > wide * 0.72
		if k != first and side and (thin < 0.13 and box.end.y > low + 0.03 or thin < 0.27 and b.high > y + 0.07):
			continue
		if k != first and (b.area < 0.03 and b.high > y + 0.06 or b.area < 0.5 and b.high > y + 0.17):
			continue                 # a lid or a switch panel on the tunnel
		area += b.area
		for t: int in b.tris:
			if (flat[t * 3].z + flat[t * 3 + 1].z + flat[t * 3 + 2].z) / 3.0 < end:
				continue
			if not taken.is_empty() and taken.has(_key((flat[t * 3] + flat[t * 3 + 1] + flat[t * 3 + 2]) / 3.0)) or walled and _open(car, fr, flat, t):
				continue
			for j in 3:
				all.append(flat[t * 3 + j])
				mine[_key(flat[t * 3 + j])] = true
	if area < LEAST:
		return {}
	# The upright bits between them, but no walls: only what has floor at its top too.
	var walls := _patches(steep)
	var tops := {}
	for t in walls.size():
		var w: int = walls[t]
		if not tops.has(w):
			tops[w] = [-INF, INF, 0, 0]
		for j in 3:
			tops[w][0] = maxf(tops[w][0], steep[t * 3 + j].y)
			tops[w][1] = minf(tops[w][1], steep[t * 3 + j].y)
	for t in walls.size():
		var w: Array = tops[walls[t]]
		for j in 3:
			var p := steep[t * 3 + j]
			if p.y > lerpf(w[1], w[0], 0.6):
				w[2] += 1
				w[3] += int(mine.has(_key(p)))
	for t in walls.size():
		var w: Array = tops[walls[t]]
		if minf(steep[t * 3].z, minf(steep[t * 3 + 1].z, steep[t * 3 + 2].z)) > end and w[0] - w[1] <= STEP and w[2] > 0 and float(w[3]) / float(w[2]) > 0.75:
			for j in 3:
				all.append(steep[t * 3 + j])
	return _sew(all, area)

# The corners of a bit, a few of them are enough to tell how far it is from another.
static func _corners(v: PackedVector3Array, b: Dictionary) -> void:
	var out := PackedVector3Array()
	var had := {}
	for t: int in b.tris:
		for j in 3:
			var p := v[t * 3 + j]
			var q := v[t * 3 + (j + 1) % 3]
			for s in maxi(1, ceili(p.distance_to(q) / 0.25)):
				var r := p.lerp(q, s * 0.25 / maxf(p.distance_to(q), 0.25))
				var k := Vector3i(roundi(r.x * 20.0), roundi(r.y * 50.0), roundi(r.z * 20.0))
				if not had.has(k):
					had[k] = true
					out.append(r)
	b.corners = out

# Is it in the car, and not under something it lies right below, like the steel under the floor?
static func _inside(car: Node3D, fr: Transform3D, v: PackedVector3Array, b: Dictionary, aimed := false, main := -INF) -> bool:
	var cover := maxf(0.1, main + 0.03 - float(b.high))
	var sum := 0.0               # all of it, what of that you could see, and what of that has walls around it
	var free := 0.0
	var good := 0.0
	var step := maxi(1, b.tris.size() / 40)
	for i in range(0, b.tris.size(), step):
		var t: int = b.tris[i]
		var p := v[t * 3]
		var q := v[t * 3 + 1]
		var r := v[t * 3 + 2]
		var big := (q - p).cross(r - p).length() * 0.5
		var n := clampi(ceili(sqrt(big * 2.0) / 0.28), 1, 12)
		var part := big / (n * (n + 1) / 2)
		for j in n:
			for k in n - j:
				var at := p + (q - p) * ((j + 0.33) / n) + (r - p) * ((k + 0.33) / n)
				sum += part
				if not aimed and not Hand.ray(car, fr * (at + Vector3.UP * 0.006), fr * (at + Vector3.UP * cover), Layers.VEHICLE_CARGO).is_empty():
					continue
				free += part
				var from := at + Vector3.UP * 0.11
				var shut := 0
				for d: Vector3 in [Vector3(1.9, 0, 0), Vector3(-1.9, 0, 0), Vector3(0, 0, 4.5), Vector3(0, 0, -4.5)]:
					shut += int(not Hand.ray(car, fr * from, fr * (from + d), Layers.VEHICLE_CARGO).is_empty())
				if shut >= 3:
					good += part
	return good > free * 0.5 and free > minf(sum * 0.12, 0.3)

static func _open(car: Node3D, fr: Transform3D, v: PackedVector3Array, t: int) -> bool:
	var a := v[t * 3]
	var b := v[t * 3 + 1]
	var c := v[t * 3 + 2]
	for w: Vector3 in [Vector3(1, 1, 1) / 3.0, Vector3(0.8, 0.1, 0.1), Vector3(0.1, 0.8, 0.1), Vector3(0.1, 0.1, 0.8)]:
		for up: float in [0.09, 0.2]:
			var at := a * w.x + b * w.y + c * w.z + Vector3.UP * up
			if not Hand.ray(car, fr * at, fr * (at + Vector3(2.6, 0, 0)), Layers.VEHICLE_CARGO).is_empty() and not Hand.ray(car, fr * at, fr * (at - Vector3(2.6, 0, 0)), Layers.VEHICLE_CARGO).is_empty():
				return false
	return true

# Close enough to be the same floor, and nothing between them.
static func _joined(car: Node3D, fr: Transform3D, a: Dictionary, b: Dictionary) -> bool:
	var tries := []
	for p: Vector3 in a.corners:
		if not (b.box as AABB).grow(GAP).has_point(p):
			continue
		for q: Vector3 in b.corners:
			var d := Vector2(p.x - q.x, p.z - q.z).length()
			if d < GAP and absf(p.y - q.y) <= STEP:
				tries.append([d + absf(p.y - q.y) * 0.3, p, q])
	if tries.is_empty():
		return false
	tries.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var n := mini(tries.size(), 24)
	var free := 0
	for i in n:
		var e: Array = tries[i]
		var p: Vector3 = e[1]
		var q: Vector3 = e[2]
		var ok := true
		for up: float in [0.07, 0.22]:
			var y := maxf(p.y, q.y) + up
			var on := (Vector3(q.x - p.x, 0, q.z - p.z)).normalized() * 0.03
			var f := Vector3(p.x, y, p.z) - on
			var g := Vector3(q.x, y, q.z) + on
			ok = ok and Hand.ray(car, fr * f, fr * g, Layers.VEHICLE_CARGO).is_empty()
		free += int(ok)
	return free * 6 >= n

static func _sew(all: PackedVector3Array, area: float) -> Dictionary:
	var box := AABB(all[0], Vector3.ZERO)
	for p in all:
		box = box.expand(p)
	# The whole thing is lifted along how the floor leans there, so its pieces stay together.
	var lean := {}
	var edges := {}
	for i in range(0, all.size(), 3):
		var n := (all[i + 2] - all[i]).cross(all[i + 1] - all[i])
		for j in 3:
			var k := _key(all[i + j])
			lean[k] = (lean.get(k, Vector3.ZERO) as Vector3) + n
			var e := [k, _key(all[i + (j + 1) % 3])]
			var back := [e[1], e[0]]
			if edges.has(back):
				edges.erase(back)
			else:
				edges[e] = [i + j, i + (j + 1) % 3, n]
	var v := PackedVector3Array()
	var ns := PackedVector3Array()
	var uv := PackedVector2Array()
	var u2 := PackedVector2Array()
	var add := func(p: Vector3, n: Vector3, side: Vector3, down: float, kind: float) -> void:
		var l := (lean[_key(p)] as Vector3).normalized()
		v.append(p + l * (OVER - down))
		ns.append(n)
		var a := Vector2(box.end.z - p.z, p.x - box.position.x)
		# up a step the pattern goes on
		if side.y < 0.6:
			if absf(side.x) > absf(side.z):
				a.y -= signf(side.x) * (p.y - box.position.y)
			else:
				a.x += signf(side.z) * (p.y - box.position.y)
		uv.append(a)
		u2.append(Vector2(kind, 0))
	for i in range(0, all.size(), 3):
		var n := (all[i + 2] - all[i]).cross(all[i + 1] - all[i]).normalized()
		for j in 3:
			var soft := (lean[_key(all[i + j])] as Vector3).normalized()
			add.call(all[i + j], soft if soft.dot(n) > 0.8 else n, n, 0.0, 0.0)
	for e: Array in edges.values():
		var n := (e[2] as Vector3).normalized()
		for q: Array in [[e[0], 0.0], [e[0], 0.009], [e[1], 0.0], [e[1], 0.0], [e[0], 0.009], [e[1], 0.009]]:
			add.call(all[q[0]], n, n, q[1], 2.0)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = ns
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_TEX_UV2] = u2
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return { mesh = m, faces = all, area = area, box = box }
