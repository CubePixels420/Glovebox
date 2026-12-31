extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# The place for police lights on a roof: any car, bus or truck that has one. It's found on the car's own model. To the game the lights are
# a part like any other: they come off again, they're saved, and everyone sees them.

const TYPE := "glovebox_beacon"
const SELF := "res://glovebox/mods/police/roof.gd"
const Beacon := preload("beacon.gd")
const NAMES := { "Classic": "Police light bar, old style", "Led": "Police light bar, LED", "Dome": "Magnet police light" }

var drop := 0.03             # how much lower the roof is where the feet stand
var wide := 1.0
var _known := false
var _again := 0.0
var _tries := 0

static func data(kind: String, color: int) -> Dictionary:
	var small := kind == "Dome"
	return { type = TYPE, title = NAMES[kind], mass = 1.2 if small else 14.0, source = "maker:%s|make_beacon:%s-%d" % [SELF, kind, color],
		boxes = [[Vector3(0.16, 0.14, 0.16) if small else Vector3(1.22, 0.17, 0.32), Transform3D(Basis(), Vector3(0, 0.07, 0))]] }

static func put_on(car: Node) -> void:
	if car.has_node(^"GloveboxLightBar"):
		return
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = "GloveboxLightBar"
	m.part_type = TYPE
	m.title = "Police lights"
	m.part_mass = 14.0
	m.vehicle = car
	m.position = Vector3(0, -50, 0)       # until it's needed
	m.add_box(Vector3(1.2, 0.18, 0.34), Vector3(0, 0.09, 0), false)
	car.add_child(m)
	(car.get("mounts") as Array).append(m)
	m.set_mounted(false)

func beacon() -> Node3D:
	return _look.find_child("Beacon", true, false) as Node3D if mounted and is_instance_valid(_look) else null

func fits(type: String, _is_engine := false) -> bool:
	if type != TYPE:
		return false
	var p := vehicle.get_node_or_null(^"GloveboxPolice")
	if p and p.get("on") == true:
		return false             # a police car has its own
	find_place()
	return _known

func set_mounted(on: bool) -> void:
	if on:
		find_place()
	super(on)
	set_process(on)

func _process(dt: float) -> void:
	# A car that just came back may not be all there yet when its lights go on. Then it's tried again until they have their place.
	if mounted and not _known:
		_again -= dt
		if _again <= 0.0 and _tries < 40:
			_again = 0.4
			_tries += 1
			find_place()
			if _known:
				var src := look_src
				set_look("")
				set_look(src)

# ---------- where it goes ----------

func find_place() -> void:
	if _known:
		return
	var at := place(vehicle)
	if at.is_empty():
		return
	_known = true
	drop = at.drop
	wide = at.wide
	base = at.home
	transform = at.home
	update_shapes()

# { home, drop, wide }, or nothing when there's no roof.
static func place(car: Node3D, soft := false) -> Dictionary:
	var seats: Variant = car.get("seats")
	var box: Variant = car.get("_body_box")
	if not seats is Array or (seats as Array).is_empty() or not box is AABB or (box as AABB).size.z < 0.3:
		return {}
	var seat := (seats[0] as Node3D).position
	var tris := []
	var inv := car.global_transform.affine_inverse()
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.skin != null and not soft or not m.is_visible_in_tree() or m.has_meta(&"tld_no_wear") and not soft and not car.scene_file_path.contains("/mods/"):
			continue
		var p := m.get_parent()
		var skip := false
		while p and p != car:
			skip = skip or p is VehicleMount and not p is VehicleOpening and (not soft or "radius" in p or str(p.name).begins_with("Glovebox")) or p is VehicleCargo
			p = p.get_parent()
		var x := inv * m.global_transform
		var b := x * m.get_aabb()
		if skip or b.end.y < seat.y or b.end.z < seat.z - 1.6 or b.position.z > seat.z + 1.8:
			continue
		var f := m.mesh.get_faces()
		for i in range(0, f.size() - 2, 3):
			var q := [x * f[i], x * f[i + 1], x * f[i + 2]]
			if maxf(q[0].y, maxf(q[1].y, q[2].y)) > seat.y - 0.05 and minf(q[0].z, minf(q[1].z, q[2].z)) < seat.z + 1.8 and maxf(q[0].z, maxf(q[1].z, q[2].z)) > seat.z - 1.6:
				tris.append(q)
	# Along the middle: the front of the flat bit of the roof.
	var line := {}
	var most := -INF
	for k in range(-28, 32):
		var y := _top(tris, 0.02, seat.z + k * 0.05)
		line[k] = y
		if k > -14 and k < 18:
			most = maxf(most, y)
	if most < seat.y + 0.10:
		return place(car, true) if not soft else _behind(car, seat, box)      # a soft top is made another way
	var k0 := 0
	while k0 > -28 and line[k0] > most - 0.09:
		k0 -= 1
	var k1 := 0
	while k1 < 31 and line[k1] > most - 0.09:
		k1 += 1
	var z := seat.z + clampf(k0 * 0.05 + 0.34, -0.9, maxf(k1 * 0.05 - 0.25, -0.1))
	var y := _top(tris, 0.02, z)
	if y == -INF:
		return {}
	var half := 0.1
	while half < 1.3 and _top(tris, half + 0.04, z) > y - 0.14:
		half += 0.04
	var w := clampf((half - 0.02) / 0.66, 0.55, 1.18)
	var foot := _top(tris, 0.47 * w, z)
	var tilt := clampf((_top(tris, 0.02, z - 0.12) - _top(tris, 0.02, z + 0.12)) / 0.24, -0.2, 0.2)
	if not is_finite(tilt):
		tilt = 0.0
	return { home = Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(0, y + 0.004, z)), drop = clampf(y - foot, 0.0, 0.14) if foot > -INF else 0.03, wide = w }

# Open on top: on whatever is flat behind the seats, the trunk or the edge of the bed.
static func _behind(car: Node3D, seat: Vector3, box: AABB) -> Dictionary:
	var tris := []
	var inv := car.global_transform.affine_inverse()
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		var p := m.get_parent()
		var skip := m.mesh == null or m.skin != null or not m.is_visible_in_tree()
		while p and p != car and not skip:
			skip = p is VehicleMount and not p is VehicleOpening or p is VehicleCargo
			p = p.get_parent()
		if skip:
			continue
		var x := inv * m.global_transform
		var f := m.mesh.get_faces()
		for i in range(0, f.size() - 2, 3):
			var q := [x * f[i], x * f[i + 1], x * f[i + 2]]
			if minf(q[0].x, minf(q[1].x, q[2].x)) < 0.6 and maxf(q[0].x, maxf(q[1].x, q[2].x)) > 0.0 and maxf(q[0].z, maxf(q[1].z, q[2].z)) > seat.z + 0.2:
				tris.append(q)
	var best := {}
	var least := INF
	var z := seat.z + 0.35
	while z < box.end.z - 0.15:
		var y := _top(tris, 0.02, z)
		if y > -INF:
			var rough := 0.0
			for d: Vector2 in [Vector2(0.02, -0.12), Vector2(0.02, 0.12), Vector2(0.4, 0.0), Vector2(0.4, 0.1), Vector2(0.2, -0.1)]:
				rough += minf(absf(_top(tris, d.x, z + d.y) - y), 1.0)
			var bad := rough * 2.5 - y
			if bad < least:
				least = bad
				best = { home = Transform3D(Basis(), Vector3(0, y + 0.006, z)), drop = clampf(y - _top(tris, 0.40, z), 0.0, 0.1), wide = 0.85 }
		z += 0.05
	return best if not best.is_empty() and (best.home as Transform3D).origin.y > seat.y - 0.45 else {}

static func _top(tris: Array, x: float, z: float) -> float:
	var best := -INF
	for q: Array in tris:
		var a: Vector3 = q[0]
		var b: Vector3 = q[1]
		var c: Vector3 = q[2]
		if x < minf(a.x, minf(b.x, c.x)) or x > maxf(a.x, maxf(b.x, c.x)) or z < minf(a.z, minf(b.z, c.z)) or z > maxf(a.z, maxf(b.z, c.z)):
			continue
		var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
		if absf(d) < 1e-9:
			continue
		var u := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
		var v := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
		if u >= -0.001 and v >= -0.001 and u + v <= 1.001:
			best = maxf(best, a.y * u + b.y * v + c.y * (1.0 - u - v))
	return best

static func make_beacon(into: Node3D, what: String) -> void:
	var b := Beacon.new()
	b.name = "Beacon"
	into.add_child(b)
	var drop_ := 0.0
	var on: Node = into
	for i in 3:
		on = on.get_parent() if on else null
		if on and "drop" in on and "wide" in on:
			drop_ = on.get("drop")
			if not what.begins_with("Dome"):
				b.scale.x = on.get("wide")
				drop_ /= 1.0
			break
	b.make(what.get_slice("-", 0), int(what.get_slice("-", 1)), drop_)
