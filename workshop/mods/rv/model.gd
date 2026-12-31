extends RefCounted
# The RV's own 3D model. It's read once, on a thread while the game starts, and every RV shares it.

const DIR := "res://glovebox/mods/rv/"
const FINE := ["paint_cream", "paint_cream_house", "wood_panel", "wood_dark", "fabric_plaid", "curtain", "lino_floor", "carpet_orange", "roof_white"]

static var _root: Node3D
static var _task := -1
static var moves: Dictionary = {}

static func start() -> void:
	if _root == null and _task < 0:
		_task = WorkerThreadPool.add_task(_read, false, "RV model")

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
	moves = JSON.parse_string(FileAccess.get_file_as_string(DIR + "rv.json"))
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	st.handle_binary_image = GLTFState.HANDLE_BINARY_EMBED_AS_UNCOMPRESSED
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "rv.glb"), "", st) != OK:
		push_warning("[RV] The model can't be read.")
		return
	var got := doc.generate_scene(st) as Node3D
	var seen := {}
	for m: MeshInstance3D in got.find_children("*", "MeshInstance3D", true, false):
		m.name = str(m.name).replace("_001", "")
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
			if mat and not seen.has(mat):
				seen[mat] = true
				_finish(mat)
	_root = got

static func _finish(m: BaseMaterial3D) -> void:
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC if m.resource_name in FINE else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var t := m.albedo_texture as ImageTexture
	if t:
		var im := t.get_image()
		if not im.has_mipmaps():
			im.generate_mipmaps()
			m.albedo_texture = ImageTexture.create_from_image(im)
	if m.resource_name.begins_with("glass"):
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.metallic = 0.0

# A copy of one piece. Its place is where it belongs in the RV.
static func piece(n: String) -> MeshInstance3D:
	var r := root()
	var p := r.get_node_or_null(NodePath(n)) as MeshInstance3D if r else null
	if p == null:
		return null
	var c := p.duplicate() as MeshInstance3D
	c.set_meta(&"tld_no_wear", true)
	return c
