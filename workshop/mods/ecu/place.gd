extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# The place for the ECU: somewhere flat in the engine bay. For the game it's a part like any other: it comes off, it's saved, everyone sees it.
# What it's tuned to is written in the part, so it goes with it into another car.

const TYPE := "gbx_ecu"      # not "glovebox": the game would give it a door
const SELF := "res://glovebox/mods/ecu/place.gd"
const Look := preload("look.gd")
const SMALL := 0.8      # the model is a bit big for the small cars
const SIZE := Vector3(0.235, 0.047, 0.238) * SMALL
const MID := Vector3(0.0, 0.023, 0.0235) * SMALL
const CELL := 0.02

# Looked up once in every car of the game with the search below, so nobody waits for it: [where, which way the plug points, which way is up]
const KNOWN := {
	"bus01_full": [Vector3(-0.570, -0.016, -4.033), Vector3(0, 0, 1), Vector3(0.000, 1.000, 0.000)],
	"bus02_full": [Vector3(-0.024, 0.802, -2.380), Vector3(1, 0, 0), Vector3(0.000, 1.000, 0.000)],
	"bus03_full": [Vector3(-0.570, -0.013, 0.347), Vector3(0, 0, 1), Vector3(0.000, 1.000, 0.000)],
	"car02_full": [Vector3(0.562, 0.152, -1.349), Vector3(-1, 0, 0), Vector3(-0.027, 0.933, 0.360)],
	"car02k_full": [Vector3(0.562, 0.158, -1.349), Vector3(-1, 0, 0), Vector3(-0.011, 0.926, 0.378)],
	"car03_full": [Vector3(-0.515, 0.174, -1.033), Vector3(1, 0, 0), Vector3(0.101, 0.994, -0.049)],
	"car03kfull": [Vector3(-0.515, 0.174, -1.033), Vector3(1, 0, 0), Vector3(0.101, 0.994, -0.049)],
	"car04_full": [Vector3(0.367, 0.069, -1.225), Vector3(-1, 0, 0), Vector3(-0.007, -0.087, -0.996)],
	"car05_full": [Vector3(0.584, 0.158, -1.469), Vector3(-1, 0, 0), Vector3(-0.045, 0.998, 0.043)],
	"car06_full": [Vector3(-0.400, 0.262, -1.318), Vector3(1, 0, 0), Vector3(0.000, 0.000, -1.000)],
	"car06_pfull": [Vector3(-0.400, 0.262, -1.318), Vector3(1, 0, 0), Vector3(0.000, 0.000, -1.000)],
	"car07_full": [Vector3(0.580, 0.098, -1.473), Vector3(-1, 0, 0), Vector3(-0.000, 0.911, 0.412)],
	"car08_full": [Vector3(-0.335, 0.245, 0.992), Vector3(1, 0, 0), Vector3(0.000, 0.000, 1.000)],
	"car08c_full": [Vector3(-0.335, 0.245, 0.992), Vector3(1, 0, 0), Vector3(0.000, 0.000, 1.000)],
	"car09full": [Vector3(0.000, 0.132, -0.800), Vector3(0, 0, -1), Vector3(0.000, 1.000, 0.000)],
	"car09full_slide": [Vector3(0.000, 0.132, -0.800), Vector3(0, 0, -1), Vector3(0.000, 1.000, 0.000)],
	"car09_pfull": [Vector3(0.000, 0.132, -0.800), Vector3(0, 0, -1), Vector3(0.000, 1.000, 0.000)],
	"car09_tfull": [Vector3(0.000, 0.132, -0.800), Vector3(0, 0, -1), Vector3(0.000, 1.000, 0.000)],
	"car10_full": [Vector3(-0.003, 0.295, -1.125), Vector3(0, 0, -1), Vector3(-0.001, 1.000, -0.003)],
	"car10k_full": [Vector3(-0.003, 0.295, -1.125), Vector3(0, 0, -1), Vector3(-0.001, 1.000, -0.003)],
	"car11full": [Vector3(0.200, 0.229, 1.190), Vector3(0, 0, -1), Vector3(0.000, 0.995, 0.070)],
	"targonca_full": [Vector3(0.170, 0.292, -1.280), Vector3(-1, 0, 0), Vector3(0.000, 1.000, 0.000)],
	"res://glovebox/mods/rv/rv.tscn": [Vector3(0.080, 0.429, -1.960), Vector3(0, 0, 1), Vector3(0.000, 0.995, 0.100)],
	"res://glovebox/mods/suv/suv.tscn": [Vector3(0.450, 0.552, -1.021), Vector3(-1, 0, 0), Vector3(0.000, 0.000, -1.000)],
	"res://glovebox/mods/limo/limo.tscn": [Vector3(0.584, 0.158, -1.469), Vector3(-1, 0, 0), Vector3(-0.045, 0.998, 0.043)],
	"res://glovebox/mods/peel/peel.tscn": [Vector3(0.285, -0.030, 0.020), Vector3(0, 1, 0), Vector3(-1.000, 0.000, 0.000)],
}

static var _spots := {}

var _known := false
var _tried := false

static func data(src := "") -> Dictionary:
	return { type = TYPE, title = "ECU", mass = 1.2, source = src if src != "" else src_of({}), boxes = [[SIZE, Transform3D(Basis(), MID)]] }

# Only what isn't stock is written down.
static func src_of(tune: Dictionary) -> String:
	return "maker:%s|make_ecu:%s" % [SELF, Marshalls.utf8_to_base64(JSON.stringify(tune)) if not tune.is_empty() else "0"]

static func tune_of(src: String) -> Dictionary:
	var t := src.get_slice("|make_ecu:", 1) if src.contains("|make_ecu:") else ""
	if t.length() < 4 or t.length() > 6000:
		return {}
	var d: Variant = JSON.parse_string(Marshalls.base64_to_utf8(t))
	return d if d is Dictionary else {}

static func make_ecu(into: Node3D, _what: String) -> void:
	Look.add(into)
	into.scale = Vector3.ONE * SMALL

static func home_frame(_what: String) -> Transform3D:
	return Transform3D()

static func put_on(car: Node) -> VehicleMount:
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = "EcuPlace"    
	m.part_type = TYPE
	m.title = "ECU"
	m.part_mass = 1.2
	m.vehicle = car
	m.position = Vector3(0, -50, 0)       # until it's needed
	m.add_box(SIZE, MID, false)
	car.add_child(m)
	(car.get("mounts") as Array).append(m)
	m.set_mounted(false)
	return m

func fits(type: String, _is_engine := false) -> bool:
	if type != TYPE:
		return false
	find_place()
	return _known

func set_mounted(on: bool) -> void:
	if on:
		find_place()
	super(on)

func set_look(src: String) -> void:
	var news := src != look_src
	super(src)
	if news and has_meta(&"ecu") and is_instance_valid(get_meta(&"ecu")):
		(get_meta(&"ecu") as Node).call("fitted", tune_of(src))

func find_place() -> void:
	if _known or _tried or not (vehicle as Node3D).is_inside_tree():
		return
	var k := vehicle.scene_file_path
	if not KNOWN.has(k) and KNOWN.has(str(vehicle.get("kind"))):
		k = str(vehicle.get("kind"))
	if KNOWN.has(k):
		_spots[k] = KNOWN[k]
	elif not _spots.has(k):
		if (vehicle.get("_body_box") as AABB).size.z < 0.5:
			return      # not finished yet
		_spots[k] = search(vehicle)
		var w: Variant = vehicle.get("works")
		var em: Variant = (w as Object).get("engine_mount") if w is Object and is_instance_valid(w) else null
		if (_spots[k] as Array).is_empty() and em is Node3D:      # no flat place anywhere: on top of the engine
			_spots[k] = [(em as Node3D).position + Vector3(0, 0.25, 0), Vector3.BACK, Vector3.UP]
	_tried = true
	if (_spots[k] as Array).is_empty():
		return
	_known = true
	var a: Array = _spots[k]
	var up := (a[2] as Vector3).normalized()
	var ahead := a[1] as Vector3
	ahead = (ahead - up * ahead.dot(up)).normalized()
	transform = Transform3D(Basis(up.cross(ahead).normalized(), up, ahead), a[0])
	home_at(transform)

func home_at(t: Transform3D) -> void:
	base = t

# ---------- the search ----------

# The engine bay from above, as a map of heights. The best place is flat, belongs to the car and not to a part that comes off, and the hood still shuts over it.
static func search(car: Node3D, tell := []) -> Array:
	var inv := car.global_transform.affine_inverse()
	var works: Variant = car.get("works")
	var em: Variant = (works as Object).get("engine_mount") if works is Object and is_instance_valid(works) else null
	var eb := AABB()
	if em is Node3D:
		for g: MeshInstance3D in (em as Node).find_children("*", "MeshInstance3D", true, false):
			if g.mesh:
				var b := inv * g.global_transform * g.get_aabb()
				eb = b if eb.size == Vector3.ZERO else eb.merge(b)
	if eb.size == Vector3.ZERO:
		return []
	var lid: Node3D = null
	var bay := eb.grow(0.5)
	var best := INF
	for o: Node in car.get("openings") if car.get("openings") is Array else []:
		if not is_instance_valid(o):
			continue
		var b := AABB()
		var shut := (o.get("base") as Transform3D) * (o as Node3D).transform.affine_inverse()
		for g: MeshInstance3D in o.find_children("*", "MeshInstance3D", true, false):
			if g.mesh:
				var q := shut * inv * g.global_transform * g.get_aabb()
				b = q if b.size == Vector3.ZERO else b.merge(q)
		var c := eb.get_center()
		if b.size.x > 0.4 and b.size.z > 0.3 and c.x > b.position.x - 0.1 and c.x < b.end.x + 0.1 and c.z > b.position.z - 0.15 and c.z < b.end.z + 0.15 and b.size.y < best and b.end.y > c.y:
			best = b.size.y
			lid = o
			bay = b.grow(-0.02)
	# Without a lid, the engine is under a cover in the cab: nothing much higher than that.
	var top := bay.end.y if lid else eb.end.y + 0.14
	tell.append_array([eb, bay, lid])
	var tris := PackedVector3Array()
	var flags := PackedByteArray()      # 1 a part that comes off, 2 the lid
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.skin != null or not m.is_visible_in_tree():
			continue
		var flag := 0
		var skip := false
		var shut := Transform3D()
		var p := m.get_parent()
		while p and p != car:
			skip = skip or p is CharacterBody3D or p.get("part_type") == TYPE
			if p is VehicleOpening:
				shut = (p.get("base") as Transform3D) * (p as Node3D).transform.affine_inverse()
				if p == lid:
					flag = 2
				elif lid:
					skip = true
			elif p is VehicleMount:
				flag = maxi(flag, 1)
			p = p.get_parent()
		if skip:
			continue
		var xf := shut * inv * m.global_transform
		if not (xf * m.get_aabb()).intersects(AABB(Vector3(bay.position.x, eb.position.y - 0.3, bay.position.z), Vector3(bay.size.x, 3.0, bay.size.z))):
			continue
		var f := m.mesh.get_faces()
		for i in f.size() - f.size() % 3:
			tris.append(xf * f[i])
		for i in f.size() / 3:
			flags.append(flag)
	var c := eb.get_center()
	var low := minf(eb.position.y, top - 0.35)
	# From above, then at the wall behind the engine, and at the ones beside it. The last numbers: how much worse a wall is, and where its box begins.
	var found := _scan(tris, flags, Basis(), AABB(Vector3(bay.position.x, low, bay.position.z), Vector3(bay.size.x, top - low, bay.size.z)), eb, 0.0, tell)
	var wall_low := maxf(low, top - 0.45)
	for n: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
		var box := AABB(Vector3(bay.position.x, wall_low, bay.position.z), Vector3(bay.size.x, top - wall_low - 0.02, bay.size.z))
		# Only the half behind the engine's middle, seen from there.
		if n.z != 0.0:
			box = AABB(Vector3(box.position.x, box.position.y, c.z if n.z < 0.0 else box.position.z - 0.15), Vector3(box.size.x, box.size.y, (bay.end.z + 0.15 - c.z) if n.z < 0.0 else c.z - box.position.z + 0.15))
		else:
			box = AABB(Vector3(c.x if n.x < 0.0 else box.position.x - 0.1, box.position.y, box.position.z), Vector3((bay.end.x + 0.1 - c.x) if n.x < 0.0 else c.x - box.position.x + 0.1, box.size.y, box.size.z))
		var x := Vector3.UP.cross(n)
		var r := _scan(tris, flags, Basis(x, n, x.cross(n)), box, eb, 0.22, tell)
		if not r.is_empty() and (found.is_empty() or float(r[3]) < float(found[3])):
			found = r
	return found

# Looks at the box from where up is, and finds the flattest free place: [where, which way the plug points, which way is up, how bad it is]
static func _scan(tris: PackedVector3Array, flags: PackedByteArray, frame: Basis, box: AABB, eb: AABB, worse: float, tell: Array) -> Array:
	var to := frame.transposed()
	var bay := Transform3D(to, Vector3.ZERO) * box
	var mid_e := to * eb.get_center()
	var nx := ceili(bay.size.x / CELL)
	var nz := ceili(bay.size.z / CELL)
	var high := PackedFloat32Array()
	var part := PackedByteArray()
	var roof := PackedFloat32Array()
	high.resize(nx * nz)
	part.resize(nx * nz)
	roof.resize(nx * nz)
	high.fill(-INF)
	roof.fill(INF)
	var flat := worse == 0.0
	for i in range(0, tris.size(), 3):
			var flag := flags[i / 3]
			var a := to * tris[i]
			var b := to * tris[i + 1]
			var c := to * tris[i + 2]
			if minf(minf(a.y, b.y), c.y) > bay.end.y and flag != 2:
				continue
			var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
			if absf(d) < 1e-9:
				continue
			var lo := a.min(b).min(c)
			var hi := a.max(b).max(c)
			for ix in range(maxi(ceili((lo.x - bay.position.x) / CELL), 0), mini(floori((hi.x - bay.position.x) / CELL), nx - 1) + 1):
				var x := bay.position.x + ix * CELL
				for iz in range(maxi(ceili((lo.z - bay.position.z) / CELL), 0), mini(floori((hi.z - bay.position.z) / CELL), nz - 1) + 1):
					var z := bay.position.z + iz * CELL
					var u := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
					var v := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
					if u < -0.001 or v < -0.001 or u + v > 1.001:
						continue
					var y := a.y * u + b.y * v + c.y * (1.0 - u - v)
					var k := ix * nz + iz
					if flag == 2:
						if flat:
							roof[k] = minf(roof[k], y)
					elif y > bay.end.y + 0.001:
						roof[k] = minf(roof[k], y)
					elif y > high[k]:
						high[k] = y
						part[k] = flag
	var found := []
	var best := INF
	for turn in 4:
		var yaw := turn * PI * 0.5
		var along := Vector3(sin(yaw), 0, cos(yaw))
		var across := Vector3(cos(yaw), 0, -sin(yaw))
		var half := Vector3(SIZE.x * 0.5 - 0.018, 0, SIZE.z * 0.5 - 0.006)      # the ears may touch something
		var ext := (across * half.x).abs() + (along * half.z).abs()
		var cx := roundi(ext.x / CELL)
		var cz := roundi(ext.z / CELL)
		for ix in range(cx, nx - cx):
			for iz in range(cz, nz - cz):
				var n := 0
				var s := Vector3.ZERO
				var sxx := 0.0
				var szz := 0.0
				var sxz := 0.0
				var sxy := 0.0
				var szy := 0.0
				var parts := 0
				var ok := true
				for jx in range(-cx, cx + 1, 2):
					for jz in range(-cz, cz + 1, 2):
						var k := (ix + jx) * nz + iz + jz
						var y := high[k]
						if y < bay.position.y or n > 0 and absf(y - s.y / n) > 0.14:
							ok = false
							break
						var x := jx * CELL
						var z := jz * CELL
						n += 1
						s += Vector3(x, y, z)
						sxx += x * x
						szz += z * z
						sxz += x * z
						sxy += x * y
						szy += z * y
						parts += part[k]
					if not ok:
						break
				if not ok or n < 4:
					continue
				var my := s.y / n
				var gx := sxy / maxf(sxx, 1e-6)
				var gz := szy / maxf(szz, 1e-6)
				var lean := Vector2(gx, gz).length()
				if lean > 0.75:
					continue
				var most := -INF
				var sum := 0.0
				var room := INF
				for jx in range(-cx, cx + 1):
					for jz in range(-cz, cz + 1):
						var k := (ix + jx) * nz + iz + jz
						var off := high[k] - (my + gx * jx * CELL + gz * jz * CELL)
						most = maxf(most, off)
						sum += off
						room = minf(room, roof[k] - (my + gx * jx * CELL + gz * jz * CELL))
				var gap := most - sum / ((2 * cx + 1) * (2 * cz + 1))
				if gap > 0.05 or room - most < SIZE.y + 0.012:
					continue
				var mid := Vector3(bay.position.x + ix * CELL, my + most, bay.position.z + iz * CELL)
				# Not at the very edge, the plug towards the engine.
				var way := (mid_e - mid) * Vector3(1, 0, 1)
				var score := gap * 12.0 + lean * 0.35 + parts / float(n) * 0.55 - along.dot(way.normalized()) * 0.03 + (maxf(mid_e.y - 0.25 - mid.y, 0.0) * 0.5 if flat else worse + (eb.end.y - (frame * mid).y) * 0.6 + absf((frame * along).y) * 0.02)
				if score < best:
					best = score
					var up := Vector3(-gx, 1, -gz).normalized()
					found = [frame * (mid - along * MID.z), frame * along, (frame * up).normalized(), score]
					tell.resize(3)
					tell.append_array([worse, score, gap, lean, parts / float(n), room])
	return found
