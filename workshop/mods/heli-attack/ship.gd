extends "res://glovebox/mods/heli/heli.gd"
# The attack helicopter: bigger than the first one, on wheels, with sliding doors and with weapons under two stub wings (weapons.gd).

const HOME := "res://glovebox/mods/heli-attack/"
const SLIDE := "res://addons/tld_items/tld_slide_opening.gd"
const SIDE := 1.17           # half as wide as the cabin
const SLID := Vector3(0.095, 0, 1.76)       # how far a cabin door goes out and back

func home() -> String:
	return HOME

func hips() -> Array:
	return [Vector3(-0.50, 1.06, -2.82), Vector3(0.50, 1.06, -2.82), Vector3(-0.62, 1.06, -1.98), Vector3(0.62, 1.06, -1.98),
		Vector3(-0.81, 1.06, 0.18), Vector3(-0.27, 1.06, 0.18), Vector3(0.27, 1.06, 0.18), Vector3(0.81, 1.06, 0.18)]

func aisle() -> AABB:
	return AABB(Vector3(-0.70, 0.69, -1.30), Vector3(1.4, 0, 0.90))

func turns() -> Array:
	return [0.0, 0.0, PI / 2, -PI / 2, 0.0, 0.0, 0.0, 0.0]

func sizes() -> Dictionary:
	return super().merged({ hub = Vector3(0, 3.55, 0), reach = 6.9, sweep = 6.3, rpm = 300.0, tail = Vector3(0.42, 3.50, 8.62), tail_reach = 1.47, tail_rpm = 1300.0,
		pipe = Vector3(0, 2.55, 2.25), engine = Vector3(-1.08, 2.545, 0.61), cooler = Vector3(-0.095, 2.315, -1.15), com = Vector3(0, 1.35, -0.40), hatch = 95.0, cap = 1.0,
		kilos = 2600.0, tank = 240.0, carries = 4500.0, far = 16.5, room = [AABB(Vector3(-1.08, 0.60, -4.20), Vector3(2.16, 1.45, 4.70))],
		around = AABB(Vector3(-1.25, 0.0, -4.7), Vector3(2.5, 2.95, 7.0)), look = AABB(Vector3(-1.21, 0.50, -4.40), Vector3(2.42, 1.68, 4.93)),
		hull = [AABB(Vector3(-1.25, 0.4, -4.9), Vector3(2.5, 2.55, 7.4)), AABB(Vector3(-0.40, 1.1, 2.5), Vector3(0.8, 1.3, 6.4))],
		engine_hit = AABB(Vector3(-1.45, 2.20, -0.72), Vector3(2.9, 0.76, 2.9)), tail_hit = AABB(Vector3(-0.30, 1.4, 6.8), Vector3(1.0, 3.5, 2.5)), over = 3.15, smoke = Vector3(0, 2.95, 1.2),
		blast = Vector3(0, 1.1, -1.2), shade = 0.22,
		glow = { bars = [AABB(Vector3(-0.985, 0.505, -1.6), Vector3(0.024, 0.026, 2.7)), AABB(Vector3(0.961, 0.505, -1.6), Vector3(0.024, 0.026, 2.7))],
			lamps = [Vector3(0, 0.42, -3.2), Vector3(0, 0.42, -1.5), Vector3(0, 0.42, 0.6)] } }, true)

# [left, right, front, back, bottom, top], "s": you can look and reach through it. Both sides are the same, so the right one is enough.
const BOTH := [
	[1.24, 1.48, -2.20, -1.76, 0.0, 0.30], [1.24, 1.48, -2.28, -1.68, 0.12, 0.56], [1.05, 1.24, -2.80, -1.90, 0.30, 0.55],
	[0.92, 1.08, -4.10, -3.66, 0.60, 1.30, "s"], [1.10, 1.20, -2.33, -1.64, 0.60, 1.22], [1.20, 1.57, -2.05, -1.91, 1.14, 1.20], [1.12, 1.19, -2.33, -1.64, 1.96, 2.06], [1.10, 1.20, 0.23, 0.58, 0.60, 2.10],
	[1.04, 1.18, -1.64, 0.23, 1.96, 2.18], [1.15, 3.10, -0.50, 0.20, 1.84, 2.07], [0.31, 0.66, -1.32, -1.00, 2.20, 2.80]]
const ONE := [
	[-0.09, 0.09, 6.42, 6.62, 0.0, 0.34], [-0.07, 0.07, 6.10, 6.34, 0.45, 1.36],
	[-1.13, 1.13, -4.25, 0.58, 0.46, 0.69], [-0.72, 0.72, -4.60, -4.25, 0.56, 1.25], [-0.28, 0.28, -5.00, -4.60, 0.74, 1.15], [-0.96, 0.96, -4.20, -3.62, 0.69, 1.37],
	[-1.05, 1.05, -3.00, 2.00, 2.13, 2.19], [-0.31, 0.31, -1.30, -1.00, 2.60, 2.80], [-0.68, 0.68, -1.00, 1.60, 2.19, 2.94], [-0.50, 0.50, 1.60, 2.60, 2.15, 2.66],
	[0.74, 1.40, -0.70, 2.12, 2.21, 2.91], [-1.40, -0.74, -0.70, -0.02, 2.21, 2.91], [-1.40, -0.74, 1.25, 2.12, 2.21, 2.91], [-1.42, -0.74, -0.02, 1.25, 2.205, 2.235], [-1.26, -0.74, -0.02, 1.25, 2.87, 2.93],
	[-1.14, 1.14, 0.50, 2.00, 0.50, 2.15], [-0.76, 0.76, 2.00, 2.90, 0.82, 2.17], [-0.46, 0.46, 2.90, 4.20, 1.12, 2.08], [-0.34, 0.34, 4.20, 6.00, 1.26, 2.00], [-0.25, 0.25, 6.00, 7.60, 1.42, 1.96],
	[-2.17, 2.17, 7.02, 7.84, 1.43, 1.52],
	[-3.18, -2.74, -0.96, 0.46, 1.05, 1.49], [1.88, 2.32, -0.96, 0.46, 1.05, 1.49], [2.70, 3.22, -0.95, 0.60, 0.90, 1.52], [-2.36, -1.84, -0.95, 0.60, 1.20, 1.52]]

func shapes() -> Array:
	var out := ONE.duplicate()
	for w: Array in BOTH:
		out.append(w)
		out.append([-float(w[1]), -float(w[0])] + w.slice(2))
	return out

func odd_shapes() -> Array:
	# The windshield and the fin.
	return [[Vector3(1.94, 0.94, 0.05), Transform3D(Basis(Vector3.RIGHT, 0.844), Vector3(0, 1.79, -3.47)), true],
		[Vector3(0.22, 2.35, 0.80), Transform3D(Basis(Vector3.RIGHT, 0.611), Vector3(0, 2.75, 8.02)), false]]

const COLOURS := [Color(0.30, 0.345, 0.285), Color(0.30, 0.345, 0.285), Color(0.30, 0.345, 0.285), Color(0.62, 0.53, 0.38), Color(0.125, 0.13, 0.135)]

func colours(seed_: int) -> Array:
	var c: Color = COLOURS[absi(hash([seed_, "attack colour"])) % COLOURS.size()]
	return [c, c.darkened(0.28), c, c.darkened(0.12)]

# The truck's battery would hang under the belly. Here it stands on the floor behind the right front seat.
func _move_battery() -> void:
	var b := get_node_or_null(^"Battery") as Node3D
	if b == null:
		return
	var box := AABB()
	for m: MeshInstance3D in b.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null:
			continue
		var t := m.transform
		var p := m.get_parent()
		while p != b and p is Node3D:
			t = (p as Node3D).transform * t
			p = p.get_parent()
		box = t * m.get_aabb() if box.size == Vector3.ZERO else box.merge(t * m.get_aabb())
	var low := b.transform * Vector3(box.get_center().x, box.position.y, box.get_center().z)
	b.position += Vector3(0.80, 0.705, -2.40) - low
	if b is VehicleMount:
		(b as VehicleMount).base = b.transform
		(b as VehicleMount).update_shapes()

func fittings() -> void:
	_move_battery()
	for q: Array in [["looks.gd", "AttackLooks", "ship"], ["weapons.gd", "HeliWeapons", "heli"]]:
		var s := load(HOME + str(q[0])) as GDScript
		if s == null or not s.can_instantiate():
			continue
		var w := s.new() as Node
		w.name = q[1]
		w.set(q[2], self)
		add_child(w)

func _guns() -> Array:
	var w := get_node_or_null(^"HeliWeapons")
	return w.get("guns") if w else []

func hand_targets(character: Node) -> Array:
	var i := seat_of(character)
	for g: Variant in _guns() if i in [2, 3] else []:
		if is_instance_valid(g) and i in (g.get("o").seats as Array):
			return g.call("hands")
	return super(character)

# At a gun you look out over it, from whichever side you got in.
func _apply_seats(now: Array) -> void:
	var was: Array = occupants.duplicate()
	super(now)
	for i: int in [2, 3]:
		var who: Variant = occupants[i] if i < occupants.size() else null
		if is_instance_valid(who) and who is Node and (who as Node).is_in_group(&"player") and who.get("remote") != true and not (i < was.size() and is_same(was[i], who)):
			who.set("yaw", 0.0)
			who.set("pitch", -0.10)

# ---------- the doors ----------

# The game makes every door turn. Two of these slide, and the game has an opening that does that.
func _add_opening(d: Array) -> void:
	super(d)
	if d.size() < 3 or not str(d[2]).to_lower() in ["rldoor", "rrdoor"]:
		return
	var o := get_node_or_null(NodePath(str(d[2]).capitalize().replace(" ", ""))) as VehicleOpening
	if o == null or not ResourceLoader.exists(SLIDE):
		return
	var s := load(SLIDE) as GDScript
	if s == null or not s.can_instantiate():
		return
	var had := {}
	for p: Dictionary in o.get_property_list():
		if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			had[p.name] = o.get(p.name)
	o.set_script(s)
	for k: String in had:
		o.set(k, had[k])
	var side := signf(o.base.origin.x)
	var shut := o.base
	o.set("open_xf", shut.translated(Vector3(side * SLID.x, 0, SLID.z)))
	o.set("mid_xf", shut.translated(Vector3(side * SLID.x, 0, 0.05)))
	o.set("mid_t", 0.14)
	o.swing_speed = 1.3
	o.handle = Vector3(side * 0.03, 1.16, 0.16)
	o.pose()

func door_open(left: bool, front: bool) -> bool:
	var o := get_node_or_null(NodePath(("Fl" if left else "Fr") + "door" if front else ("Rl" if left else "Rr") + "door")) as VehicleOpening
	return o == null or not o.mounted or o.amount > 0.3

func through_doorway(lfrom: Vector3, ldir: Vector3, t: float) -> bool:
	if _look_box(null).grow(-0.05).has_point(lfrom):
		return true
	var side := signf(lfrom.x)
	if absf(ldir.x) < 0.05 or side == 0.0:
		return false
	var k := (side * SIDE - lfrom.x) / ldir.x
	if k < 0.0 or k > t + 0.1:
		return false
	var at := lfrom + ldir * k
	if at.y < 0.66 or at.y > 2.04:
		return false
	if at.z > -3.58 and at.z < -2.38:
		return door_open(side < 0.0, true)
	return at.z > -1.58 and at.z < 0.18 and door_open(side < 0.0, false)

# In the back everybody goes out at the side he sits on, or at the other one if that's open and this one isn't.
func own_door(seat: int) -> int:
	var at := hips()
	if seat < 0 or seat >= at.size():
		return -1
	var left: bool = (at[seat] as Vector3).x < 0.0
	if seat > 1 and not door_open(left, false) and door_open(not left, false):
		left = not left
	return openings.find(get_node_or_null(NodePath(("Fl" if left else "Fr") + "door" if seat < 2 else ("Rl" if left else "Rr") + "door")))

func _add_seats(sits: Array[Vector3], steer_node: Node3D) -> void:
	super(sits, steer_node)
	# Where you stand when you get out: beside your door and not under a wing among the rockets.
	for i in hips().size():
		var s := get_node_or_null(NodePath("Seat%d" % i)) as VehicleSeat
		if s == null:
			continue
		var side := signf((hips()[i] as Vector3).x)
		var out := PackedVector3Array()
		for x: float in [side, -side]:
			for q: Vector2 in ([Vector2(1.75, -3.0), Vector2(1.95, -3.5), Vector2(1.9, -2.6)] if i < 2 else [Vector2(1.65, -1.25), Vector2(1.9, -1.5), Vector2(2.3, -1.5)]):
				out.append(Vector3(x * q.x, 0.0, q.y))
		out.append(Vector3(0, 3.0, 1.0))
		s.exits = out
