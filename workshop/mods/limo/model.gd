extends RefCounted
# The limousine's own pieces: the long middle and everything in it. Read once, on a thread while the game starts.

const DIR := "res://glovebox/mods/limo/"
# What the outside is made of, in the game's own words, so that it gets the same paint, chrome and rust as the rest of the car.
const MADE_OF := { "p_paint": ["ladapaint", true], "p_black": ["darkmetal", false], "p_leather": ["leather", false], "p_chrome": ["metals", false] }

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
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "limo.glb"), "", st) != OK:
		push_warning("[Limousine] The model can't be read.")
		return
	var got := doc.generate_scene(st) as Node3D
	var seen := {}
	for m: MeshInstance3D in got.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null or seen.has(mat):
				continue
			seen[mat] = true
			mat.resource_name = mat.resource_name.trim_prefix("d_")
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
