extends RefCounted
# One map: reads it, and puts it together. Both can run on a thread.

const Look := preload("look.gd")
const HERE := "res://glovebox/mods/maps/"
const CELL := 120.0

static var _props := {}          # name: [[mesh, material], ...]
static var _about := {}          # name: { boxes, far }

var id := ""
var info := {}
var grid := PackedFloat32Array()
var wide := 0
var deep := 0
var half := Vector2.ONE
var step := 4.0
var meshes := []                 # [name, mesh]

static func _meshes(file: String) -> Array:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(HERE + file), "", st) != OK:
		return []
	var out := []
	var nodes := st.get_nodes()
	var got := st.get_meshes()
	for n: GLTFNode in nodes:
		if n.mesh >= 0:
			out.append([str(n.original_name), (got[n.mesh] as GLTFMesh).mesh.get_mesh()])
	return out

static func json(file: String) -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(HERE + file))
	return d if d is Dictionary else {}

static func props() -> void:
	if not _props.is_empty():
		return
	_about = json("props.json")
	var all := {}
	for e: Array in _meshes("props.glb"):
		var q: PackedStringArray = str(e[0]).split("|")
		if not all.has(q[1]):
			all[q[1]] = []
		all[q[1]].append([e[1], q[0]])
	_props = all

# Only the shape of the ground: that has to be there before the rest.
func ground_from(what: String) -> bool:
	id = what
	info = json(id + ".json")
	var im := Image.new()
	if info.is_empty() or im.load_png_from_buffer(FileAccess.get_file_as_bytes(HERE + id + "_ground.png")) != OK:
		return false
	im.convert(Image.FORMAT_RGB8)
	wide = im.get_width()
	deep = im.get_height()
	half = Vector2(info.size[0], info.size[1])
	step = info.res
	var raw := im.get_data()
	var low := float(info.low)
	var k := (float(info.high) - low) / 65535.0
	grid.resize(wide * deep)
	for i in wide * deep:
		grid[i] = low + (raw[i * 3] * 256 + raw[i * 3 + 1]) * k
	return true

func height(x: float, z: float) -> float:
	var u := clampf((x + half.x) / step, 0.0, wide - 1.001)
	var v := clampf((z + half.y) / step, 0.0, deep - 1.001)
	var i := int(u)
	var j := int(v)
	u -= i
	v -= j
	var n := j * wide + i
	return lerpf(lerpf(grid[n], grid[n + 1], u), lerpf(grid[n + wide], grid[n + wide + 1], u), v)

func read() -> void:
	props()
	meshes = _meshes(id + ".glb")

func build() -> Node3D:
	var top := Node3D.new()
	top.name = "Map_" + id
	var bodies := {}
	for e: Array in meshes:
		var q: PackedStringArray = str(e[0]).split("|")
		var m := MeshInstance3D.new()
		m.name = str(e[0]).replace("|", "_")
		m.mesh = e[1]
		m.material_override = Look.of(q[0])
		if q[0] in ["road", "line", "dirt", "fence", "lamp", "window"]:
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if q[0] == "line":
			m.visibility_range_end = 500.0
		top.add_child(m)
		if q[1] != "":
			var s := CollisionShape3D.new()
			s.shape = (e[1] as Mesh).create_trimesh_shape()
			_body(top, bodies, q[1]).add_child(s)
	for b: Array in info.boxes:
		_solid(_body(top, bodies, str(b[8])), Transform3D(Basis(Vector3.UP, b[6]) * Basis(Vector3.RIGHT, b[7]), Vector3(b[0], b[1], b[2])), Vector3(b[3], b[4], b[5]))
	for n: String in info.props:
		_put(top, bodies, n, info.props[n])
	_facades(top)
	for l: Array in info.lights:
		var s := SpotLight3D.new()
		s.position = Vector3(l[0], l[1], l[2])
		var to := Vector3(l[3], l[4], l[5]) - s.position
		s.basis = Basis.looking_at(to, Vector3.UP if absf(to.normalized().y) < 0.98 else Vector3.RIGHT)
		s.spot_range = l[6]
		s.spot_angle = l[7]
		s.light_energy = l[8]
		s.light_color = Color(l[9], l[10], l[11])
		s.spot_attenuation = 0.7
		s.light_specular = 0.3
		s.distance_fade_enabled = true
		s.distance_fade_begin = 220.0
		s.distance_fade_length = 60.0
		s.visible = false
		s.add_to_group(&"glovebox_map_light")
		top.add_child(s)
	return top

# Windows and shop fronts, row by row: [what, x, y, z, turned, how many, how far apart, floors, floor height, number, r, g, b]. The number
# decides which ones have a blind down or the light on, so it's the same for everybody.
func _facades(top: Node3D) -> void:
	var frames := {}
	var panes := {}
	for f: Array in info.get("facades", []):
		var turn := Basis(Vector3.UP, f[4])
		var at := Vector3(f[1], f[2], f[3])
		var tone := Color(f[10], f[11], f[12])
		for i in int(f[5]):
			for j in int(f[7]):
				var p := at + turn * Vector3((i - (int(f[5]) - 1) * 0.5) * float(f[6]), j * float(f[8]), 0.0)
				var h := absi(hash([int(f[9]), i, j]))
				var all: Dictionary = frames.get_or_add(f[0], {})
				var k := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
				(all.get_or_add(k, []) as Array).append([Transform3D(turn, p), tone])
				var glass: Dictionary = panes.get_or_add(f[0], {})
				(glass.get_or_add(k, []) as Array).append([Transform3D(turn, p), Color((h % 97) / 97.0, 1.0, 1.0, (h / 97 % 89) / 89.0)])
	for n: String in frames:
		_many(top, n, frames[n])
		_many(top, n + "_glass", panes[n])

static func _body(top: Node3D, all: Dictionary, surface: String) -> StaticBody3D:
	if not all.has(surface):
		var b := StaticBody3D.new()
		b.name = "Solid_" + surface
		b.collision_layer = Layers.WORLD
		b.collision_mask = 0
		b.set_meta(&"surface", surface if surface != "rubber" else "concrete")
		if surface == "rubber":
			b.physics_material_override = PhysicsMaterial.new()
			b.physics_material_override.bounce = 0.35
		top.add_child(b)
		all[surface] = b
	return all[surface]

static func _solid(b: StaticBody3D, at: Transform3D, size: Vector3) -> void:
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	c.transform = at
	b.add_child(c)

# The same thing many times: drawn together, a stretch of the map at a time.
func _put(top: Node3D, bodies: Dictionary, n: String, list: Array) -> void:
	var cells := {}
	var about: Dictionary = _about.get(n, {})
	for e: Array in list:
		var at := Transform3D(Basis(Vector3.UP, e[3]).scaled(Vector3.ONE * float(e[4])), Vector3(e[0], e[1], e[2]))
		var k := Vector2i(floori(at.origin.x / CELL), floori(at.origin.z / CELL))
		if not cells.has(k):
			cells[k] = []
		cells[k].append([at, Color(e[5], e[6], e[7]) if e.size() > 5 else Color.WHITE])
		for b: Array in about.get("boxes", []):
			_solid(_body(top, bodies, str(b[6])), at * Transform3D(Basis(), Vector3(b[0], b[1], b[2])), Vector3(b[3], b[4], b[5]) * float(e[4]))
	_many(top, n, cells)

func _many(top: Node3D, n: String, cells: Dictionary) -> void:
	var about: Dictionary = _about.get(n, {})
	for k: Vector2i in cells:
		var mid := Vector3.ZERO
		for c: Array in cells[k]:
			mid += (c[0] as Transform3D).origin / cells[k].size()
		for p: Array in _props.get(n, []):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = p[0]
			mm.instance_count = cells[k].size()
			for i in cells[k].size():
				var t: Transform3D = cells[k][i][0]
				t.origin -= mid
				mm.set_instance_transform(i, t)
				mm.set_instance_color(i, cells[k][i][1])
			var m := MultiMeshInstance3D.new()
			m.name = "%s_%s_%d_%d" % [n, p[1], k.x, k.y]
			m.multimesh = mm
			m.position = mid
			m.material_override = Look.of(p[1])
			m.visibility_range_end = float(about.get("far", 300.0)) + CELL * 0.7
			if about.get("flat", false):
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			top.add_child(m)
