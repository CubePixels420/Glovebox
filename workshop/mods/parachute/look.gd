extends RefCounted
# How a parachute looks: packed, and open.

const DIR := "res://glovebox/mods/parachute/"
const GORES := 14
const WIDE := 3.3
const ROPES := 5.4           # metres from the shoulders to the edge
# The game's own cloth: dirty linen, and the threads you feel in it.
const LINEN := "res://assets/items/cars/targonca/targonca_videoblocks-dirty-linen-fabric-closeup-background_s6k2c181_thumbnail-full01.jpg"
const THREADS := "res://assets/shared/textures/fabric_jute_matting2_512_normal.png"
static var _mats := {}
static var _pack: ArrayMesh
static var _top := {}            # whole, with a hole, in rags
static var _sounds := {}

# `cloth`: how often the threads repeat in a metre, 0 for what isn't woven.
static func mat(n: String, c: Color, two := false, cloth := 0.0) -> StandardMaterial3D:
	if not _mats.has(n):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.92
		if cloth > 0.0:
			m.uv1_scale = Vector3.ONE * cloth
			if ResourceLoader.exists(LINEN):
				m.albedo_texture = load(LINEN)
				m.albedo_color = Color(minf(c.r * 1.35, 1.0), minf(c.g * 1.35, 1.0), minf(c.b * 1.35, 1.0))      # the picture is a bit dark
			if ResourceLoader.exists(THREADS):
				m.normal_enabled = true
				m.normal_texture = load(THREADS)
				m.normal_scale = 0.9
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			m.roughness = 1.0
		if two:
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.backlight_enabled = true
			m.backlight = c * 0.45
		_mats[n] = m
	return _mats[n]

static func sound(n: String) -> AudioStream:
	if not _sounds.has(n):
		_sounds[n] = AudioStreamOggVorbis.load_from_file(DIR + n) if FileAccess.file_exists(DIR + n) else null
	return _sounds[n]

# A box with its edges cut off, lying in x and z.
static func _box(st: SurfaceTool, at: Vector3, s: Vector3, e: float) -> void:
	var r := []
	for q: Array in [[-s.y * 0.5, e], [-s.y * 0.5 + e, 0.0], [s.y * 0.5 - e, 0.0], [s.y * 0.5, e]]:
		var x: float = s.x * 0.5 - q[1]
		var z: float = s.z * 0.5 - q[1]
		var c: float = minf(e, minf(x, z) * 0.9)
		r.append([Vector3(-x + c, q[0], z), Vector3(x - c, q[0], z), Vector3(x, q[0], z - c), Vector3(x, q[0], -z + c), Vector3(x - c, q[0], -z), Vector3(-x + c, q[0], -z), Vector3(-x, q[0], -z + c), Vector3(-x, q[0], z - c)].map(func(v: Vector3) -> Vector3: return v + at))
	for i in 3:
		for k in 8:
			var n := (k + 1) % 8
			_face(st, [r[i][k], r[i][n], r[i + 1][n], r[i + 1][k]])
	_face(st, r[3])
	var low: Array = r[0].duplicate()
	low.reverse()
	_face(st, low)

static func _face(st: SurfaceTool, p: Array) -> void:
	var n := ((p[1] - p[0]) as Vector3).cross(p[2] - p[0]).normalized()
	for i in range(1, p.size() - 1):
		for v: Vector3 in [p[0], p[i + 1], p[i]]:
			st.set_normal(n)
			st.set_uv(Vector2(v.x, v.z) if absf(n.y) >= maxf(absf(n.x), absf(n.z)) else Vector2(v.z, v.y) if absf(n.x) > absf(n.z) else Vector2(v.x, v.y))
			st.add_vertex(v)

static func _make(parts: Array) -> ArrayMesh:
	var out := ArrayMesh.new()
	for q: Array in parts:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		(q[1] as Callable).call(st)
		st.generate_tangents()
		st.commit(out)
		out.surface_set_material(out.get_surface_count() - 1, q[0])
	return out

# Lying on its back: 36 cm wide, 11 cm high, 32 cm deep. Under a seat you see its front with the handle.
static func pack(_under: bool) -> Node3D:
	if _pack == null:
		_pack = _make([
			[mat("olive", Color(0.24, 0.26, 0.15), false, 5.0), func(st: SurfaceTool) -> void:
				_box(st, Vector3(0, 0, 0), Vector3(0.34, 0.100, 0.30), 0.022)
				_box(st, Vector3(0, 0.052, 0.02), Vector3(0.24, 0.018, 0.20), 0.008)],
			[mat("strap", Color(0.09, 0.09, 0.085), false, 9.0), func(st: SurfaceTool) -> void:
				for x: float in [-0.10, 0.10]:
					_box(st, Vector3(x, 0.0, 0.0), Vector3(0.034, 0.108, 0.308), 0.004)],
			[mat("steel", Color(0.55, 0.55, 0.53)), func(st: SurfaceTool) -> void:
				for x: float in [-0.10, 0.10]:
					_box(st, Vector3(x, 0.0, -0.156), Vector3(0.046, 0.034, 0.010), 0.003)],
			[mat("red", Color(0.62, 0.07, 0.04)), func(st: SurfaceTool) -> void:
				_box(st, Vector3(0, 0.010, -0.160), Vector3(0.090, 0.022, 0.018), 0.006)],
			[mat("tag", Color(0.80, 0.77, 0.66)), func(st: SurfaceTool) -> void:
				_box(st, Vector3(0.0, -0.022, -0.151), Vector3(0.075, 0.026, 0.004), 0.001)]])
	var n := Node3D.new()
	n.name = "Pack"
	var m := MeshInstance3D.new()
	m.mesh = _pack
	m.set_meta(&"tld_no_wear", true)
	n.add_child(m)
	return n

# Seen from the shoulders it hangs on: a round one, in two colours, with a hole in the top, and its ropes.
static func tear(c: Node3D, how: int) -> void:
	(c.get_child(0) as MeshInstance3D).mesh = _cloth(clampi(how, 0, 2))

static func _cloth(how: int) -> ArrayMesh:
	if not _top.has(how):
		var rings := [[0.30, ROPES + 2.05], [1.35, ROPES + 1.85], [2.35, ROPES + 1.28], [WIDE, ROPES + 0.30], [WIDE * 0.985, ROPES + 0.05]]
		var gores := func(st: SurfaceTool, odd: int) -> void:
			for g in GORES:
				if g % 2 != odd:
					continue
				for r in rings.size() - 1:
					if how == 1 and (g == 3 and r in [1, 2] or g == 4 and r == 2) or how == 2 and (g in [2, 3, 4, 9] and r > 0 or g in [5, 8, 11] and r > 1 or g == 12 and r == 2):
						continue
					var p := []
					for q: Array in [[g, r], [g + 1, r], [g + 1, r + 1], [g, r + 1]]:
						var a := TAU * float(q[0]) / GORES
						p.append(Vector3(cos(a) * float(rings[q[1]][0]), rings[q[1]][1], sin(a) * float(rings[q[1]][0])))
					# Each one is blown out a little between its two seams.
					var mid: Vector3 = (p[0] + p[1] + p[2] + p[3]) * 0.25
					mid += Vector3(mid.x, (mid.y - ROPES) * 0.9 + 0.3, mid.z).normalized() * (0.05 + 0.05 * r)
					if how == 2:              # the edges hang down in tatters
						for i in 4:
							p[i] += Vector3(sin(g * 7.0 + i * 2.0 + r), 0.0, cos(g * 5.0 + i * 3.0)) * 0.16 * r
							p[i].y -= 0.35 * r * absf(sin(g * 3.1 + i))
					for i in 4:
						_face(st, [p[i], p[(i + 1) % 4], mid])
		var ropes := func(st: SurfaceTool) -> void:
			for g in GORES:
				var a := TAU * g / GORES
				var top := Vector3(cos(a) * WIDE * 0.985, ROPES + 0.05, sin(a) * WIDE * 0.985)
				var low := Vector3(0.17 * signf(cos(a) + 0.001), 0.0, 0.05 * sin(a))
				var side := (top - low).cross(Vector3.UP).normalized() * 0.008
				var other := (top - low).cross(side).normalized() * 0.008
				_face(st, [low - side, low + side, top + side, top - side])
				_face(st, [low - other, low + other, top + other, top - other])
		_top[how] = _make([[mat("cream", Color(0.80, 0.76, 0.64), true, 1.1), gores.bind(0)], [mat("orange", Color(0.72, 0.27, 0.07), true, 1.1), gores.bind(1)], [mat("rope", Color(0.62, 0.60, 0.52), true), ropes]])
	return _top[how]

static func canopy() -> Node3D:
	var n := Node3D.new()
	n.name = "Parachute"
	var m := MeshInstance3D.new()
	m.mesh = _cloth(0)
	m.extra_cull_margin = 2.0
	n.add_child(m)
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return n
