extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# The place for a spoiler: the back edge of the trunk lid, or of the roof on cars that end there. It's found on the car's own model,
# so it's right on every car. The game treats the spoiler like any other part: it comes off again, it's saved, everyone sees it.

const TYPE := "glovebox_spoiler"
const SELF := "res://glovebox/mods/spoilers/place.gd"
const DIR := "res://glovebox/mods/spoilers/"
const KINDS := ["Lip", "Ducktail", "GT wing", "Double wing"]
const BARE := Color(0.045, 0.045, 0.05)        # as it comes, before any paint

static var _models := {}

var lid: Node3D              # the trunk lid it sits on, if it's on one
var home := Transform3D()
var fit := Vector3.ONE
var _known := false
var _again := 0.0
var _shown := Color.BLACK

static func data(kind: String) -> Dictionary:
	return { type = TYPE, title = "Spoiler", mass = 6.0, source = "maker:%s|make_spoiler:%s" % [SELF, kind], boxes = [[Vector3(1.3, 0.12, 0.2), Transform3D(Basis(), Vector3(0, 0.06, 0))]] }

static func put_on(car: Node) -> void:
	if car.has_node(^"GloveboxSpoiler"):
		return
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = "GloveboxSpoiler"
	m.part_type = TYPE
	m.title = "Spoiler"
	m.part_mass = 6.0
	m.vehicle = car
	m.position = Vector3(0, -50, 0)       # until it's needed
	m.add_box(Vector3(1.2, 0.2, 0.3), Vector3(0, 0.1, 0), false)
	car.add_child(m)
	(car.get("mounts") as Array).append(m)
	m.set_mounted(false)

func fits(type: String, _is_engine := false) -> bool:
	if type != TYPE:
		return false
	find_place()
	return _known

func set_mounted(on: bool) -> void:
	if on:
		find_place()
	super(on)
	set_process(on or _known)

func set_look(src: String) -> void:
	super(src)
	_shown = Color(-1, 0, 0)

func _process(_dt: float) -> void:
	# A car that just came back may not be all there yet when its spoiler goes on. Then it's tried again until it has its place.
	if mounted and not _known:
		_again -= _dt
		if _again <= 0.0:
			_again = 0.4
			find_place()
			if _known:
				_shown = Color(-1, 0, 0)
				var src := look_src
				set_look("")
				set_look(src)
		return
	if is_instance_valid(lid):
		if lid.get("mounted") == false:
			if mounted and vehicle.get("_remote") != true:
				vehicle.call("server_take_off", (vehicle.get("mounts") as Array).find(self), 1, null)
			return
		var at: Transform3D = lid.transform * (lid.get("base") as Transform3D).affine_inverse() * home
		if not transform.is_equal_approx(at):
			transform = at
			base = at          # you can put one on an open lid too
	if mounted and part_color != _shown:
		_shown = part_color
		tint(_look, part_color)

# ---------- where it goes ----------

func find_place() -> void:
	if _known:
		return
	var box: AABB = vehicle.get("_body_box")
	if box.size.z < 0.5:
		return
	var bare := false
	for o in vehicle.get("openings"):
		bare = bare or str(o.name).begins_with("Trunk") and o.get("mounted") == false
	var tris := _strip(box, 0.30, true)
	var from := box.end.z + 0.05
	var z := from
	var y := -INF
	var low := box.position.y + box.size.y * 0.42
	while z > from - 2.6:
		y = _top(tris, 0.30, z)[0]
		if y > low and _top(tris, 0.30, z - 0.12)[0] - y < 0.04 and _top(tris, 0.30, z - 0.06)[0] > -INF:
			break
		y = -INF
		z -= 0.04
	# Without its lid there's nothing to measure, unless the roof goes all the way to the back anyway.
	if y == -INF or bare and (y < box.position.y + box.size.y * 0.72 or z < from - 0.70):
		return
	_known = true
	var hit: Array = _top(tris, 0.30, z - 0.03)
	var on: Node = hit[1]
	while on and on != vehicle:
		if on is VehicleOpening:
			lid = on
			break
		on = on.get_parent()
	var ahead: float = _top(tris, 0.30, z - 0.17)[0]
	var tilt := atan2(ahead - y, 0.17) * 0.8 if ahead > -INF else 0.0
	var across := _strip(box, z - 0.05, false)
	var half := 0.4
	while half < 1.6 and _top(across, half + 0.05, z - 0.05)[0] > y - 0.075:
		half += 0.05
	fit = Vector3(clampf(half, 0.45, 1.5) / 0.68, 1, 1)
	var big := clampf(half / 0.68, 0.85, 1.35)
	fit.y = big
	fit.z = big
	home = Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(0, y - 0.002, z))
	base = home
	transform = home
	# The higher up it goes, the further you may be from it: nobody can hold a spoiler right at the edge of a tall roof.
	set_meta(&"reach_more", clampf(y - box.position.y - 0.95, 0.15, 1.7))
	set_process(true)
	_process(0.0)

# The triangles of the car's shell that a straight-down line in this strip can hit, in the car's own space.
func _strip(box: AABB, at: float, long: bool) -> Array:
	var out := []
	var inv := (vehicle as Node3D).global_transform.affine_inverse()
	for m: MeshInstance3D in vehicle.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.skin != null or not m.is_visible_in_tree():
			continue
		var p := m.get_parent()
		var skip := false
		var shut := Transform3D()
		while p and p != vehicle:
			skip = skip or p is VehicleMount and not p is VehicleOpening or p is VehicleCargo
			if p is VehicleOpening:
				# As if it was closed, however far open it is right now.
				shut = (p.get("base") as Transform3D) * (p as Node3D).transform.affine_inverse()
			p = p.get_parent()
		var xf := shut * inv * m.global_transform
		var b := xf * m.get_aabb()
		if skip or b.end.z < box.end.z - 2.8 or (b.position.x > at or b.end.x < at if long else b.position.z > at or b.end.z < at):
			continue
		var f := m.mesh.get_faces()
		for i in range(0, f.size() - 2, 3):
			var q := [xf * f[i], xf * f[i + 1], xf * f[i + 2]]
			var k := 0 if long else 2
			var lo: float = minf(q[0][k], minf(q[1][k], q[2][k]))
			var hi: float = maxf(q[0][k], maxf(q[1][k], q[2][k]))
			if lo <= at and hi >= at and (not long or maxf(q[0].z, maxf(q[1].z, q[2].z)) > box.end.z - 2.8):
				q.append(m)
				out.append(q)
	return out

static func _top(tris: Array, x: float, z: float) -> Array:
	var best := [-INF, null]
	for q: Array in tris:
		var a: Vector3 = q[0]
		var b: Vector3 = q[1]
		var c: Vector3 = q[2]
		var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
		if absf(d) < 1e-9:
			continue
		var u := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
		var v := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
		if u < -0.001 or v < -0.001 or u + v > 1.001:
			continue
		var y := a.y * u + b.y * v + c.y * (1.0 - u - v)
		if y > best[0]:
			best = [y, q[3]]
	return best

# ---------- the model ----------

static func model(kind: String) -> Mesh:
	if _models.is_empty():
		_models["none"] = null
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "spoilers.glb"), "", st) == OK:
			var made := doc.generate_scene(st)
			for m: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
				_models[str(m.name).replace("_", " ")] = m.mesh
			made.free()
	return _models.get(kind)

static func make_spoiler(into: Node3D, kind: String) -> void:
	var m := MeshInstance3D.new()
	m.name = "Spoiler"
	m.mesh = model(kind)
	m.visibility_range_end = 160.0
	m.set_meta(&"tld_no_wear", true)
	into.add_child(m)
	var on: Node = into
	for i in 3:
		on = on.get_parent() if on else null
		if on and "part_color" in on:
			if "fit" in on:
				m.scale = on.get("fit")
			tint(into, on.get("part_color"))
			return

static func tint(look: Node, c: Color) -> void:
	if not is_instance_valid(look):
		return
	for m: MeshInstance3D in look.find_children("Spoiler*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count() if m.mesh else 0:
			var was := m.mesh.surface_get_material(i) as BaseMaterial3D
			if was and was.resource_name == "Paint":
				var own := m.get_surface_override_material(i) as BaseMaterial3D
				if own == null:
					own = was.duplicate()
					m.set_surface_override_material(i, own)
				own.albedo_color = BARE if c == Color.WHITE else c
