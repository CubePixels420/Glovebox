extends "res://glovebox/mods/heli/heli.gd"
# The army helicopter: bigger and heavier than the first one, two wide blades, open at both sides, and a gun in each opening.

const Gun := preload("gun.gd")
const Looks := preload("looks.gd")
const OPEN := [-1.30, 0.84]          # the openings at the sides, from .. to

func home() -> String:
	return "res://glovebox/mods/heli-army/"

# Two in front, three on the bench, two at the guns. Those look out.
func hips() -> Array:
	return [Vector3(-0.55, 1.16, -2.45), Vector3(0.55, 1.16, -2.45), Vector3(-0.50, 1.16, -0.84), Vector3(0.0, 1.16, -0.84), Vector3(0.50, 1.16, -0.84), Vector3(-0.75, 1.16, 0.05), Vector3(0.75, 1.16, 0.05)]

func aisle() -> AABB:
	return AABB(Vector3(-0.75, 0.80, -1.80), Vector3(1.5, 0, 0.30))

func turns() -> Array:
	return [0.0, 0.0, 0.0, 0.0, 0.0, PI * 0.5, -PI * 0.5]

func sizes() -> Dictionary:
	return super().merged({ hub = Vector3(0, 3.75, 0), reach = 6.6, sweep = 6.0, rpm = 324.0, tail = Vector3(-0.35, 3.35, 8.75), tail_reach = 1.3, tail_rpm = 1650.0,
		pipe = Vector3(0, 2.53, 3.03), engine = Vector3(0, 2.47, 1.53), cooler = Vector3(-0.875, 1.415, 0.845), radio = Vector3(0.145, 1.31, -3.19), com = Vector3(0, 1.30, -0.10),
		hatch = 95.0, cap = 1.0, kilos = 2200.0, tank = 200.0, carries = 3500.0, far = 16.0,
		room = [AABB(Vector3(-1.12, 0.70, -3.45), Vector3(2.24, 1.40, 4.38))], around = AABB(Vector3(-1.25, 0.0, -4.25), Vector3(2.50, 2.90, 7.0)), look = AABB(Vector3(-1.20, 0.62, -3.40), Vector3(2.40, 1.50, 4.33)),
		hull = [AABB(Vector3(-1.25, 0.40, -4.3), Vector3(2.5, 2.5, 7.2)), AABB(Vector3(-0.42, 1.1, 2.8), Vector3(0.84, 2.5, 6.3))],
		engine_hit = AABB(Vector3(-0.70, 2.10, -1.0), Vector3(1.40, 0.85, 4.05)), tail_hit = AABB(Vector3(-0.85, 1.5, 7.4), Vector3(1.35, 3.2, 2.1)), over = 3.05, smoke = Vector3(0, 2.75, 1.6),
		blast = Vector3(0, 1.1, -0.8), shade = 0.28,
		glow = { bars = [AABB(Vector3(-1.155, 0.045, -2.3), Vector3(0.024, 0.026, 4.0)), AABB(Vector3(1.131, 0.045, -2.3), Vector3(0.024, 0.026, 4.0))], lamps = [Vector3(0, 0.46, -2.6), Vector3(0, 0.46, -0.9), Vector3(0, 0.46, 0.7)] } }, true)

# The openings stay free: what's under, over, in front of and behind them is solid.
func shapes() -> Array:
	var out := [
		[-1.12, 1.12, -3.50, 0.93, 0.50, 0.80], [-0.92, 0.92, -3.98, -3.50, 0.62, 1.40], [-0.60, 0.60, -4.22, -3.98, 0.75, 1.32],
		[-0.94, 0.94, -2.60, 0.93, 2.10, 2.19], [-1.07, 1.07, -2.50, 0.93, 2.03, 2.11],
		[-0.455, 0.455, -0.50, 0.93, 0.80, 2.15], [-1.15, 1.15, 0.93, 1.70, 0.52, 2.18], [-0.95, 0.95, 1.70, 2.35, 0.72, 2.16], [-0.58, 0.58, 2.35, 2.95, 1.02, 2.11],
		[-0.90, 0.90, -3.45, -3.34, 1.40, 1.62, "s"], [-0.82, 0.82, -3.16, -3.07, 1.62, 1.86, "s"], [-0.72, 0.72, -2.90, -2.80, 1.86, 2.05, "s"],
		[-0.33, 0.33, -1.00, -0.72, 2.18, 2.50], [-0.50, 0.50, -0.72, 1.03, 2.18, 2.84], [-0.56, 0.56, 1.03, 2.05, 2.12, 2.21], [-0.46, 0.54, 1.03, 2.05, 2.81, 2.86], [0.50, 0.57, 1.03, 2.05, 2.21, 2.84],
		[-0.42, 0.42, 2.05, 2.52, 2.15, 2.80], [-0.25, 0.25, 2.52, 3.02, 2.29, 2.79], [-0.14, 0.14, -0.14, 0.14, 2.84, 3.55],
		[-0.38, 0.38, 2.95, 4.40, 1.25, 2.10], [-0.30, 0.30, 4.40, 6.30, 1.42, 2.08], [-0.20, 0.20, 6.30, 8.42, 1.64, 2.05], [-0.06, 0.06, 7.75, 8.62, 2.05, 2.70], [-0.05, 0.05, 8.25, 9.05, 2.70, 3.60], [-1.42, 1.42, 6.0, 6.66, 1.75, 1.83],
		[-0.44, 0.44, -3.49, -3.15, 1.05, 1.48]]
	for s: float in [-1.0, 1.0]:
		for w: Array in [[1.15, 1.25, -2.50, 1.96, 0.0, 0.09], [1.12, 1.20, -2.06, -1.32, 0.60, 2.03], [0.95, 1.08, -3.24, -3.16, 0.62, 1.50], [1.20, 1.27, 0.90, 2.80, 0.73, 2.05], [0.455, 1.12, 0.88, 0.93, 0.80, 2.05], [0.64, 0.96, 0.44, 0.84, 0.80, 1.19]]:
			out.append([minf(w[0] * s, w[1] * s), maxf(w[0] * s, w[1] * s), w[2], w[3], w[4], w[5]])
	return out

func odd_shapes() -> Array:
	# The front ends of the skids go up.
	return [-1.2, 1.2].map(func(x: float) -> Array: return [Vector3(0.10, 0.08, 0.72), Transform3D(Basis(Vector3.RIGHT, 0.50), Vector3(x, 0.22, -2.82)), false])

# [body, the band round the tail, the dark nose, skids]: flat olive most often, some in sand or dark grey, and no two alike.
func colours(seed_: int) -> Array:
	var k := absi(hash([seed_, "army colour"])) % 10
	var c: Color = [Color(0.225, 0.240, 0.120), Color(0.235, 0.235, 0.130), Color(0.205, 0.230, 0.120)][k % 3] if k < 7 else Color(0.43, 0.34, 0.20) if k < 9 else Color(0.14, 0.15, 0.155)
	var v := 0.93 + 0.14 * (absi(hash([seed_, "army shade"])) % 100) / 100.0
	c = Color(c.r * v, c.g * v, c.b * v)
	var band := Color(0.33, 0.17, 0.07) if k < 7 else Color(0.20, 0.19, 0.13) if k < 9 else Color(0.42, 0.33, 0.12)
	return [c, band, Color(0.035, 0.038, 0.035), c.darkened(0.12)]

# One in three has a door from another one. In the army that's another green and not a red one.
func _apply_wear() -> void:
	super()
	if sprayed.is_empty() or not has_meta(&"heli_styled") or int(get_meta(&"heli_styled")) != paint_seed or get_meta(&"heli_colours", {}) != sprayed:
		return
	var c: Color = colours(paint_seed)[0]
	var other := Color(0.29, 0.27, 0.15) if c.g >= c.r and c.get_luminance() < 0.3 else Color(0.215, 0.232, 0.120)
	var changed := false
	for piece: String in ["Fldoor", "Frdoor"]:
		var has_: Variant = sprayed.get(piece)
		if has_ is Dictionary and (has_ as Dictionary).get("car07paint") is Color and (has_ as Dictionary).car07paint != c and (has_ as Dictionary).car07paint != other:
			(has_ as Dictionary).car07paint = other
			changed = true
	if changed:
		set_meta(&"heli_colours", sprayed.duplicate(true))
		(load("res://addons/tld_items/tld_paintwork.gd") as GDScript).call("show_all", self)

# The truck's battery would hang under the belly. Here it stands on the floor behind the right gunner, beside the ammo box.
func _move_battery() -> void:
	var b := get_node_or_null(^"Battery") as Node3D
	if b == null:
		return
	var box := AABB()
	for m: MeshInstance3D in b.find_children("*", "MeshInstance3D", true, false):
		if m.mesh:
			var t := m.transform
			var p := m.get_parent()
			while p != b and p is Node3D:
				t = (p as Node3D).transform * t
				p = p.get_parent()
			box = t * m.get_aabb() if box.size == Vector3.ZERO else box.merge(t * m.get_aabb())
	var low := b.transform * Vector3(box.get_center().x, box.position.y, box.get_center().z)
	b.position += Vector3(0.555, 0.805, 0.72) - low
	if b is VehicleMount:
		(b as VehicleMount).base = b.transform
		(b as VehicleMount).update_shapes()

# ---------- the openings ----------

func door_open(left: bool, front: bool) -> bool:
	return super(left, true) if front else true

func through_doorway(lfrom: Vector3, ldir: Vector3, t: float) -> bool:
	if _look_box(null).grow(-0.05).has_point(lfrom):
		return true
	var side := signf(lfrom.x)
	if absf(ldir.x) < 0.05 or side == 0.0:
		return false
	var k := (side * 1.16 - lfrom.x) / ldir.x
	if k < 0.0 or k > t + 0.1:
		return false
	var at := lfrom + ldir * k
	if at.y < 0.72 or at.y > 2.03:
		return false
	if at.z > float(OPEN[0]) and at.z < float(OPEN[1]):
		return true
	return at.z > -3.15 and at.z < -2.07 and door_open(side < 0.0, true)

# Only the two in front have a door.
func own_door(seat: int) -> int:
	return super(seat) if seat < 2 else -1

func _add_seats(sits: Array[Vector3], steer_node: Node3D) -> void:
	super(sits, steer_node)
	for i in range(2, hips().size()):
		var s := get_node_or_null(NodePath("Seat%d" % i)) as VehicleSeat
		if s == null:
			continue
		s.window_x = 9.0                 # nothing to lean out of, it's open
		# Out in front of the guns, where the floor is free.
		var at: Vector3 = hips()[i]
		var side := signf(at.x) if absf(at.x) > 0.05 else 1.0
		s.exits = PackedVector3Array([Vector3(side * 1.75, 0, -1.05), Vector3(side * 1.95, 0, -0.75), Vector3(-side * 1.75, 0, -1.05), Vector3(-side * 1.95, 0, -0.75), Vector3(side * 2.3, 0, 0.3), Vector3(0, 2.95, -2.0)])

# At a gun you look out over it, from whichever side you got in.
func _apply_seats(now: Array) -> void:
	var was: Array = occupants.duplicate()
	super(now)
	for i: int in [5, 6]:
		var who: Variant = occupants[i] if i < occupants.size() else null
		if is_instance_valid(who) and who is Node and (who as Node).is_in_group(&"player") and who.get("remote") != true and not (i < was.size() and is_same(was[i], who)):
			who.set("yaw", 0.0)
			who.set("pitch", -0.12)

# ---------- the guns ----------

var guns: Array[Node3D] = []

func fittings() -> void:
	_move_battery()
	var l := Looks.new()
	l.name = "ArmyLooks"
	l.ship = self
	add_child(l)
	var net := get_node_or_null(^"/root/Net")
	# The others get to know from whoever plays the world whether they're on.
	var full: bool = net == null or not net.call("is_online") or bool(net.call("is_server"))
	for s: float in [-1.0, 1.0]:
		# They look out, and can turn all the way to the front and not quite to the tail.
		var turn := PI * 0.5 * -s
		guns.append(Gun.make(self, { name = "GunL" if s < 0.0 else "GunR", place = Transform3D(Basis(Vector3.UP, turn), Vector3(1.33 * s, 1.30, 0.05)),
			yaw = Vector2(-PI * 0.5, 1.12) if s < 0.0 else Vector2(-1.12, PI * 0.5), pitch = Vector2(-1.0, 0.27), rest = Vector2(0.25 * s, -0.42), ahead = Vector2(PI * 0.5 * s, 0.0),
			seats = [5 if s < 0.0 else 6], pilot = 0, box = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.80 * s, 0.80, 0.64)), feed = int(s), label = tr("left") if s < 0.0 else tr("right"), loose = true, full = full }))
	if full:
		_mount_version += 1

func hand_targets(character: Node) -> Array:
	var i := seat_of(character)
	for g: Node3D in guns:
		if is_instance_valid(g) and i in (g.get("o").seats as Array):
			return g.call("hands")
	return super(character)

func mount_states() -> Array:
	return Gun.states(self, super())

func _part_extra(m: VehicleMount) -> Dictionary:
	return Gun.extra(m, super(m))

func _part_loaded(m: VehicleMount, d: Dictionary) -> void:
	super(m, d)
	Gun.loaded(m, d)

func load_data(data: Dictionary) -> void:
	super(data)
	for g: Node3D in guns:
		var m: VehicleMount = g.get("mount") if is_instance_valid(g) else null
		if m and m.mounted and m.has_meta(&"part_load"):
			Gun.loaded(m, m.get_meta(&"part_load"))

# Not out of somebody's hands.
func server_take_off(i: int, peer: int, by: Node3D) -> Node:
	if i >= 0 and i < mounts.size() and mounts[i].has_method("_busy") and bool(mounts[i].call("_busy")):
		return null
	return super(i, peer, by)
