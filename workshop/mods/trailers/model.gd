extends RefCounted
# The trailers' own pieces. Read once, on a thread while the game starts. The camper is made of the same things as the RV, so it takes
# the RV's materials.

const DIR := "res://glovebox/mods/trailers/"
static var _tyres: GDScript
const RV := preload("res://glovebox/mods/rv/model.gd")
# In the game's own words, so that it takes the game's paint, chrome and rust.
const MADE_OF := { "p_paint": ["metals2", false], "p_edge": ["darkmetal", false], "p_steel": ["metals2", false], "p_dark": ["darkmetal", false], "p_alu": ["metals2", false], "p_chrome": ["metals", false], "p_tyre": ["gumi", false] }

static var moves := {}       # what opens in the camper: { its name: { type, axis, open } }
static var _root: Node3D
static var _task := -1

static func start() -> void:
	RV.start()
	if _root == null and _task < 0:
		_task = WorkerThreadPool.add_task(_read, false, "Trailers model")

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
	var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "camper.json"))
	moves = m if m is Dictionary else {}
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "trailers.glb"), "", st) != OK:
		push_warning("[Trailers] The model can't be read.")
		return
	_root = doc.generate_scene(st) as Node3D

static func _dress() -> void:
	if _root == null:
		return
	var theirs := {}
	for m: MeshInstance3D in RV.root().find_children("*", "MeshInstance3D", true, false) if RV.root() else []:
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s)
			if mat:
				theirs[mat.resource_name] = mat
	for m: MeshInstance3D in _root.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
			if mat == null:
				continue
			if mat.resource_name.begins_with("rv_") and theirs.has(mat.resource_name.trim_prefix("rv_")):
				m.mesh.surface_set_material(s, theirs[mat.resource_name.trim_prefix("rv_")])
			elif mat.resource_name == "p_plank" and theirs.has("wood_light") and mat.albedo_texture == null:
				var w := theirs["wood_light"] as BaseMaterial3D
				mat.albedo_texture = w.albedo_texture
				mat.albedo_color = Color(0.72, 0.66, 0.58)
				mat.texture_filter = w.texture_filter
				mat.cull_mode = BaseMaterial3D.CULL_BACK
			elif mat.resource_name == "p_plate":
				_plate(mat)
			elif not mat.resource_name.begins_with("rv_"):
				mat.cull_mode = BaseMaterial3D.CULL_BACK

# Tread plate.
static func _plate(mat: BaseMaterial3D) -> void:
	if mat.albedo_texture:
		return
	mat.albedo_color = Color.WHITE
	mat.albedo_texture = _picture("plate.jpg")
	mat.normal_enabled = true
	mat.normal_texture = _picture("plate_n.png")
	mat.normal_scale = 1.0
	mat.roughness = 1.0
	mat.roughness_texture = _picture("plate_r.jpg")
	mat.metallic = 0.55
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

static func _picture(n: String) -> Texture2D:
	var i := Image.new()
	var b := FileAccess.get_file_as_bytes(DIR + n)
	if (i.load_png_from_buffer(b) if n.ends_with(".png") else i.load_jpg_from_buffer(b)) != OK:
		return null
	i.generate_mipmaps(n == "plate_n.png")
	return ImageTexture.create_from_image(i)

# A copy of one piece in one. Its place is its hinge.
static func whole(n: String) -> MeshInstance3D:
	var r := root()
	var p := r.find_child(n, true, false) as MeshInstance3D if r else null
	if p == null:
		return null
	var c := MeshInstance3D.new()
	c.name = n
	c.mesh = p.mesh
	c.transform = p.transform
	c.set_meta(&"tld_no_wear", true)
	return c

# The game's own metal and rubber for a piece that goes on later than the rest. like: what it goes on, whose metal it then matches.
static func wear(m: MeshInstance3D, like: Dictionary) -> void:
	if not m.has_meta(&"tld_cond"):
		return
	var tip: String = m.get_meta(&"tld_cond")[1]
	var mat: Material = like.get(tip)
	if mat == null:
		_tyres = load("res://addons/tld_items/tld_tyres.gd")
		mat = _tyres.call("material", tip, 2) as Material
	if mat and m.get_surface_override_material(0) != mat:
		m.set_surface_override_material(0, mat)

# What a trailer is made of now: { kind: material }
static func metals(car: Node) -> Dictionary:
	var out := {}
	var body := car.get_node_or_null(^"Body") if car else null
	for c in body.get_children() if body else []:
		if c is MeshInstance3D and c.has_meta(&"tld_cond"):
			var t: String = c.get_meta(&"tld_cond")[1]
			if not out.has(t) and c.get_surface_override_material(0):
				out[t] = c.get_surface_override_material(0)
	return out

# Copies of one piece, one for everything it's made of. Their place is where they belong on the trailer.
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
			var of_ := p.mesh.surface_get_material(s)
			if of_ and of_.resource_name == "p_plate":      # what's pressed into it needs to know which way is up
				var t := SurfaceTool.new()
				t.create_from(a, 0)
				t.generate_tangents()
				a = t.commit()
			a.surface_set_material(0, of_)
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
		if of.is_empty():
			m.set_meta(&"tld_no_wear", true)
		else:
			m.set_meta(&"tld_cond", ["trailers/%s %s" % [n, what], of[0], of[1], []])
		out.append(m)
		i += 1
	return out
