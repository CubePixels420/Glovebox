extends RefCounted
# The bottle, the refill tank and the nozzle on the hood, out of their files, and the hose between them.

const DIR := "res://glovebox/mods/nos/"
const WHEEL := Vector3(-0.292, 0.102, 0.0)       # the valve's hand wheel turns round X here
const DIAL := Vector3(-0.252, 0.1685, 0.009)
const LEAN := 0.6632
const OUTLET := Vector3(-0.252, 0.102, -0.072)
const EMPTY := deg_to_rad(225.0)
const FULL := deg_to_rad(-45.0)

static var _parts := {}

static func part(n: String) -> Mesh:
	if _parts.is_empty():
		_parts["none"] = null
		for f: String in ["bottle.glb", "tank.glb"]:
			var doc := GLTFDocument.new()
			var st := GLTFState.new()
			if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + f), "", st) != OK:
				continue
			var made := doc.generate_scene(st)
			for m: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
				_parts[str(m.name)] = m.mesh
			made.free()
	return _parts.get(n)

static func add(to: Node3D, n: String, at := Transform3D()) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = n
	m.mesh = part(n)
	m.transform = at
	m.visibility_range_end = 90.0
	m.set_meta(&"tld_no_wear", true)
	to.add_child(m)
	return m

static func bottle(into: Node3D, fill: float) -> void:
	add(into, "Bottle")
	add(into, "Wheel", Transform3D(Basis(), WHEEL))
	add(into, "Needle", needle(fill))

static func needle(fill: float) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, LEAN) * Basis(Vector3.UP, lerpf(EMPTY, FULL, clampf(fill, 0.0, 1.0))), DIAL)

static var _braid: StandardMaterial3D
static func braid() -> StandardMaterial3D:
	if _braid:
		return _braid
	var n := 32
	var img := Image.create(n, n, true, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var a := posmod(x + y, 8) - 3.5
			var b := posmod(x - y, 8) - 3.5
			var over := posmod(floori((x + y) / 8.0) + floori((x - y) / 8.0), 2) == 0
			var v := (1.0 - absf(a if over else b) / 5.5) * (0.62 if over else 0.50)
			img.set_pixel(x, y, Color(v, v, v * 1.02))
	img.generate_mipmaps()
	_braid = StandardMaterial3D.new()
	_braid.albedo_texture = ImageTexture.create_from_image(img)
	_braid.metallic = 0.55
	_braid.roughness = 0.42
	return _braid

# A hose along these points, with its corners rounded off.
static func hose(corners: Array[Vector3], r: float, bend: float) -> ArrayMesh:
	var pts: Array[Vector3] = [corners[0]]
	for i in range(1, corners.size() - 1):
		var c := corners[i]
		var b := minf(bend, minf(c.distance_to(corners[i - 1]), c.distance_to(corners[i + 1])) * 0.48)
		var p := c + (corners[i - 1] - c).normalized() * b
		var q := c + (corners[i + 1] - c).normalized() * b
		for k in 7:
			var t := k / 6.0
			pts.append(p.lerp(c, t).lerp(c.lerp(q, t), t))
	pts.append(corners[-1])
	const N := 8
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u := Vector3.ZERO
	var far := 0.0
	for i in pts.size():
		var d := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		if i == 0:
			u = d.cross(Vector3.UP if absf(d.y) < 0.8 else Vector3.RIGHT).normalized()
		else:
			far += pts[i].distance_to(pts[i - 1])
		u = (u - d * u.dot(d)).normalized()
		var w := d.cross(u)
		for q in N + 1:
			var n := u * cos(TAU * q / N) + w * sin(TAU * q / N)
			st.set_normal(n)
			st.set_uv(Vector2(2.0 * q / N, far / (r * 3.2)))
			st.add_vertex(pts[i] + n * r)
	for i in pts.size() - 1:
		for q in N:
			var a := i * (N + 1) + q
			var b := a + N + 1
			for v: int in [a, b + 1, a + 1, a, b, b + 1]:
				st.add_index(v)
	var m := st.commit()
	m.surface_set_material(0, braid())
	return m

static func sound(file: String, loop := false) -> AudioStream:
	var s := AudioStreamOggVorbis.load_from_file(DIR + file) if FileAccess.file_exists(DIR + file) else null
	if s:
		s.loop = loop
	return s
