extends RefCounted
# The box, the speaker and the amplifier out of their files, and the cable between them.

const DIR := "res://glovebox/mods/subwoofer/"
const Stretch := preload("stretch.gd")
const OUT := 0.034           # metres the cone comes out at most, and goes in
const BACK := 0.026
const HOLE := Vector3(-0.115, 0.215, 0.21)        # where the speaker sits in the box
const BOX_PLUGS := [Vector3(0.416, 0.20, -0.025), Vector3(0.416, 0.20, -0.075)]
const AMP_PLUGS := [Vector3(0.278, 0.026, 0.020), Vector3(0.278, 0.026, -0.020)]
const KNOB := Vector3(0.152, 0.0528, -0.0015)
const LEDS := [Vector3(0.206, 0.0528, 0.010), Vector3(0.206, 0.0528, -0.010)]       # on, clip

static var _parts := {}

static func add(to: Node3D, n: String, at := Transform3D()) -> MeshInstance3D:
	if _parts.is_empty():
		_parts["none"] = null
		for f: String in ["box.glb", "sub.glb", "amp.glb"]:
			var doc := GLTFDocument.new()
			var st := GLTFState.new()
			if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + f), "", st) != OK:
				continue
			var made := doc.generate_scene(st)
			for m: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
				_parts[str(m.name)] = Stretch.of(m.mesh, [Vector2(0.112, 0.012), Vector2(0.131, 0.033), Vector2(0.151, 0.014)] as Array[Vector2], OUT, BACK) if m.name == &"Cone" else m.mesh
			made.free()
	var m := MeshInstance3D.new()
	m.name = n
	m.mesh = _parts.get(n)
	m.transform = at
	m.visibility_range_end = 110.0
	m.set_meta(&"tld_no_wear", true)
	to.add_child(m)
	return m

# A cable that hangs down a little between two plugs, never lower than the lower one of them by more than a bit.
static func cable(a: Vector3, da: Vector3, b: Vector3, db: Vector3, up: Vector3, colour: Color) -> MeshInstance3D:
	var far := a.distance_to(b)
	var p1 := a + da * minf(0.10, far * 0.3) - up * minf(far * 0.12, 0.10)
	var p2 := b + db * minf(0.10, far * 0.3) - up * minf(far * 0.12, 0.02)
	var pts := PackedVector3Array()
	for i in 17:
		pts.append(a.bezier_interpolate(p1, p2, b, i / 16.0))
	const N := 6
	const R := 0.0042
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in pts.size():
		var d := (pts[mini(i + 1, 16)] - pts[maxi(i - 1, 0)]).normalized()
		var u := d.cross(up if absf(d.dot(up)) < 0.95 else Vector3.RIGHT).normalized()
		var w := d.cross(u)
		for q in N:
			var n := u * cos(TAU * q / N) + w * sin(TAU * q / N)
			st.set_normal(n)
			st.add_vertex(pts[i] + n * R)
	for i in pts.size() - 1:
		for q in N:
			var e := (q + 1) % N
			for v: int in [i * N + q, (i + 1) * N + e, i * N + e, i * N + q, (i + 1) * N + q, (i + 1) * N + e]:
				st.add_index(v)
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = 0.6
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visibility_range_end = 25.0
	return m
