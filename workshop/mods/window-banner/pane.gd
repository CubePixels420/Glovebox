extends RefCounted
# Finds a car's windshield and cuts the banner out of its shape, so it lies on the glass of any car.

const OUT := 0.004           # in front of the glass
const COLS := 40
static var _rims := {}       # per kind of car, it takes a moment to measure
const ROWS := 4
const WIDE := 1024.0 / 176.0 # of the picture

# The windshield: every pane of it, [mesh, number], best one first. Buses and old vans have two halves.
static func find(car: Node3D, glass: Node) -> Array:
	var seats: Variant = car.get("seats")
	if not seats is Array or (seats as Array).is_empty() or not is_instance_valid(seats[0]):
		return []
	var seat: Vector3 = (seats[0] as Node3D).position
	var inv := car.global_transform.affine_inverse()
	var all := []
	for mi: MeshInstance3D in glass.call("_glass_list", car):
		if not mi.visible or str(mi.name).to_lower().contains("mirror") or not _of(mi, car):
			continue
		var isl: Array = glass.call("_islands_of", mi)
		var to := inv * mi.global_transform
		for i in isl.size():
			var b: AABB = to * (isl[i].aabb as AABB)
			var n := (to.basis.inverse().transposed() * (isl[i].n as Vector3)).normalized()
			var c := b.get_center()
			if absf(n.x) > 0.5 or absf(n.z) < 0.3 or c.z > seat.z - 0.1 or absf(c.y - seat.y) > 0.5 or b.size.x < 0.3 or Vector2(b.size.y, b.size.z).length() < 0.18:
				continue
			all.append({ mi = mi, i = i, b = b, big = b.size.x * Vector2(b.size.y, b.size.z).length() })
	all.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return p.big > q.big)
	var out := []
	for e: Dictionary in all:
		var ok := true
		for o: Dictionary in out:
			var over := minf(e.b.end.x, o.b.end.x) - maxf(e.b.position.x, o.b.position.x)
			if over > 0.3 * e.b.size.x:
				# The same pane twice, its inside and its outside: the one further out counts.
				if absf(e.b.size.x - o.b.size.x) < 0.1 and e.b.position.z < o.b.position.z - 0.001 and absf(e.b.position.z - o.b.position.z) < 0.05:
					o.merge(e, true)
				ok = false
				break
		if ok and not out.is_empty():
			var f: AABB = out[0].b
			ok = absf(e.b.end.y - f.end.y) < 0.15 and absf(e.b.size.y - f.size.y) < 0.3 * f.size.y and absf(e.b.get_center().z - f.get_center().z) < 0.4
		if ok:
			out.append(e)
	return out

static func _of(mi: Node, car: Node) -> bool:
	var n := mi.get_parent()
	while n and n != car:
		if n is CharacterController or n is VehicleOpening:
			return false
		n = n.get_parent()
	return n == car

# One pane's corners in the car's space.
static func _tris(car: Node3D, glass: Node, e: Dictionary) -> PackedVector3Array:
	var p: Dictionary = (glass.call("_islands_of", e.mi) as Array)[e.i]
	var a: Array = glass.call("_arrays", e.mi, int(p.s))
	var v: PackedVector3Array = a[0]
	var ix: PackedInt32Array = a[1]
	var to := car.global_transform.affine_inverse() * (e.mi as Node3D).global_transform
	var out := PackedVector3Array()
	for t: int in (p.tris as PackedInt32Array):
		for k in 3:
			out.append(to * v[ix[t * 3 + k]])
	return out

# Makes one mesh per pane: [[pane's mesh instance, number, ArrayMesh in that one's own space, corners in the car's space], ...]
static func cut(car: Node3D, glass: Node, panes: Array, front: Material, back: Material) -> Array:
	# Sideways, up along the glass, and out of it.
	var n := Vector3.ZERO
	var sets := []
	for e: Dictionary in panes:
		var t := _tris(car, glass, e)
		sets.append(t)
		for i in range(0, t.size(), 3):
			var c := (t[i + 1] - t[i]).cross(t[i + 2] - t[i])
			n += c if c.z < 0.0 else -c
	n.x = 0.0
	n = n.normalized()
	if n == Vector3.ZERO:
		return []
	var up := (Vector3.UP - n * n.y).normalized()
	var mid := 0.0
	var lo := INF
	var hi := -INF
	for e: Dictionary in panes:
		lo = minf(lo, e.b.position.x)
		hi = maxf(hi, e.b.end.x)
	mid = (lo + hi) * 0.5
	# Every pane as columns: where it is, how high the glass goes there, how far down.
	var cols := []
	var tall := 0.0
	for t: PackedVector3Array in sets:
		var a := INF
		var b := -INF
		for p in t:
			a = minf(a, p.x)
			b = maxf(b, p.x)
		var list := []
		for k in COLS + 1:
			var x := lerpf(a + 0.008, b - 0.008, float(k) / COLS)
			var near := PackedVector3Array()
			var top := -INF
			var low := INF
			for i in range(0, t.size(), 3):
				var p := [Vector3(t[i].x, t[i].dot(up), t[i].dot(n)), Vector3(t[i + 1].x, t[i + 1].dot(up), t[i + 1].dot(n)), Vector3(t[i + 2].x, t[i + 2].dot(up), t[i + 2].dot(n))]
				if minf(p[0].x, minf(p[1].x, p[2].x)) > x or maxf(p[0].x, maxf(p[1].x, p[2].x)) < x:
					continue
				for q: Vector3 in p:
					near.append(q)
				for j in 3:
					var q0: Vector3 = p[j]
					var q1: Vector3 = p[(j + 1) % 3]
					if (q0.x - x) * (q1.x - x) <= 0.0 and absf(q0.x - q1.x) > 1e-6:
						var s := lerpf(q0.y, q1.y, (x - q0.x) / (q1.x - q0.x))
						top = maxf(top, s)
						low = minf(low, s)
			if top > low:
				list.append([x, top - 0.006, low + 0.006, near])
				tall = maxf(tall, top - low)
		cols.append(list)
	# The rubber round the glass lies over its edge. The strip starts below it.
	var kind := car.scene_file_path + str(car.get("kind"))
	if not _rims.has(kind):
		_rims[kind] = _rim(car, glass, cols, mid, up, n)
	var rim: float = _rims[kind]
	for list: Array in cols:
		for c: Array in list:
			c[1] -= rim
	tall -= rim
	# The Peel's little window gets a small one, the others a proper thick one.
	var small := kind.contains("peel")
	var h := clampf(tall * 0.235, 0.075, 0.17) if small else clampf(tall * 0.37, 0.12, 0.26)
	h = minf(h, (hi - lo) * (0.84 if small else 0.96) / WIDE)
	# The word sits level, below the lowest bit of the edge above it.
	var head := INF
	for list: Array in cols:
		for c: Array in list:
			if absf(c[0] - mid) < h * WIDE * 0.42:
				head = minf(head, c[1])
	if head == INF:
		return []
	# It stays above where the driver looks, but never gets too thin to read.
	var eye: Vector3 = (car.get("seats")[0] as Node3D).position
	var by := []
	for list: Array in cols:
		for c: Array in list:
			if by.is_empty() or absf(c[0] - eye.x) < absf(by[0] - eye.x):
				by = c
	for k in 12:
		var d := _deep(by[3], by[0], head - h)
		if h < 0.07 or d == -INF or (up * (head - h) + n * d).y > eye.y + (0.025 if small else 0.008):
			break
		h *= 0.93
	var out := []
	for w in panes.size():
		var list: Array = cols[w]
		var pts := []           # per column: a row of points from top to bottom
		var uvs := []
		var run := []           # how far along the glass
		var xs := []
		var was := Vector3.INF
		var far := 0.0
		for c: Array in list:
			var from: float = c[1]
			# Where the glass bends down at its ends the strip ends too.
			if from < head - h * 0.8:
				continue
			var to: float = maxf(minf(head - h, from - h * 0.6), c[2])
			var row := PackedVector3Array()
			for r in ROWS + 1:
				var s := lerpf(from, to, float(r) / ROWS)
				var d := _deep(c[3], c[0], s)
				row.append(Vector3(c[0], 0, 0) + up * s + n * (d + OUT) if d > -INF else Vector3.INF)
			var m := row[ROWS / 2]
			if was.is_finite() and m.is_finite():
				far += Vector2(m.x - was.x, (m - was).dot(n)).length()
			if m.is_finite():
				was = m
			run.append(far)
			pts.append(row)
			xs.append(c[0])
		# Round the corner of a bus it would go under the pillar.
		while pts.size() > 2 and _bends(pts[pts.size() - 1], pts[pts.size() - 2], n):
			pts.pop_back()
		while pts.size() > 2 and _bends(pts[0], pts[1], n):
			pts.pop_front()
			run.pop_front()
			xs.pop_front()
		if pts.size() < 2:
			continue
		# Along the glass from the middle of the car, so the letters aren't squeezed where it curves.
		var zero := 0.0
		var best := INF
		for k in pts.size():
			if absf(xs[k] - mid) < best:
				best = absf(xs[k] - mid)
				zero = float(run[k]) + (mid - xs[k])
		for k in pts.size():
			var row := PackedVector2Array()
			for r in ROWS + 1:
				var p: Vector3 = pts[k][r]
				row.append(Vector2(0.5 - (float(run[k]) - zero) / (h * WIDE), (head - p.dot(up)) / h if p.is_finite() else 0.0))
			uvs.append(row)
		var inv := (panes[w].mi as Node3D).global_transform.affine_inverse() * car.global_transform
		var a := SurfaceTool.new()
		var b := SurfaceTool.new()
		a.begin(Mesh.PRIMITIVE_TRIANGLES)
		b.begin(Mesh.PRIMITIVE_TRIANGLES)
		var solid := PackedVector3Array()
		for k in pts.size() - 1:
			for r in ROWS:
				for q: Array in [[[k, r], [k + 1, r], [k + 1, r + 1]], [[k, r], [k + 1, r + 1], [k, r + 1]]]:
					var ps := q.map(func(g: Array) -> Vector3: return pts[g[0]][g[1]])
					if not ps.all(func(g: Vector3) -> bool: return g.is_finite()):
						continue
					var flat := ((ps[1] - ps[0]) as Vector3).cross(ps[2] - ps[0])
					if flat.dot(n) > 0.0:          # wound so that it's seen from outside
						ps.reverse()
						q.reverse()
						flat = -flat
					if flat.length() < 1e-9:
						continue
					for j in 3:
						solid.append(ps[j])
						a.set_normal((inv.basis * _normal(pts, q[j][0], q[j][1], n)).normalized())
						a.set_uv(uvs[q[j][0]][q[j][1]])
						a.add_vertex(inv * (ps[j] as Vector3))
					for j in [2, 1, 0]:
						b.set_normal((inv.basis * -n).normalized())
						b.add_vertex(inv * (ps[j] as Vector3 - n * OUT * 0.3))
		if solid.is_empty():
			continue
		a.set_material(front)
		b.set_material(back)
		out.append([panes[w].mi, panes[w].i, b.commit(a.commit()), solid])
	return out

# How far something of the car covers the top edge of the glass from outside, next to its middle.
static func _rim(car: Node3D, glass: Node, cols: Array, mid: float, up: Vector3, n: Vector3) -> float:
	var at := []
	for want: float in [mid - 0.14, mid + 0.14]:
		var c := []
		for list: Array in cols:
			for e: Array in list:
				if c.is_empty() or absf(e[0] - want) < absf(c[0] - want):
					c = e
		if not c.is_empty():
			at.append([c[0], c[1], _deep(c[3], c[0], c[1] - 0.004), 0.0])
	var inv := car.global_transform.affine_inverse()
	var panes: Array = glass.call("_glass_list", car)
	for a: Array in at:
		if a[2] == -INF:
			return 0.0
		var spot: Vector3 = Vector3(a[0], 0, 0) + up * (a[1] - 0.03) + n * (a[2] + 0.02)
		var near := AABB(spot, Vector3.ZERO).grow(0.07)
		for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or not mi.visible or not mi.mesh is ArrayMesh or str(mi.name).begins_with("GloveboxBanner"):
				continue
			var to := inv * mi.global_transform
			if not (to * mi.get_aabb()).intersects(near):
				continue
			var clear: PackedInt32Array = glass.call("_surfs", mi) if mi in panes else PackedInt32Array()
			for i in mi.mesh.get_surface_count():
				if i in clear:
					continue
				var arr := mi.mesh.surface_get_arrays(i)
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
				var x := PackedFloat32Array()
				x.resize(v.size())
				for k in v.size():
					x[k] = to.basis.x.x * v[k].x + to.basis.y.x * v[k].y + to.basis.z.x * v[k].z + to.origin.x - a[0]
				for t in range(0, ix.size() - 2, 3):
					var x0 := x[ix[t]]
					var x1 := x[ix[t + 1]]
					var x2 := x[ix[t + 2]]
					if x0 > 0.0 and x1 > 0.0 and x2 > 0.0 or x0 < 0.0 and x1 < 0.0 and x2 < 0.0:
						continue
					for j in 3:
						var p := ix[t + j]
						var q := ix[t + (j + 1) % 3]
						if x[p] * x[q] > 0.0 or absf(x[p] - x[q]) < 1e-7:
							continue
						var r := to * v[p].lerp(v[q], x[p] / (x[p] - x[q]))
						var off := r.dot(n) - float(a[2])
						var deep := float(a[1]) - r.dot(up)
						if off > 0.001 and off < 0.06 and deep > 0.0 and deep < 0.09:
							a[3] = maxf(a[3], deep)
	return minf(at[0][3], at[1][3]) if at.size() == 2 else 0.0

static func _bends(a: PackedVector3Array, b: PackedVector3Array, n: Vector3) -> bool:
	var d := a[ROWS / 2] - b[ROWS / 2]
	return not d.is_finite() or absf(d.dot(n)) > absf(d.x) * 0.8

static func _normal(pts: Array, k: int, r: int, n: Vector3) -> Vector3:
	var x: Vector3 = pts[mini(k + 1, pts.size() - 1)][r] - pts[maxi(k - 1, 0)][r]
	var y: Vector3 = pts[k][mini(r + 1, ROWS)] - pts[k][maxi(r - 1, 0)]
	var c := x.cross(y).normalized() if x.is_finite() and y.is_finite() else n
	return n if c.length() < 0.5 else c if c.dot(n) > 0.0 else -c

# How far out the glass is there, its outside.
static func _deep(near: PackedVector3Array, x: float, s: float) -> float:
	var p := Vector2(x, s)
	var out := -INF
	for i in range(0, near.size(), 3):
		var a := Vector2(near[i].x, near[i].y)
		var b := Vector2(near[i + 1].x, near[i + 1].y)
		var c := Vector2(near[i + 2].x, near[i + 2].y)
		var den := (b - a).cross(c - a)
		if absf(den) < 1e-9:
			continue
		var v := (p - a).cross(c - a) / den
		var w := (b - a).cross(p - a) / den
		if v < -0.002 or w < -0.002 or v + w > 1.002:
			continue
		out = maxf(out, near[i].z * (1.0 - v - w) + near[i + 1].z * v + near[i + 2].z * w)
	return out
