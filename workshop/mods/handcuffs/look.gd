extends RefCounted
# A pair of handcuffs, made here: two flat rings with a lock on each, and a few links of chain.

const RING := 0.0335         # inside a cuff
const LINKS := 7             # at most: as many as it takes from one ring to the other
static var _made := {}

static func _steel(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = 0.55
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

# A flat band bent round in the plane of X and Y, from one angle to another.
static func _band(st: SurfaceTool, r0: float, r1: float, wide: float, from: float, to: float) -> void:
	var n := maxi(6, ceili((to - from) / 0.16))
	var w := wide * 0.5
	for i in n:
		var a := lerpf(from, to, float(i) / n)
		var b := lerpf(from, to, float(i + 1) / n)
		var da := Vector3(cos(a), sin(a), 0)
		var db := Vector3(cos(b), sin(b), 0)
		var z := Vector3(0, 0, w)
		_quad(st, da * r1 - z, db * r1 - z, db * r1 + z, da * r1 + z, da, db)
		_quad(st, da * r0 - z, da * r0 + z, db * r0 + z, db * r0 - z, -da, -db, true)
		_quad(st, da * r0 + z, da * r1 + z, db * r1 + z, db * r0 + z, Vector3.BACK, Vector3.BACK)
		_quad(st, da * r0 - z, db * r0 - z, db * r1 - z, da * r1 - z, Vector3.FORWARD, Vector3.FORWARD)

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, na: Vector3, nb: Vector3, inner := false) -> void:
	var ns := [na, na, nb, nb] if inner else [na, nb, nb, na]
	var ps := [a, b, c, d]
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(ns[i])
		st.add_vertex(ps[i])

static func _box(st: SurfaceTool, at: Vector3, size: Vector3) -> void:
	for i in 6:
		var n := Vector3.ZERO
		n[i % 3] = 1.0 if i < 3 else -1.0
		var u := Vector3.ZERO
		u[(i + 1) % 3] = 1.0
		var v := n.cross(u)
		_quad(st, at + (n - u - v) * size * 0.5, at + (n + u - v) * size * 0.5, at + (n + u + v) * size * 0.5, at + (n - u + v) * size * 0.5, n, n)

# The ring lies in X and Y, the chain leaves it at +X.
static func ring() -> Mesh:
	if _made.has("ring"):
		return _made.ring
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_band(st, RING, RING + 0.0042, 0.0075, 0.0, TAU)
	st.set_material(_steel(Color(0.78, 0.79, 0.81), 0.28))
	var m := st.commit()
	# The two cheeks with the lock between them.
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_band(st, RING + 0.0005, RING + 0.0115, 0.0125, -0.75, 0.75)
	_box(st, Vector3(RING + 0.013, 0, 0), Vector3(0.007, 0.012, 0.010))
	for y in 5:
		_box(st, Vector3(-cos(y * 0.13) * (RING + 0.0045), sin(y * 0.13) * (RING + 0.0045), 0), Vector3(0.002, 0.002, 0.006))
	st.set_material(_steel(Color(0.62, 0.63, 0.66), 0.34))
	st.commit(m)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s: float in [-1.0, 1.0]:
		_box(st, Vector3(RING * 0.93 + 0.006, 0.012, 0.0063 * s), Vector3(0.0028, 0.0045, 0.0006))
	st.set_material(_steel(Color(0.02, 0.02, 0.02), 0.8))
	st.commit(m)
	_made.ring = m
	return m

static func link() -> Mesh:
	if not _made.has("link"):
		var t := TorusMesh.new()
		t.inner_radius = 0.0048
		t.outer_radius = 0.0088
		t.rings = 14
		t.ring_segments = 8
		t.material = _steel(Color(0.72, 0.73, 0.75), 0.3)
		_made.link = t
	return _made.link

static func _show(on: Node3D, m: Mesh, n: String) -> MeshInstance3D:
	var i := MeshInstance3D.new()
	i.name = n
	i.mesh = m
	i.visibility_range_end = 45.0
	i.set_meta(&"tld_no_wear", true)
	on.add_child(i)
	return i

# Both rings and the chain, on their own. place() puts them where they belong.
static func pair() -> Node3D:
	var n := Node3D.new()
	n.name = "Cuffs"
	_show(n, ring(), "A")
	_show(n, ring(), "B")
	for i in LINKS:
		_show(n, link(), "Link%d" % i)
	return n

# a and b: each ring, in the measures of what the pair hangs on. Their X is turned towards each other.
static func place(n: Node3D, a: Transform3D, b: Transform3D) -> void:
	(n.get_node(^"A") as Node3D).transform = a
	(n.get_node(^"B") as Node3D).transform = b
	var k := a.basis.get_scale().x
	var from := a * Vector3(RING + 0.018, 0, 0)
	var to := b * Vector3(RING + 0.018, 0, 0)
	var way := to - from
	var x := way.normalized() if way.length() > 0.002 else a.basis.x.normalized()
	var up := a.basis.z.normalized()
	if absf(up.dot(x)) > 0.9:
		up = a.basis.y.normalized()
	var z := x.cross(up).normalized()
	up = z.cross(x)
	var many := clampi(roundi(way.length() / (0.0172 * k)), 3, LINKS)
	for i in LINKS:
		var l := n.get_node(NodePath("Link%d" % i)) as Node3D
		l.visible = i < many
		var f := (i + 0.5) / many
		# Every other link stands on its edge, and they're a little longer than they're wide.
		var bas := Basis(x * 1.35, up, z) if i % 2 == 0 else Basis(x * 1.35, z, -up)
		l.transform = Transform3D(Basis(bas.x * k, bas.y * k, bas.z * k), from.lerp(to, f))

# How it lies on the ground or hangs from your hand.
static func loose() -> Node3D:
	var n := pair()
	place(n, Transform3D(Basis(Vector3.BACK, 0.25), Vector3(-0.066, 0.002, 0)), Transform3D(Basis(Vector3.BACK, PI - 0.35), Vector3(0.066, 0.004, 0.002)))
	return n
