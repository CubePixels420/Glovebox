extends Node3D
# Stands in for the scene of a car's body. It takes the body of the game's own boxy four-door, cuts it in two between the doors, pushes
# the back away and fills in what's missing: roof, floor and pipes by drawing the car's own shapes longer, the rest with new pieces.

const Model := preload("model.gd")
const LONG := 2.10           # m, how much longer it gets
const CUT := 0.0072          # where it's cut, in the middle of the post between the doors
const STAY := ["FrontSeat", "fejtamla"]      # the front seats lean over the cut and stay in one piece
const GO := ["RRDoorSlot", "RLDoorSlot"]     # the back doors go as a whole, their hinges are right at the cut
const TRUNK := "Slots/TrunkSlot/Car05Trunk/TRUNK"
# What you bump into in the new part, on both sides: size, where, seen through
const WALLS := [
	[Vector3(0.0925, 0.605, LONG), Vector3(0.729, 0.113, LONG * 0.5 + CUT), false], [Vector3(0.03, 0.39, 0.16), Vector3(0.663, 0.601, 1.05), false],
	[Vector3(0.05, 0.36, 0.90), Vector3(0.668, 0.585, 0.5175), true], [Vector3(0.05, 0.36, 0.90), Vector3(0.668, 0.585, 1.5825), true],
]
const THINGS := [
	[Vector3(1.38, 0.56, 0.05), Vector3(0.0, 0.14, 0.284)], [Vector3(0.06, 0.40, 0.05), Vector3(0.56, 0.62, 0.284)], [Vector3(0.06, 0.40, 0.05), Vector3(-0.56, 0.62, 0.284)],
	[Vector3(0.46, 0.16, 1.48), Vector3(-0.46, -0.055, 1.09)], [Vector3(0.12, 0.36, 1.48), Vector3(-0.63, 0.19, 1.09)],
	[Vector3(0.45, 0.16, 0.05), Vector3(-0.46, 0.09, 0.37)], [Vector3(0.45, 0.16, 0.05), Vector3(-0.46, 0.09, 1.81)],
	[Vector3(0.30, 0.44, 1.48), Vector3(0.545, 0.08, 1.09)],
]
const IN_THE_LOUNGE := ["Partition", "PartGlass", "TV", "Screen", "Rug", "Sofa", "Bar", "FridgeGlow", "Bottles", "Glasses", "Ice", "Knob", "Rocker", "Glow", "Cove", "Stars",
	"OperaGlow_R", "OperaGlow_L", "Ledge_R", "Ledge_L", "Rails"]

static var donor: PackedScene
static var _cut := {}        # path of a mesh -> the long one

var _glass := {}

func _enter_tree() -> void:
	if get_child_count() == 0:
		_make()

func _make() -> void:
	var d := donor.instantiate() as Node3D
	var trunk := d.get_node_or_null(TRUNK) as Node3D
	if trunk:
		var b := Model.piece("Boomerang")
		trunk.add_child(b)
		b.transform = _over(b, d).affine_inverse() * b.transform
	for c in d.get_children():
		if c is Node3D:
			_stretch(c as Node3D, Transform3D(), Transform3D(), false, d)
	for m: MeshInstance3D in d.find_children("*", "MeshInstance3D", true, false):
		var mat := m.get_active_material(0) if m.mesh and m.mesh.get_surface_count() > 0 else null
		if mat and mat.resource_name in ["Glass", "GlassNoReflection"]:
			_glass[mat.resource_name] = mat
	for c in d.get_children():
		d.remove_child(c)
		c.owner = null
		add_child(c)
	d.free()
	var com := get_node_or_null(^"centerofmass") as Node3D
	if com:
		com.position.z = CUT + LONG * 0.5 - 0.10
	for s: String in ["_R", "_L"]:
		for n: String in ["Mid", "MidTop", "MidTrim", "MidChrome", "MidLine", "Opera"]:
			_put(n + s)
		for n: String in ["Win0", "Win1"]:
			for w: Array in [["_out", "Glass"], ["_in", "GlassNoReflection"]]:
				var g := _put(n + w[0] + s)
				if g and _glass.has(w[1]):
					g.set_surface_override_material(0, _glass[w[1]])
					g.remove_meta(&"tld_no_wear")
		for i in WALLS.size():
			var w: Array = WALLS[i]
			var k := 1.0 if s == "_R" else -1.0
			_solid("Long%d%s" % [i, s], w[0], (w[1] as Vector3) * Vector3(k, 1.0, 1.0), w[2], 0.0 if i == 0 else 0.22 * k)
	for i in THINGS.size():
		_solid("Lounge%d" % i, THINGS[i][0], THINGS[i][1], false, 0.0)
	for n: String in IN_THE_LOUNGE + Model.moves.keys():
		_put(n)

func _put(n: String) -> MeshInstance3D:
	var m := Model.piece(n)
	if m:
		m.name = n
		add_child(m)
	return m

func _solid(n: String, size: Vector3, at: Vector3, glass: bool, lean: float) -> void:
	var top := Node3D.new()
	top.name = n
	top.set_meta(&"unity_name", n)
	if glass:
		top.set_meta(&"unity_layer", "Glass")
	get_node(^"Colliders").add_child(top)
	top.transform = Transform3D(Basis(Vector3.BACK, lean), at)
	var b := StaticBody3D.new()
	b.name = "Collider"
	top.add_child(b)
	var c := CollisionShape3D.new()
	c.name = "Box"
	c.shape = BoxShape3D.new()
	(c.shape as BoxShape3D).size = size
	b.add_child(c)

static func _over(n: Node, top: Node) -> Transform3D:
	var t := Transform3D()
	var p := n.get_parent()
	while p != null and p != top:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t

# Everything behind the cut moves back. was and now: where the node above this one was and is.
func _stretch(n: Node3D, was: Transform3D, now: Transform3D, stay: bool, top: Node, go := false) -> void:
	var old := was * n.transform
	var to := old
	stay = stay or STAY.any(func(s: String) -> bool: return str(n.name).begins_with(s))
	if go or str(n.name) in GO:
		go = true
		to.origin.z += LONG
	elif not stay:
		if n is CollisionShape3D and (n as CollisionShape3D).shape is BoxShape3D:
			var size := ((n as CollisionShape3D).shape as BoxShape3D).size
			var b := old * AABB(-size * 0.5, size)
			if b.position.z < CUT - 0.06 and b.end.z > CUT + 0.06:
				var axis := 0
				for i in 3:
					if absf(old.basis[i].normalized().z) > absf(old.basis[axis].normalized().z):
						axis = i
				size[axis] += LONG / old.basis[axis].length()
				var s := BoxShape3D.new()
				s.size = size
				(n as CollisionShape3D).shape = s
				to.origin.z += LONG * 0.5
			elif b.get_center().z > CUT:
				to.origin.z += LONG
		elif n is MeshInstance3D and (n as MeshInstance3D).mesh is ArrayMesh:
			var m := n as MeshInstance3D
			var b := old * m.get_aabb()
			if str(n.name).strip_edges() == "fr seat":
				m.mesh = _longer(m.mesh, old, str(top.get_path_to(n)), true)
			elif b.position.z < CUT - 0.05 and b.end.z > CUT + 0.05:
				m.mesh = _longer(m.mesh, old, str(top.get_path_to(n)), false)
			elif b.get_center().z > CUT:
				to.origin.z += LONG
		elif old.origin.z > CUT:
			to.origin.z += LONG
	n.transform = now.affine_inverse() * to
	for c in n.get_children():
		if c is Node3D:
			_stretch(c as Node3D, old, to, stay, top, go)

# A shape cut at one place and drawn out. whole: its loose pieces go one way or the other and none is cut.
static func _longer(mesh: ArrayMesh, t: Transform3D, key: String, whole: bool) -> ArrayMesh:
	if _cut.has(key):
		return _cut[key]
	var out := ArrayMesh.new()
	var by := t.basis.inverse() * Vector3(0, 0, LONG)
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		if uv.is_empty():
			uv.resize(v.size())
		var p := t * v
		var far := PackedByteArray()
		far.resize(v.size())
		if whole:
			_pieces(p, ix, far)
		else:
			var chrome := key.ends_with("chrome")
			for i in p.size():
				far[i] = int(p[i].z > CUT)
				# The rods of the front headrests lean over the cut, and stay with their seats.
				if chrome and far[i] and p[i].z < 0.5 and absf(p[i].x) < 0.5 and p[i].y > 0.3:
					far[i] = 0
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var add := func(q: Array, back: bool) -> void:
			st.set_normal(q[1])
			st.set_uv(q[2])
			st.add_vertex((q[0] as Vector3) + (by if back else Vector3.ZERO))
		for i in range(0, ix.size() - 2, 3):
			var c := [ix[i], ix[i + 1], ix[i + 2]]
			var f := far[c[0]] + far[c[1]] + far[c[2]]
			if f == 0 or f == 3:
				for j: int in c:
					add.call([v[j], n[j], uv[j]], f == 3)
				continue
			# Through this one goes the cut. The corners in front and behind keep their own triangles, and a band goes in between.
			var sides := [[], []]
			var edge: Array = []
			for k in 3:
				var x: int = c[k]
				var y: int = c[(k + 1) % 3]
				(sides[far[x]] as Array).append([v[x], n[x], uv[x]])
				if far[x] != far[y]:
					var w := (CUT - p[x].z) / (p[y].z - p[x].z)
					var q := [v[x].lerp(v[y], w), n[x].lerp(n[y], w).normalized(), uv[x].lerp(uv[y], w), p[x].lerp(p[y], w), far[x]]
					(sides[0] as Array).append(q)
					(sides[1] as Array).append(q)
					edge.append(q)
			for b in 2:
				var poly: Array = sides[b]
				for k in range(1, poly.size() - 1):
					for q: Array in [poly[0], poly[k], poly[k + 1]]:
						add.call(q, b == 1)
			var mid: Vector3 = ((edge[0][3] as Vector3) + edge[1][3]) * 0.5
			if absf(mid.x) > 0.6 and mid.y > -0.145 and mid.y < 0.796:
				continue             # beside the doors new pieces go in
			# Going round the triangle, the one that leaves to the back comes first for the front half.
			var one: Array = edge[0] if edge[0][4] == 0 else edge[1]
			var two: Array = edge[1] if edge[0][4] == 0 else edge[0]
			# The picture on it goes on for one whole turn, so that it fits again at the other end.
			var along := _along(v, uv, p, c)
			for k in 6:
				var g := by * (k / 6.0)
				var h := by * ((k + 1) / 6.0)
				var ug := along * (k / 6.0)
				var uh := along * ((k + 1) / 6.0)
				var quad := [[one[0] + g, one[1], one[2] + ug], [one[0] + h, one[1], one[2] + uh], [two[0] + h, two[1], two[2] + uh], [two[0] + g, two[1], two[2] + ug]]
				for q: int in [0, 1, 2, 0, 2, 3]:
					add.call(quad[q], false)
		st.index()
		if a[Mesh.ARRAY_TANGENT] != null:
			st.generate_tangents()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
		out.surface_set_material(s, mesh.surface_get_material(s))
		out.surface_set_name(s, mesh.surface_get_name(s))
	_cut[key] = out
	return out

# Which way the picture runs along the car on this triangle: one of its two directions.
static func _along(v: PackedVector3Array, uv: PackedVector2Array, p: PackedVector3Array, c: Array) -> Vector2:
	var a := p[c[1]] - p[c[0]]
	var b := p[c[2]] - p[c[0]]
	var n := a.cross(b)
	var d := (Vector3.BACK - n * (n.z / maxf(n.length_squared(), 1e-12)))
	var aa := a.dot(a)
	var bb := b.dot(b)
	var ab := a.dot(b)
	var det := maxf(aa * bb - ab * ab, 1e-12)
	var x := (d.dot(a) * bb - d.dot(b) * ab) / det
	var y := (d.dot(b) * aa - d.dot(a) * ab) / det
	var g := (uv[c[1]] - uv[c[0]]) * x + (uv[c[2]] - uv[c[0]]) * y
	return Vector2(signf(g.x), 0.0) if absf(g.x) > absf(g.y) else Vector2(0.0, signf(g.y))

# Loose pieces: what's behind the front seats goes back as a whole.
static func _pieces(p: PackedVector3Array, ix: PackedInt32Array, far: PackedByteArray) -> void:
	var up := PackedInt32Array(range(p.size()))
	var same := {}
	for i in p.size():
		var k := Vector3i((p[i] * 5000.0).round())
		if same.has(k):
			up[i] = same[k]
		else:
			same[k] = i
	var find := func(i: int) -> int:
		while up[i] != i:
			up[i] = up[up[i]]
			i = up[i]
		return i
	for i in range(0, ix.size() - 2, 3):
		var a: int = find.call(ix[i])
		for k in 2:
			var b: int = find.call(ix[i + 1 + k])
			if a != b:
				up[b] = a
	var least := {}
	for i in p.size():
		var r: int = find.call(i)
		least[r] = minf(least.get(r, INF), p[i].z)
	for i in p.size():
		far[i] = int(float(least[find.call(i)]) > 0.21)
