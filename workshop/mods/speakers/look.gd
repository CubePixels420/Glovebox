extends RefCounted
# The flat box and the speaker out of their files.

const DIR := "res://glovebox/mods/speakers/"
const HOLES := [Vector3(-0.158, 0.150, 0.0656), Vector3(0.158, 0.150, 0.0656)]        # where the two speakers sit in the box

static var _parts := {}

static func add(to: Node3D, n: String) -> MeshInstance3D:
	if _parts.is_empty():
		_parts["none"] = null
		for f: String in ["spkbox.glb", "spk.glb"]:
			var doc := GLTFDocument.new()
			var st := GLTFState.new()
			if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + f), "", st) != OK:
				continue
			var made := doc.generate_scene(st)
			for m: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
				_parts[str(m.name)] = m.mesh
			made.free()
	var m := MeshInstance3D.new()
	m.name = n
	m.mesh = _parts.get(n)
	m.visibility_range_end = 90.0
	m.set_meta(&"tld_no_wear", true)
	to.add_child(m)
	return m
