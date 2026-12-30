extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# The place for the bottle: on the floor in front of the passenger. The floor is found on the car's own model. The Peel has no passenger,
# so there it's a small one next to your legs. For the game it's a part like any other: it comes off, it's saved, everyone sees it.

const TYPE := "glovebox_nos"
const SELF := "res://glovebox/mods/nos/place.gd"
const Look := preload("look.gd")

var home := Transform3D()
var small := 1.0
var front := 0.0             # how far forwards the floor goes, in the car's own space
var fill := 1.0
var _known := false
var _tried := false
var _near: Array = []
var _low := 0.66            # the floor is this far under your head, or more

static var _spots := {}      # found once for every kind of car

static func data(full: float) -> Dictionary:
	return { type = TYPE, title = "NOS bottle", mass = 9.0, source = src_of(full), boxes = [[Vector3(0.50, 0.19, 0.22), Transform3D(Basis(), Vector3(-0.01, 0.095, 0))]] }

static func src_of(full: float) -> String:
	return "maker:%s|make_nos:%.3f" % [SELF, clampf(full, 0.0, 1.0)]

static func fill_of(src: String) -> float:
	return clampf(float(src.get_slice("|make_nos:", 1)), 0.0, 1.0) if src.contains("|make_nos:") else 1.0

static func make_nos(into: Node3D, what: String) -> void:
	Look.bottle(into, float(what))
	var on: Node = into
	for i in 3:
		on = on.get_parent() if on else null
		if on and "small" in on:
			into.scale = Vector3.ONE * float(on.get("small"))
			return

static func home_frame(_what: String) -> Transform3D:
	return Transform3D()

static func put_on(car: Node) -> VehicleMount:
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = "GloveboxNos"
	m.part_type = TYPE
	m.title = "NOS bottle"
	m.part_mass = 9.0
	m.vehicle = car
	m.set_meta(&"from_inside", true)
	m.position = Vector3(0, -50, 0)       # until it's needed
	if _peel(car):
		m.set("small", 0.52)
	m.add_box(Vector3(0.42, 0.19, 0.20) * float(m.get("small")), Vector3(0.03, 0.095, 0) * float(m.get("small")), false)
	car.add_child(m)
	(car.get("mounts") as Array).append(m)
	m.set_mounted(false)
	return m

static func _peel(car: Node) -> bool:
	return car.scene_file_path.ends_with("/peel.tscn")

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
	super(src)
	fill = fill_of(src)

# ---------- where it goes ----------

func find_place() -> void:
	if _known or _tried or not (vehicle as Node3D).is_inside_tree():
		return
	var seats: Array = vehicle.get("seats")
	if seats.is_empty() or (vehicle.get("_body_box") as AABB).size.z < 0.5:
		return
	_tried = true
	var kind := vehicle.scene_file_path
	if _spots.has(kind):
		_found(_spots[kind][0], _spots[kind][1])
		return
	if str(vehicle.get("vclass")) == "bus":
		_low = 1.1       # not on the dashboard
	var inv := (vehicle as Node3D).global_transform.affine_inverse()
	var me := inv * (seats[0] as Node3D).global_position
	if _peel(vehicle):
		_found(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-0.300, -0.318, -0.37)), -0.45)      # by the door, left of your feet
		return
	if vehicle.scene_file_path.ends_with("/rv.tscn"):
		_found(Transform3D(Basis(), Vector3(0.60, 0.196, -2.03)), -2.19)
		return
	# In the seat beside the driver, or where one would be.
	var tries: Array[Vector3] = []
	var best := INF
	for s: Variant in seats:
		if not is_instance_valid(s):
			continue
		var p := inv * (s as Node3D).global_position
		if absf(p.z - me.z) < 0.45 and absf(p.x - me.x) > 0.35 and -absf(p.x - me.x) < best:
			best = -absf(p.x - me.x)
			tries = [p]
	if tries.is_empty() and absf(me.x) > 0.2:
		tries.append(Vector3(-me.x, me.y, me.z))
	var way := -signf(me.x) if absf(me.x) > 0.05 else 1.0
	for d: float in [0.50, 0.65, 0.85]:
		tries.append(me + Vector3(way * d, 0, 0))
	_near = triangles(AABB(me + Vector3(-0.45 if way > 0.0 else -2.0, -1.7, -1.35), Vector3(2.45, 1.75, 1.6)))
	for p in tries:
		for d: float in [0.0, 0.07, 0.14]:      # a little further from the wall if it has to be
			if _floor_at(p - Vector3(signf(p.x - me.x) * d, 0, 0), me, false):
				_near = []
				return
	# No room across: lengthways then, beside the driver. In a bus there's an aisle.
	for d: float in [0.35, 0.42, 0.50, 0.60, 0.75]:
		if _floor_at(me + Vector3(way * d, 0, 0), me, true):
			break
	_near = []

func _found(at: Transform3D, far: float) -> void:
	_known = true
	front = far
	home = at
	base = at
	transform = at
	if vehicle.scene_file_path != "":
		_spots[vehicle.scene_file_path] = [at, far]

func _floor_at(p: Vector3, me: Vector3, along: bool) -> bool:
	var y := -INF
	var z := p.z + (0.10 if along else -0.42)
	var from := z
	while z > p.z - 1.3:
		var low := -INF
		var ok := true
		for x: float in ([-0.115, 0.0, 0.115] if along else [-0.23, 0.0, 0.21]):
			var above := INF
			var here := -INF
			for h: float in heights(_near, p.x + x, z):
				if h < p.y - _low:
					here = maxf(here, h)
				else:
					above = minf(above, h)
			if here == -INF or above - here < 0.24 or low > -INF and absf(here - low) > 0.05:
				ok = false
				break
			low = maxf(low, here)
		if not ok or y > -INF and absf(low - y) > 0.035:
			if y > -INF and from - z > (0.56 if along else 0.17):
				break
			y = -INF
			from = z - 0.04
		else:
			y = maxf(y, low)
		z -= 0.04
	if y == -INF or from - z < (0.56 if along else 0.17):
		return false
	var side := signf(p.x - me.x)
	if along:
		_found(Transform3D(Basis(Vector3.UP, -PI * 0.5 * side), Vector3(p.x, y + 0.004, (from + z) * 0.5)), z)
	else:
		# Against the wall in front, and not under the seat.
		_found(Transform3D(Basis() if side >= 0.0 else Basis(Vector3.UP, PI), Vector3(p.x, y + 0.004, maxf(z + 0.04 + 0.15, p.z - 0.86))), z)
	return true

# The car's shell in a part of it, in the car's own space. Seats and other loose parts don't count.
func triangles(box: AABB, only: Node = null) -> Array:
	var out := []
	var inv := (vehicle as Node3D).global_transform.affine_inverse()
	for m: MeshInstance3D in (only if only else vehicle).find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.skin != null or not m.is_visible_in_tree():
			continue
		var p := m.get_parent()
		var skip := false
		var shut := Transform3D()
		while p and p != vehicle:
			skip = skip or p is VehicleMount and not p is VehicleOpening or p is VehicleCargo or p is CharacterBody3D
			if p is VehicleOpening:
				shut = (p.get("base") as Transform3D) * (p as Node3D).transform.affine_inverse()
			p = p.get_parent()
		if skip:
			continue
		var xf := shut * inv * m.global_transform
		if not (xf * m.get_aabb()).grow(0.001).intersects(box):
			continue
		var f := m.mesh.get_faces()
		for i in range(0, f.size() - 2, 3):
			var a := xf * f[i]
			var b := xf * f[i + 1]
			var c := xf * f[i + 2]
			var lo := a.min(b).min(c)
			var hi := a.max(b).max(c)
			if lo.x < box.end.x and hi.x > box.position.x and lo.z < box.end.z and hi.z > box.position.z and lo.y < box.end.y and hi.y > box.position.y:
				out.append([a, b, c, lo, hi])
	return out

static func heights(tris: Array, x: float, z: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for q: Array in tris:
		var lo: Vector3 = q[3]
		var hi: Vector3 = q[4]
		if x < lo.x - 0.001 or x > hi.x + 0.001 or z < lo.z - 0.001 or z > hi.z + 0.001:
			continue
		var a: Vector3 = q[0]
		var b: Vector3 = q[1]
		var c: Vector3 = q[2]
		var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
		if absf(d) < 1e-9:
			continue
		var u := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
		var v := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
		if u >= -0.001 and v >= -0.001 and u + v <= 1.001:
			out.append(a.y * u + b.y * v + c.y * (1.0 - u - v))
	return out
