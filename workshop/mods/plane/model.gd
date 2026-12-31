extends RefCounted
# The plane's 3D model, outside and inside. It's read once, on a thread while the game starts, and every plane shares it.

const DIR := "res://glovebox/mods/plane/"
const FILES := ["plane.glb"]
# What each piece is made of, in the game's own words, so that it gets the game's paint, chrome and rust.
const MADE_OF := { "paint": ["car07paint", true], "band": ["car10paint", true], "low": ["car11paint", true], "lining": ["karpit", false], "dark": ["darkmetal", false],
	"rubber": ["darkmetal", false], "chrome": ["metals", false], "metal": ["metals2", false], "seat": ["coloredleather", true], "wood": ["wood", false], "tyre": ["gumi", false] }
# What gets old together. Everything else outside goes with the body, and every door goes on its own.
const ALIKE := { "BodyMetal": "Metal", "Floor": "Floor", "Walls": "Cabin", "Dash": "Dash", "DashTrim": "Dash", "Yoke_L": "Sticks", "Yoke_R": "Sticks", "Wings": "Wings", "Aileron_L": "Wings", "Aileron_R": "Wings",
	"Fin": "Tail", "Rudder": "Tail", "Stabiliser": "Tail", "Elevator": "Tail", "Patches": "Metal", "Prop": "Metal", "Tyre_FL": "Tyres", "Tyre_FR": "Tyres", "Tyre_RR": "Tyres", "Rim_FL": "Rims", "Rim_FR": "Rims", "Rim_RR": "Rims" }
const INSIDE := ["Floor", "Walls", "Dash", "DashTrim", "Gauges", "Lamp_Warn", "Lamp_Dome", "Throttle", "Yoke_L", "Yoke_R", "Seat_1", "Seat_2", "Switch_Gyro", "Switch_Cabin", "Pedal_L1", "Pedal_L2", "Pedal_R1", "Pedal_R2"]
const INSIDE_FAR := 70.0     # metres. From further off nobody sees the cabin

static var _root: Node3D
static var _task := -1

static func start() -> void:
	if _root == null and _task < 0:
		_task = WorkerThreadPool.add_task(_read, false, "Plane model")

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
	var all := Node3D.new()
	all.name = "Pieces"
	for f: String in FILES:
		var got: Node3D = null
		if FileAccess.file_exists(DIR + f):
			var doc := GLTFDocument.new()
			var st := GLTFState.new()
			if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + f), "", st) == OK:
				got = doc.generate_scene(st) as Node3D
		if got == null:
			push_warning("[Plane] No " + f)
			continue
		for c in got.get_children():
			if str(c.name) in INSIDE or str(c.name).begins_with("Needle_"):
				for m: Node in [c] + c.find_children("*", "MeshInstance3D", true, false):
					m.set_meta(&"inside", true)
			got.remove_child(c)
			c.owner = null
			for d in c.find_children("*", "", true, false):
				d.owner = null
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
	_root = all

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
static func piece(n: String) -> Node3D:
	var r := root()
	var p := r.get_node_or_null(NodePath(n)) as Node3D if r else null
	if p == null:
		return null
	var c := p.duplicate() as Node3D
	for m: Node in [c] + c.find_children("*", "MeshInstance3D", true, false):
		if m is MeshInstance3D:
			_mark(m as MeshInstance3D)
	return c

static func names() -> PackedStringArray:
	var out := PackedStringArray()
	for c in root().get_children():
		out.append(str(c.name))
	return out

static func _mark(m: MeshInstance3D) -> void:
	var of: Array = MADE_OF.get(_what(m.mesh, 0) if m.mesh and m.mesh.get_surface_count() > 0 else "", [])
	if of.is_empty():
		m.set_meta(&"tld_no_wear", true)
	else:
		m.set_meta(&"tld_cond", ["plane/" + str(m.name), of[0], of[1], []])
	var top: Node = m
	while top.get_parent() is MeshInstance3D:
		top = top.get_parent()
	var n := str(top.name)
	if ALIKE.has(n) or n.begins_with("Seat_"):
		m.set_meta(&"wear_part", ALIKE.get(n, n))
	if m.has_meta(&"inside"):
		m.visibility_range_end = INSIDE_FAR
