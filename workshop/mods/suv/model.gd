extends RefCounted
# The SUV's own pieces. Read once, on a thread while the game starts. The gauges, the steering wheel and the wheels
# are the RV's.

const DIR := "res://glovebox/mods/suv/"
const RV := preload("res://glovebox/mods/rv/model.gd")
# In the game's own words, so that it takes the game's paint, chrome and rust.
const MADE_OF := { "p_paint": ["car07paint", true], "p_chrome": ["metals", false], "p_dark": ["darkmetal", false], "p_steel": ["metals2", false],
	"p_trim": ["darkmetal", false], "p_rubber": ["darkmetal", false], "p_belly": ["darkmetal", false], "wood": ["wood", false],
	"grey": ["coloredleather", false], "dkgrey": ["leather", false], "cloth": ["huzat03", false], "liner": ["karpit", false], "carpet": ["tarbanckarpit", false] }
const GAME := { "p_amber": "res://assets/shared/materials/index.tres", "p_white": "res://assets/shared/materials/lamp_off.tres" }

static var _root: Node3D
static var _task := -1

static func start() -> void:
	RV.start()
	if _root == null and _task < 0:
		_task = WorkerThreadPool.add_task(_read, false, "SUV model")

static func root() -> Node3D:
	if _root == null:
		start()
	if _task >= 0:
		while not WorkerThreadPool.is_task_completed(_task):
			RenderingServer.force_sync()      # it needs answers from the graphics, and those come from this thread
			OS.delay_msec(1)
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_dress()
	return _root

static func _read() -> void:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "suv.glb"), "", st) != OK:
		push_warning("[SUV] The model can't be read.")
		return
	_root = doc.generate_scene(st) as Node3D

static func _dress() -> void:
	if _root == null:
		return
	for m: MeshInstance3D in _root.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
			if mat:
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED if mat.resource_name in ["p_glass", "mirror"] else BaseMaterial3D.CULL_BACK

static func material(n: String) -> Material:
	for m: MeshInstance3D in root().find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count():
			if m.mesh.surface_get_material(s) and m.mesh.surface_get_material(s).resource_name == n:
				return m.mesh.surface_get_material(s)
	return null

# Copies of one piece, one for everything it's made of. Their place is where they belong in the car.
static func pieces(n: String) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var r := root()
	var p := r.find_child(n, true, false) as MeshInstance3D if r else null
	if p == null:
		return out
	var at := p.transform
	var up := p.get_parent()
	while up and up != r:
		at = (up as Node3D).transform * at
		up = up.get_parent()
	if not p.has_meta(&"split"):
		var list: Array = []
		for s in p.mesh.get_surface_count():
			var a := ArrayMesh.new()
			a.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, p.mesh.surface_get_arrays(s))
			a.surface_set_material(0, p.mesh.surface_get_material(s))
			list.append(a)
		p.set_meta(&"split", list)
	var i := 0
	for a: ArrayMesh in p.get_meta(&"split"):
		var m := MeshInstance3D.new()
		m.mesh = a
		m.transform = at
		var mat := a.surface_get_material(0)
		var what := mat.resource_name if mat else ""
		m.name = n if i == 0 else "%s_%s" % [n, what.trim_prefix("p_")]
		var of: Array = MADE_OF.get(what, [])
		if GAME.has(what) and ResourceLoader.exists(GAME[what]):
			m.material_override = load(GAME[what])
		if of.is_empty():
			m.set_meta(&"tld_no_wear", true)
		else:
			m.set_meta(&"tld_cond", ["suv/%s %s" % [n, what], of[0], of[1], []])
		out.append(m)
		i += 1
	return out
