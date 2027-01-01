extends RefCounted
# A speaker's cone that moves the way a real one does: the cone goes in and out as one piece, and the rubber roll around it stays fixed on
# its outer edge. So it gets pulled flat when the cone comes out, and folds up when it goes in. It's two shapes of the same model, all the
# way out and all the way in, and the picture is made from how much of each there is.

const STEPS := 48

# "roll" is the rubber from the cone to the frame: where it starts, its top and where it ends, each as [from the middle, forwards].
static func of(mesh: Mesh, roll: Array[Vector2], out: float, back: float) -> Mesh:
	var made := ArrayMesh.new()
	made.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE
	made.add_blend_shape(&"out")
	made.add_blend_shape(&"in")
	var rest := _bow(roll[0], roll[2], roll[1].y - (roll[0].y + roll[2].y) * 0.5)
	var long := _long(rest)
	var ways: Array = []
	for z: float in [out, -back]:
		var a := roll[0] + Vector2(0, z)
		# The same length of rubber between two points that are now somewhere else: as high as that makes it.
		var lo := 0.0
		var hi := (roll[1].y - roll[0].y) * 2.0
		for i in 24:
			var h := (lo + hi) * 0.5
			if _long(_bow(a, roll[2], h)) < long:
				lo = h
			else:
				hi = h
		ways.append([z, _bow(a, roll[2], lo)])
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var vs: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var tangents: Variant = arrays[Mesh.ARRAY_TANGENT]
		var shapes: Array[Array] = []
		for w: Array in ways:
			var dv := PackedVector3Array()
			var dn := PackedVector3Array()
			dv.resize(vs.size())
			dn.resize(vs.size())
			for i in vs.size():
				var v := vs[i]
				var r := Vector2(v.x, v.y).length()
				if r <= roll[0].x + 0.0002:
					dv[i] = Vector3(0, 0, w[0])
					continue
				var k := _nearest(rest, Vector2(r, v.z))
				var by: Vector2 = w[1][k] - rest[k]
				var side := Vector3(v.x, v.y, 0) / r
				dv[i] = side * by.x + Vector3(0, 0, by.y)
				var turn := _up(rest, k).angle_to(_up(w[1], k))
				var flat := Vector2(ns[i].dot(side), ns[i].z)
				var now := flat.rotated(turn)
				dn[i] = side * (now.x - flat.x) + Vector3(0, 0, now.y - flat.y)
			var one := []
			one.resize(3)
			one[Mesh.ARRAY_VERTEX] = dv
			one[Mesh.ARRAY_NORMAL] = dn
			if tangents != null:
				var dt := PackedFloat32Array()
				dt.resize((tangents as PackedFloat32Array).size())
				one[Mesh.ARRAY_TANGENT] = dt
			shapes.append(one)
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)
		made.surface_set_material(s, mesh.surface_get_material(s))
	var box := mesh.get_aabb()
	made.custom_aabb = AABB(box.position - Vector3(0, 0, back), box.size + Vector3(0, 0, out + back))
	return made

# 1 is all the way out, -1 all the way in.
static func put(m: MeshInstance3D, x: float) -> void:
	if m == null or m.mesh == null or m.get_blend_shape_count() < 2:
		return
	m.set_blend_shape_value(0, clampf(x, 0.0, 1.0))
	m.set_blend_shape_value(1, clampf(-x, 0.0, 1.0))

# Half an oval from a to b that stands up "h" from the straight line between them.
static func _bow(a: Vector2, b: Vector2, h: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var mid := (a + b) * 0.5
	var half := (b - a) * 0.5
	var up := Vector2(-half.y, half.x).normalized()
	for i in STEPS + 1:
		var t := PI * i / STEPS
		out.append(mid - half * cos(t) + up * h * sin(t))
	return out

static func _long(p: PackedVector2Array) -> float:
	var sum := 0.0
	for i in p.size() - 1:
		sum += p[i].distance_to(p[i + 1])
	return sum

static func _nearest(p: PackedVector2Array, v: Vector2) -> int:
	var best := 0
	for i in p.size():
		if p[i].distance_squared_to(v) < p[best].distance_squared_to(v):
			best = i
	return best

static func _up(p: PackedVector2Array, k: int) -> Vector2:
	var d := (p[mini(k + 1, p.size() - 1)] - p[maxi(k - 1, 0)]).normalized()
	return Vector2(-d.y, d.x)
