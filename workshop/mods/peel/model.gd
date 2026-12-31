extends RefCounted
# The Peel's 3D model. It's read once, on a thread while the game starts, and every Peel shares it.

const DIR := "res://glovebox/mods/peel/"
# What each piece is made of, in the game's own words, so that it gets the game's paint, chrome and rust.
const MADE_OF := { "paint": ["car07paint", true], "lining": ["karpit", false], "dark": ["darkmetal", false], "chrome": ["metals", false],
	"seat": ["coloredleather", true], "rim": ["metals2", false], "tyre": ["gumi", false] }

static var _root: Node3D
static var _task := -1

static func start() -> void:
	if _root == null and _task < 0:
		_task = WorkerThreadPool.add_task(_read, false, "Peel model")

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
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "peel.glb"), "", st) != OK:
		push_warning("[Peel] The model can't be read.")
		return
	var got := doc.generate_scene(st) as Node3D
	var seen := {}
	for m: MeshInstance3D in got.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
			if mat and not seen.has(mat):
				seen[mat] = true
				if mat.resource_name == "p_glass":
					mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				elif mat.resource_name == "p_face":
					var im := Image.load_from_file(DIR + "dial.png")
					if im:
						im.generate_mipmaps()
						mat.albedo_texture = ImageTexture.create_from_image(im)
						mat.albedo_color = Color.WHITE
	_root = got

# A copy of one piece. Its place is where it belongs in the car.
static func piece(n: String) -> MeshInstance3D:
	var r := root()
	var p := r.get_node_or_null(NodePath(n)) as MeshInstance3D if r else null
	if p == null:
		return null
	var c := p.duplicate() as MeshInstance3D
	var mat := c.mesh.surface_get_material(0)
	var of: Array = MADE_OF.get(mat.resource_name.trim_prefix("p_") if mat else "", [])
	if of.is_empty():
		c.set_meta(&"tld_no_wear", true)
	else:
		c.set_meta(&"tld_cond", ["peel/" + n, of[0], of[1], []])
	return c
