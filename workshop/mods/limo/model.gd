extends RefCounted
# The limousine's own pieces: the long middle and everything in it. Read once, on a thread while the game starts.

const DIR := "res://glovebox/mods/limo/"
# What the outside is made of, in the game's own words, so that it gets the same paint, chrome and rust as the rest of the car.
const MADE_OF := { "p_paint": ["ladapaint", true], "p_black": ["darkmetal", false], "p_leather": ["leather", false], "p_chrome": ["metals", false] }

# The pictures on everything else: [file, how strong its color gets, how rough, how much like metal]. They're made for this car.
const LOOKS := { "cream": ["leather.jpg", 1.08, 0.62, 0.0], "piping": ["leather.jpg", 1.2, 0.6, 0.0], "inner": ["metal.jpg", 1.15, 0.5, 0.2], "plush": ["carpet.jpg", 1.15, 1.0, 0.0], "curtain": ["cloth.jpg", 1.1, 0.95, 0.0],
	"brass": ["metal.jpg", 1.1, 0.34, 0.75], "steel": ["metal.jpg", 1.1, 0.34, 0.8], "dark": ["metal.jpg", 1.3, 0.6, 0.1] }

static var moves := {}       # what opens: { its name: { type, axis, open } }
static var _root: Node3D
static var _task := -1

static func start() -> void:
	if _root == null and _task < 0:
		_task = WorkerThreadPool.add_task(_read, false, "Limousine model")

static func root() -> Node3D:
	if _root == null:
		start()
	if _task >= 0:
		while not WorkerThreadPool.is_task_completed(_task):
			RenderingServer.force_sync()      # it needs answers from the graphics, and those come from this thread
			OS.delay_msec(1)
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	return _root

static func _read() -> void:
	var mv: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "limo.json"))
	moves = mv if mv is Dictionary else {}
	var pictures := {}
	for f: String in ["leather.jpg", "carpet.jpg", "cloth.jpg", "metal.jpg", "leather_n.png"]:
		var im := Image.new()
		var b := FileAccess.get_file_as_bytes(DIR + f)
		if (im.load_png_from_buffer(b) if f.ends_with(".png") else im.load_jpg_from_buffer(b)) == OK:
			im.generate_mipmaps(f.ends_with("_n.png"))
			pictures[f] = ImageTexture.create_from_image(im)
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "limo.glb"), "", st) != OK:
		push_warning("[Limousine] The model can't be read.")
		return
	var got := doc.generate_scene(st) as Node3D
	var seen := {}
	for m: MeshInstance3D in got.find_children("*", "MeshInstance3D", true, false):
		m.mesh = _ready_for_bumps(m.mesh)
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or seen.has(mat):
				continue
			seen[mat] = true
			mat.resource_name = mat.resource_name.trim_prefix("d_")
			if LOOKS.has(mat.resource_name):
				var l: Array = LOOKS[mat.resource_name]
				mat.albedo_texture = pictures.get(l[0])
				mat.albedo_color = Color(mat.albedo_color.r * float(l[1]), mat.albedo_color.g * float(l[1]), mat.albedo_color.b * float(l[1]))
				mat.roughness = l[2]
				mat.metallic = l[3]
				if l[0] == "leather.jpg" and pictures.has("leather_n.png"):
					mat.normal_enabled = true
					mat.normal_texture = pictures["leather_n.png"]
					mat.normal_scale = 0.7
			match mat.resource_name:
				"wood":
					var im := Image.load_from_file(DIR + "wood.jpg")
					if im:
						im.generate_mipmaps()
						mat.albedo_texture = ImageTexture.create_from_image(im)
						mat.albedo_color = Color(1.25, 1.1, 1.0)
						mat.uv1_scale = Vector3(1.6, 1.6, 1.0)
					mat.clearcoat_enabled = true
					mat.clearcoat = 0.5
				"plush":
					mat.rim_enabled = true
					mat.rim = 0.5
					mat.rim_tint = 0.8
				"crystal", "pane", "ice":
					mat.cull_mode = BaseMaterial3D.CULL_DISABLED if mat.resource_name != "ice" else BaseMaterial3D.CULL_BACK
				_:
					mat.cull_mode = BaseMaterial3D.CULL_BACK
	_root = got

# Leather has a grain that catches the light. For that the shape has to know which way is up on it.
static func _ready_for_bumps(mesh: Mesh) -> Mesh:
	var any := false
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		any = any or mat != null and mat.resource_name.trim_prefix("d_") in ["cream", "piping"]
	if not any:
		return mesh
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		if mat != null and mat.resource_name.trim_prefix("d_") in ["cream", "piping"]:
			var t := SurfaceTool.new()
			t.create_from(mesh, s)
			t.generate_tangents()
			t.commit(out)
		else:
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(s))
		out.surface_set_material(out.get_surface_count() - 1, mat)
	return out

# A copy of one piece. Its place is where it belongs in the car.
static func piece(n: String) -> MeshInstance3D:
	var r := root()
	var p := r.get_node_or_null(NodePath(n)) as MeshInstance3D if r else null
	if p == null:
		return null
	var c := p.duplicate() as MeshInstance3D
	var mat := c.mesh.surface_get_material(0)
	var of: Array = MADE_OF.get(mat.resource_name if mat else "", []) if c.mesh.get_surface_count() == 1 else []
	if of.is_empty():
		c.set_meta(&"tld_no_wear", true)
	else:
		c.set_meta(&"tld_cond", ["limo/" + n, of[0], of[1], []])
	return c
