extends RefCounted
# The ECU itself: an open cast box with the board in it.

const DIR := "res://glovebox/mods/ecu/"
# The box and the plug are made of what the game's own engines are made of, so they get dirty and rusty like those.
const MADE_OF := { "e_case": ["metals2", false], "e_black": ["darkmetal", false] }

static var _parts: Array = []      # [mesh, what it's made of, whether it's one of the small things]

static func _read() -> void:
	_parts.append(null)
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "ecu.glb"), "", st) != OK:
		push_warning("[ECU] The model can't be read.")
		return
	var got := doc.generate_scene(st)
	for m: MeshInstance3D in got.find_children("*", "MeshInstance3D", true, false):
		var rest := ArrayMesh.new()
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_BACK
			var pic: String = { "e_board": "board.jpg", "p_face": "label.jpg" }.get(mat.resource_name, "")
			if pic != "":
				var im := Image.new()
				if im.load_jpg_from_buffer(FileAccess.get_file_as_bytes(DIR + pic)) == OK:
					im.generate_mipmaps()
					mat.albedo_texture = ImageTexture.create_from_image(im)
					mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			var to := rest
			if MADE_OF.has(mat.resource_name):
				to = ArrayMesh.new()
				_parts.append([to, mat.resource_name, false])
			to.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, m.mesh.surface_get_arrays(s))
			to.surface_set_material(to.get_surface_count() - 1, mat)
		if rest.get_surface_count() > 0:
			_parts.append([rest, "", str(m.name) == "Small"])
	got.free()

static func add(to: Node3D) -> void:
	if _parts.is_empty():
		_read()
	for i in range(1, _parts.size()):
		var p: Array = _parts[i]
		var m := MeshInstance3D.new()
		m.name = "Ecu%d" % i
		m.mesh = p[0]
		m.visibility_range_end = 7.0 if p[2] else 60.0
		if p[2]:
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if MADE_OF.has(p[1]):
			m.set_meta(&"tld_cond", ["ecu/" + str(p[1]), MADE_OF[p[1]][0], MADE_OF[p[1]][1], []])
		else:
			m.set_meta(&"tld_no_wear", true)
		to.add_child(m)
