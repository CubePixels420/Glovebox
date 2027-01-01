extends RefCounted
# The helicopter's 3D models, outside and inside. They're read once, on a thread while the game starts, and every helicopter shares them.
# Without the files there are plain boxes in their place.

const DIR := "res://glovebox/mods/heli/"
const FILES := ["heli.glb", "cabin.glb"]
# What each piece is made of, in the game's own words, so that it gets the game's paint, chrome and rust.
const MADE_OF := { "paint": ["car07paint", true], "band": ["car10paint", true], "low": ["car11paint", true], "lining": ["karpit", false], "dark": ["darkmetal", false],
	"rubber": ["darkmetal", false], "chrome": ["metals", false], "metal": ["metals2", false], "seat": ["coloredleather", true], "wood": ["wood", false] }
# What gets old together. Everything else outside goes with the body, and every door goes on its own.
const ALIKE := { "Skids": "Skids", "SkidsMetal": "Skids", "Gear": "Skids", "BodyMetal": "Metal", "Floor": "Floor", "Walls": "Cabin", "Ceiling": "Cabin", "Overhead": "Dash", "Lever_Brake": "Dash", "Dash": "Dash", "DashTrim": "Dash", "Belts": "Belts", "Bay": "Floor",
	"Cyclic_L": "Sticks", "Cyclic_R": "Sticks", "Collective_L": "Sticks" }
const SKIDS := "car06paint"
const INSIDE := ["Floor", "Walls", "Ceiling", "Belts", "Inside", "InsideDark", "InsideMetal"]      # of the other kinds, in whatever file they are
const INSIDE_FAR := 70.0     # metres. From further off nobody sees the cabin

static var _sets := {}       # folder: { files, borrow, root, task }

# Another kind of helicopter: its own files, and what it borrows from this one's cabin with the way that has to move.
static func add(dir: String, files: Array, borrow: Dictionary) -> void:
	if not _sets.has(dir):
		_sets[dir] = { files = files, borrow = borrow, root = null, task = -1 }

static func _set_of(dir: String) -> Dictionary:
	if not _sets.has(dir):
		_sets[dir] = { files = FILES, borrow = {}, root = null, task = -1 }
	return _sets[dir]

static func start(dir := DIR) -> void:
	var s := _set_of(dir)
	if s.root == null and int(s.task) < 0:
		s.task = WorkerThreadPool.add_task(_read.bind(dir), false, "Helicopter model")

static func root(dir := DIR) -> Node3D:
	var s := _set_of(dir)
	if s.root == null:
		start(dir)
	if int(s.task) >= 0:
		while not WorkerThreadPool.is_task_completed(int(s.task)):
			RenderingServer.force_sync()      # it needs answers from the graphics, and those come from this thread
			OS.delay_msec(1)
		WorkerThreadPool.wait_for_task_completion(int(s.task))
		s.task = -1
	return s.root

static func _file(path: String) -> Node3D:
	if not FileAccess.file_exists(path):
		return null
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	return doc.generate_scene(st) as Node3D if doc.append_from_buffer(FileAccess.get_file_as_bytes(path), "", st) == OK else null

static func _read(dir: String) -> void:
	var set_ := _set_of(dir)
	var borrow: Dictionary = set_.borrow
	var all := Node3D.new()
	all.name = "Pieces"
	var todo := []                  # [the file, is it all of the inside, only what's borrowed]
	for f: String in set_.files:
		todo.append([dir + f, f == "cabin.glb", false])
	if not borrow.is_empty():
		todo.append([DIR + "cabin.glb", true, true])
	for q: Array in todo:
		var got := _file(q[0])
		if got == null:
			push_warning("[Helicopter] No " + str(q[0]))
			if dir != DIR:
				continue
			got = _boxes(str(q[0]).ends_with("heli.glb"))
		for c in got.get_children():
			if q[2] and (not borrow.has(str(c.name)) or all.has_node(NodePath(str(c.name)))):
				continue
			if q[1] or c is Node3D and str(c.name) in INSIDE or str(c.name).begins_with("Seat_"):
				for m: Node in [c] + c.find_children("*", "MeshInstance3D", true, false):
					m.set_meta(&"inside", true)
			got.remove_child(c)
			c.owner = null
			for d in c.find_children("*", "", true, false):
				d.owner = null
			if q[2] and c is Node3D:
				(c as Node3D).transform = (borrow[str(c.name)] as Transform3D) * (c as Node3D).transform
			all.add_child(c)
		got.free()
	for m: MeshInstance3D in all.find_children("*", "MeshInstance3D", true, false):
		_part(m)
	var seen := {}
	for m: MeshInstance3D in all.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
			if mat and not seen.has(mat):
				seen[mat] = true
				if mat.resource_name.begins_with("p_glass"):
					mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				elif mat.resource_name.begins_with("p_face") and mat.albedo_texture == null and FileAccess.file_exists(DIR + "gauges.png"):
					var im := Image.load_from_file(DIR + "gauges.png")
					if im:
						im.generate_mipmaps()
						mat.albedo_texture = ImageTexture.create_from_image(im)
						mat.albedo_color = Color.WHITE
	set_.root = all

# The game paints and rusts whole pieces. So whatever is made of something else becomes a piece of its own. On a door it goes next to the
# first one, because the game takes away what hangs on a door's pieces. Elsewhere it hangs on it, and turns with it.
static func _part(m: MeshInstance3D) -> void:
	var n := m.mesh.get_surface_count()
	var order := range(n)
	order.sort_custom(func(a: int, b: int) -> bool: return _what(m.mesh, a) == "paint" and _what(m.mesh, b) != "paint" or a < b and _what(m.mesh, b) != "paint")
	var on_door := str(m.get_parent().name).begins_with("Door_")
	var all := m.mesh
	for k in n:
		var i: int = order[k]
		var st := SurfaceTool.new()
		st.create_from(all, i)
		st.generate_tangents()             # for the bumps in the rust and the leather
		var own := st.commit()
		own.surface_set_material(0, all.surface_get_material(i))
		if k == 0:
			m.mesh = own
			continue
		var r := MeshInstance3D.new()
		r.name = "%s_%s" % [m.name, _what(all, i)]
		r.mesh = own
		if on_door:
			r.transform = m.transform
			m.get_parent().add_child(r)
		else:
			m.add_child(r)

static func _what(mesh: Mesh, i: int) -> String:
	var mat := mesh.surface_get_material(i)
	return mat.resource_name.trim_prefix("p_") if mat else ""

# A copy of a piece with everything on it, or null. Its place is where it belongs.
static func piece(n: String, dir := DIR) -> Node3D:
	var r := root(dir)
	var p := r.get_node_or_null(NodePath(n)) as Node3D if r else null
	if p == null:
		return null
	var c := p.duplicate() as Node3D
	for m: Node in [c] + c.find_children("*", "MeshInstance3D", true, false):
		if m is MeshInstance3D:
			_mark(m as MeshInstance3D, dir)
	return c

static func names(dir := DIR) -> PackedStringArray:
	var out := PackedStringArray()
	for c in root(dir).get_children():
		out.append(str(c.name))
	return out

static func _mark(m: MeshInstance3D, dir: String) -> void:
	var mine := "heli/" if dir == DIR else dir.trim_suffix("/").get_file() + "/"
	var of: Array = MADE_OF.get(_what(m.mesh, 0) if m.mesh and m.mesh.get_surface_count() > 0 else "", [])
	if of.is_empty():
		m.set_meta(&"tld_no_wear", true)
	else:
		m.set_meta(&"tld_cond", [mine + str(m.name), of[0], of[1], []])
	var top: Node = m
	while top.get_parent() is MeshInstance3D:
		top = top.get_parent()
	var n := str(top.name)
	if n in ["Skids", "Gear"] and of and of[1]:
		m.set_meta(&"tld_cond", [mine + "Skids", SKIDS, true, []])      # the same paint by another name, so it can have a colour of its own
	if ALIKE.has(n) or n.begins_with("Seat_"):
		m.set_meta(&"wear_part", ALIKE.get(n, n))
	if m.has_meta(&"inside"):
		m.visibility_range_end = INSIDE_FAR

# ---------- in place of the files ----------

static func _boxes(out: bool) -> Node3D:
	var r := Node3D.new()
	var list := []
	if out:
		list = [["Body", "p_paint", Vector3(0, 0.57, -1.6), Vector3(1.8, 0.18, 3.4)], ["Body2", "p_paint", Vector3(0, 2.3, 0.4), Vector3(1.1, 0.5, 2.6)], ["Body3", "p_paint", Vector3(0, 1.8, 4.1), Vector3(0.4, 0.4, 5.0)], ["BodyDark", "p_dark", Vector3(0, 1.3, 0.6), Vector3(1.6, 1.3, 1.4)],
			["BodyMetal", "p_metal", Vector3(0, 2.8, 0), Vector3(0.12, 0.5, 0.12)], ["Skids", "p_dark", Vector3(-1.05, 0.04, -0.35), Vector3(0.09, 0.08, 3.5)], ["Skids2", "p_dark", Vector3(1.05, 0.04, -0.35), Vector3(0.09, 0.08, 3.5)],
			["Lamp_Front", "p_lamp", Vector3(0, 0.6, -3.3), Vector3(0.3, 0.12, 0.06)], ["Lamp_Left", "p_red", Vector3(-1.15, 1.9, 5.2), Vector3(0.06, 0.06, 0.1)], ["Lamp_Right", "p_green", Vector3(1.15, 1.9, 5.2), Vector3(0.06, 0.06, 0.1)], ["Lamp_Beacon", "p_red", Vector3(0, 2.6, 1.4), Vector3(0.1, 0.1, 0.1)],
			["Window_Front_L", "p_glass", Vector3(-0.42, 1.4, -2.9), Vector3(0.8, 0.9, 0.03)], ["Window_Front_R", "p_glass", Vector3(0.42, 1.4, -2.9), Vector3(0.8, 0.9, 0.03)]]
		for d: Array in [["FL", -0.9, -2.35, 1.1], ["FR", 0.9, -2.35, 1.1], ["RL", -0.9, -1.25, 1.0], ["RR", 0.9, -1.25, 1.0]]:
			var n := Node3D.new()
			n.name = "Door_" + str(d[0])
			n.position = Vector3(d[1], 0, d[2])
			r.add_child(n)
			n.add_child(_box("DoorSkin_" + str(d[0]), "p_paint", Vector3(0, 1.0, d[3] * 0.5), Vector3(0.05, 0.74, d[3])))
			n.add_child(_box("Window_" + str(d[0]), "p_glass", Vector3(0, 1.68, d[3] * 0.5), Vector3(0.02, 0.6, d[3] * 0.85)))
		var a := Node3D.new()
		a.name = "Rotor"
		a.position = Vector3(0, 3.05, 0)
		r.add_child(a)
		a.add_child(_box("RotorHub", "p_metal", Vector3.ZERO, Vector3(0.4, 0.12, 0.4)))
		for i in 3:
			var b := _box("Blade_%d" % (i + 1), "p_dark", Vector3.ZERO, Vector3(5.1, 0.03, 0.3), Vector3(2.65, 0, 0))
			b.basis = Basis(Vector3.UP, TAU * i / 3.0)
			a.add_child(b)
		var t := Node3D.new()
		t.name = "TailRotor"
		t.position = Vector3(0.36, 2.1, 6.3)
		r.add_child(t)
		for i in 2:
			var b := _box("TailBlade_%d" % (i + 1), "p_dark", Vector3.ZERO, Vector3(0.02, 0.9, 0.12), Vector3(0, 0.46, 0))
			b.basis = Basis(Vector3.RIGHT, PI * i)
			t.add_child(b)
	else:
		list = [["Floor", "p_dark", Vector3(0, 0.65, -1.4), Vector3(1.7, 0.02, 2.5)], ["Dash", "p_dark", Vector3(0, 1.1, -2.6), Vector3(1.1, 0.5, 0.3)]]
		for i in 5:
			var at: Vector3 = [Vector3(-0.42, 1.02, -1.62), Vector3(0.42, 1.02, -1.62), Vector3(-0.55, 1.02, -0.62), Vector3(0, 1.02, -0.62), Vector3(0.55, 1.02, -0.62)][i]
			var s := _box("Seat_%d" % (i + 1), "p_seat", Vector3.ZERO, Vector3(0.44, 0.1, 0.46), Vector3(0, -0.12, 0))
			s.position = at
			r.add_child(s)
		for q: Array in [["Cyclic_L", Vector3(-0.42, 0.67, -2.05), Vector3(0.04, 0.6, 0.04), Vector3(0, 0.3, 0)], ["Collective_L", Vector3(-0.72, 0.8, -1.5), Vector3(0.04, 0.04, 0.5), Vector3(0, 0, -0.25)]]:
			var s := _box(q[0], "p_dark", Vector3.ZERO, q[2], q[3])
			s.position = q[1]
			r.add_child(s)
	for e: Array in list:
		r.add_child(_box(e[0], e[1], e[2], e[3]))
	return r

static func _box(n: String, mat: String, at: Vector3, size: Vector3, off := Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	var arr := b.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in v.size():
		v[i] += at + off
	arr[Mesh.ARRAY_VERTEX] = v
	var solid := ArrayMesh.new()
	solid.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var m := StandardMaterial3D.new()
	m.resource_name = mat
	m.albedo_color = Color(0.6, 0.75, 0.85, 0.25) if mat == "p_glass" else Color(0.08, 0.16, 0.5) if mat == "p_paint" else Color(0.25, 0.25, 0.26)
	solid.surface_set_material(0, m)
	var out := MeshInstance3D.new()
	out.name = n
	out.mesh = solid
	return out
