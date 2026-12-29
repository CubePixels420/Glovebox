extends "res://addons/tld_items/tld_car.gd"
# The Peel P50. Under the skin it's one of the game's own cars with a moped engine, so driving, saving, lights, paint, fuel,
# taking parts off and playing together all work the way they do everywhere else. Only what's different is in here.

const Body := preload("body.gd")
const DONOR := "res://assets/items/cars/full/targonca_full/targonca_full.tscn"
const KILOS := 150.0
const TOP := 65.0          # km/h
const POWER := 7500.0
const GEARS := [[21.0, "", ""], [12.0, "", ""], [7.2, "", ""]]

static var _shell: PackedScene
var _needle: Node3D
var _shown := 0.0
var _door: VehicleOpening

static func at(x: float, y: float, z: float) -> Vector3:
	return Body.at(x, y, z)

func _init() -> void:
	kind = "targonca_full"

func _build() -> void:
	if Body.donor == null:
		Body.donor = load(DONOR)
		var n := Node3D.new()
		n.set_script(Body)
		_shell = PackedScene.new()
		_shell.pack(n)
		n.free()
	# The game builds a car from this file, so for a moment the file is the Peel.
	_shell.take_over_path(DONOR)
	super()
	Body.donor.take_over_path(DONOR)
	_after()

func _after() -> void:
	grip = 1.15
	side_grip = 0.95
	max_steer = 0.6
	steer_speed = 2.4
	power_oversteer = false
	var door := get_node_or_null(^"Fldoor") as VehicleOpening
	if door:
		door.open_angle = 1.85
		door.exact_aim = false
		_door = door
	# Nobody needs a lift for this one.
	use_picks_up = false
	carry_distance = 1.5
	_needle = get_node_or_null(^"Body/Needle")

func _rear_driven() -> bool:
	return true

# What the forklift hasn't got: a handbrake lever and a gear stick.
func _note_driver(body: Node3D) -> void:
	var b: Dictionary = (works.get("base") as Dictionary).duplicate()
	b["handbrake_hand"] = "HandBrakeRot/HandBrake/HandBrakeHandPos"
	b["gears"] = GEARS
	works.set("base", b)
	var h := body.get_node(^"HandBrakeRot/HandBrake") as Node3D
	h.set_meta(&"tld_path", "HandBrakeRot/HandBrake")
	(works.get("_pedals") as Array).append([h, h.transform, [1, 0, 0], 28.0, "handbrake", false, 0.0])
	var s := body.get_node(^"Transmission") as Node3D
	s.set_meta(&"tld_path", "Transmission")
	works.set("_stick", s)
	works.set("_stick_from", s.transform)
	var g: Array = works.get("_gear_at")
	for a: Array in [[-1.0, 0.0, -0.25], [0.0, 0.0, 0.0], [21.0, 0.18, 0.0], [12.0, -0.18, 0.0], [7.2, 0.18, 0.22]]:
		g.append([a[0], s.transform * Transform3D(Basis.from_euler(Vector3(-a[1], 0.0, a[2])), Vector3.ZERO)])
	super(body)

func legs_setup() -> Dictionary:
	var out := super()
	out.erase("two_pedals")
	return out

func _tune(n: int, com: Node3D) -> void:
	super(n, com)
	base_mass = KILOS
	brake_force = KILOS * 8.0
	var each := KILOS / 3.0
	# Stiff enough to carry the nose of a trailer.
	suspension_length = 0.12
	suspension_rest = 0.098
	spring = each * 9.8 / (suspension_length - suspension_rest)
	damping = 0.7 * 2.0 * sqrt(spring * each) * 0.6
	third_person_distance = 3.0
	third_person_height = 0.9

func _engine() -> void:
	super()
	var em: VehicleMount = works.get("engine_mount") if works else null
	if em == null or str(em.get_meta(&"engine_kind", kind)) == str(em.get_meta(&"engine_own", kind)):
		max_speed = TOP / 3.6
		top_speed = max_speed * 50.0
		engine_power = POWER
		engine_force = KILOS * 3.4
		air_drag = 0.35
	else:
		# Whatever else somebody bolts in here, the tyres can't do more than this.
		engine_force = minf(engine_force, KILOS * 9.0)
	_base_force = engine_force
	_base_power = engine_power

func _add_battery() -> void:
	super()
	var b := get_node_or_null(^"Battery") as VehicleMount
	if b == null:
		return
	var P := preload("res://addons/tld_items/car01_parts.gd")
	var box: AABB = P.box_of(b)
	b.basis = Basis()
	b.position = Body.real(0.213, 0.340, -0.306) - box.get_center()
	b.base = b.transform
	b.update_shapes()

# What you bump into and stand on: [left, right, back, front, bottom, top], and "s" for what you can look and reach through.
const WALLS := [
	[-0.36, 0.60, -0.64, 0.64, -0.56, -0.508], [-0.60, -0.36, -0.64, 0.64, -0.55, -0.465], [-0.34, 0.34, 0.60, 0.98, -0.46, -0.05], [-0.60, 0.60, 0.95, 1.05, -0.46, -0.10],
	[-0.55, -0.34, 0.64, 0.95, -0.36, -0.10], [0.34, 0.55, 0.64, 0.95, -0.36, -0.10],
	[0.45, 0.63, -0.60, 0.64, -0.47, 0.10], [0.42, 0.47, -0.55, 0.45, 0.10, 0.64, "s"],
	[-0.60, 0.60, -0.72, -0.60, -0.47, 0.05], [-0.42, 0.42, -0.62, -0.555, 0.05, 0.13], [-0.42, 0.42, -0.62, -0.555, 0.13, 0.45, "s"], [-0.42, 0.42, -0.62, -0.555, 0.45, 0.66],
	[-0.62, -0.42, -0.62, -0.38, -0.47, 0.08], [-0.44, -0.38, -0.57, -0.36, 0.08, 0.64], [-0.62, -0.44, 0.56, 0.66, -0.47, 0.02],
	[-0.41, 0.41, -0.57, 0.36, 0.655, 0.71], [-0.37, 0.37, 0.34, 0.74, -0.06, 0.09, "s"],
]

func _take_shapes(body: Node3D, _doors: Array = []) -> void:
	for o in body.find_children("*", "CollisionObject3D", true, false):
		if is_instance_valid(o) and o.get_parent():
			o.get_parent().remove_child(o)
			o.free()
	var i := 0
	for w: Array in WALLS:
		var a := at(w[0], w[3], w[4])
		var b := at(w[1], w[2], w[5])
		_shape(i, b - a, Transform3D(Basis(), (a + b) * 0.5), w.size() > 6)
		i += 1
	# The windscreen leans back.
	var lo := at(0, 0.64, 0.10)
	var hi := at(0, 0.36, 0.64)
	var d := hi - lo
	_shape(i, Vector3(0.58, d.length(), 0.03), Transform3D(Basis(Vector3.RIGHT, atan2(d.z, d.y)), (lo + hi) * 0.5), true)

func _shape(i: int, size: Vector3, where: Transform3D, see: bool) -> void:
	var c := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size.abs()
	c.shape = b
	c.name = "BodyShape%d" % i
	c.transform = where
	if see:
		c.set_meta(&"see_through", true)
	add_child(c)

func _look_box(_body: Node3D) -> AABB:
	return AABB(at(-0.67, 1.05, -0.58), Vector3(1.34, 1.29, 1.82) * Body.S)

func _process(dt: float) -> void:
	super(dt)
	# With the door open its mirror would be in the way of getting out.
	if _door and not mirrors.is_empty():
		for m in mirrors:
			if is_instance_valid(m) and _door.is_ancestor_of(m):
				m.turnable = _door.amount < 0.3
	if _needle:
		_shown = lerpf(_shown, clampf(absf(forward_speed()) * 3.6, 0.0, 104.0), 1.0 - exp(-8.0 * dt))
		_needle.basis = Basis(Vector3.RIGHT, 0.0997) * Basis(Vector3.UP, deg_to_rad(130.0 - 2.6 * _shown))

# Sitting down with the door open, E is for getting out and not for the mirror on that door.
# From outside the seat would be in the way of the engine, the battery and the radio, they're that close together.
func aim_of(by: Node3D) -> Dictionary:
	var a := super(by)
	if a.get("kind", "") == "mirror" and _door and _door.amount > 0.3 and seat_of(by) >= 0 and _door.is_ancestor_of(mirrors[int(a.index)]):
		return {}
	if a.get("kind", "") == "seat" and seat_of(by) < 0 and by.has_method("aim_ray"):
		var ray: Array = by.call("aim_ray")
		var inv := global_transform.affine_inverse()
		var from: Vector3 = inv * (ray[0] as Vector3)
		var dir := (inv.basis * (ray[1] as Vector3)).normalized()
		var near := 2.5
		for i in mounts.size():
			var m := mounts[i]
			if m.mounted and m.removable and str(m.name) in ["Part_EngineSlot", "Battery", "Part_RadioSlot"] and m.ray_hit(from, dir) < near:
				var t := m.ray_mesh(from, dir)
				if t >= 0.0 and t < near:
					near = t
					a = { kind = "part", index = i }
	return a

# Where there's nothing else to use, F picks up the whole car. Not with somebody in it, and not with a trailer on it.
func can_interact(by: Node) -> bool:
	can_be_picked_up = not occupants.any(func(o: Variant) -> bool: return is_instance_valid(o)) and not _pulls()
	var yes := super(by)
	can_be_picked_up = yes and _last_aim.get("kind", "") == "body"
	return yes

func _pulls() -> bool:
	return get_tree().get_nodes_in_group(&"tld_trailers").any(func(t: Node) -> bool: return is_same(t.get("towed"), self))

# The way in is the door, not a window.
func through_doorway(lfrom: Vector3, _ldir: Vector3, _t: float) -> bool:
	if _look_box(null).grow(-0.05).has_point(lfrom):
		return true
	return lfrom.x < -0.2 and (_door == null or not _door.mounted or _door.amount > 0.3)

# Air bags, spacers and so on that aren't on it don't make it lighter. On a big car nobody notices, on this one it's half of it.
func _apply_mounts(states: Array, sound := false) -> void:
	super(states, sound)
	if has_meta(&"carry_mass"):
		return
	var gone := 0.0
	for m in mounts:
		if not m.mounted and not str(m.part_type).begins_with("glovebox_"):
			gone += m.part_mass
	mass = maxf(base_mass - gone, base_mass * 0.3)
