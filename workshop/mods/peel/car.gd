extends "res://addons/tld_items/tld_car.gd"
# The Peel P50. Under the skin it's one of the game's own cars with a moped engine, so driving, saving, lights, paint, fuel,
# taking parts off and playing together all work the way they do everywhere else. Only what's different is in here.

const Body := preload("body.gd")
const AHEAD_OF := "res://addons/tld_items/tld_car_ahead.gd"      # the game gets the bodies of cars ready before it needs them
const DONOR := "res://assets/items/cars/full/targonca_full/targonca_full.tscn"
const KILOS := 150.0
const TOP := 65.0          # km/h
const POWER := 7500.0
# For its own engine, 6500 rpm at the most. It changes up at about 14, 25 and 38 km/h, and 65 is near the end of the fourth.
const GEARS := [22.0, 12.5, 8.2, 5.6]
const REVS := 6500.0

static var _shell: PackedScene
var _needle: Node3D
var _shown := 0.0
var _door: VehicleOpening
var _soft_spring := 0.0
var _soft_damping := 0.0
var _in_hand := false
var _safe := 0.0            # how much longer it's nobody's accident
var _look := 0.0
var _still := 0.0

static func at(x: float, y: float, z: float) -> Vector3:
	return Body.at(x, y, z)

func _init() -> void:
	kind = "targonca_full"

# While you drive, the game builds the cars further on bit by bit. This one is made out of another car, so it has to be finished in one go.
func put_up(parent: Node3D, at: Transform3D) -> void:
	transform = parent.global_transform.affine_inverse() * at
	parent.add_child(self)

func _build() -> void:
	if Body.donor == null:
		Body.donor = load(DONOR)
		var n := Node3D.new()
		n.set_script(Body)
		_shell = PackedScene.new()
		_shell.pack(n)
		n.free()
	# What the game is reading in the background just now is taken first, and ordered again afterwards. Else it would hand us the other car.
	var orders := 0
	while orders < 8 and ResourceLoader.load_threaded_get_status(DONOR) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_get(DONOR)
		orders += 1
	# The game builds a car from this file, so for a moment the file is the Peel.
	_shell.take_over_path(DONOR)
	var ahead := load(AHEAD_OF) as GDScript if ResourceLoader.exists(AHEAD_OF) else null
	var spare: Variant = ahead.call("take", DONOR) if ahead else null      # the other car's body, if the game has one ready
	super()
	if is_instance_valid(spare) and ahead.get("_made") is Dictionary:
		(ahead.get("_made") as Dictionary)[DONOR] = spare
	Body.donor.take_over_path(DONOR)
	for i in orders:
		ResourceLoader.load_threaded_request(DONOR)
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
	visibility_changed.connect(_pocket)

func _rear_driven() -> bool:
	return true

# What the forklift hasn't got: a handbrake lever and a gear stick.
func _note_driver(body: Node3D) -> void:
	var b: Dictionary = (works.get("base") as Dictionary).duplicate()
	b["handbrake_hand"] = "HandBrakeRot/HandBrake/HandBrakeHandPos"
	b["gears"] = GEARS.map(func(r: float) -> Array: return [r, "", ""])
	works.set("base", b)
	var h := body.get_node(^"HandBrakeRot/HandBrake") as Node3D
	h.set_meta(&"tld_path", "HandBrakeRot/HandBrake")
	(works.get("_pedals") as Array).append([h, h.transform, [1, 0, 0], 28.0, "handbrake", false, 0.0])
	var s := body.get_node(^"Transmission") as Node3D
	s.set_meta(&"tld_path", "Transmission")
	works.set("_stick", s)
	works.set("_stick_from", s.transform)
	var g: Array = works.get("_gear_at")
	for a: Array in [[-1.0, 0.0, -0.25], [0.0, 0.0, 0.0], [1.0, 0.18, 0.0], [2.0, -0.18, 0.0], [3.0, 0.18, 0.22], [4.0, -0.18, 0.22]]:
		g.append([a[0], s.transform * Transform3D(Basis.from_euler(Vector3(-a[1], 0.0, a[2])), Vector3.ZERO)])
	super(body)
	_gears()

func legs_setup() -> Dictionary:
	var out := super()
	out.erase("two_pedals")
	return out

func _tune(n: int, com: Node3D) -> void:
	super(n, com)
	base_mass = KILOS
	brake_force = KILOS * 8.0
	var each := KILOS / 3.0
	suspension_length = 0.16
	suspension_rest = 0.112
	spring = each * 9.8 / (suspension_length - suspension_rest)
	damping = 0.9 * 2.0 * sqrt(spring * each)
	_soft_spring = spring
	_soft_damping = damping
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
	_gears()

# Other engines turn slower and go faster. The gears are cut so that the fourth always ends a little above the top speed.
func _gears() -> void:
	if works == null or not (works.get("base") as Dictionary).has("handbrake_hand"):
		return
	var top_revs := float((works.get("engine_info") as Dictionary).get("max_rpm", REVS))
	var k := top_revs / REVS * (TOP / 3.6) / maxf(max_speed, 5.0)
	var b: Dictionary = works.get("base")
	b["gears"] = GEARS.map(func(r: float) -> Array: return [r * k, "", ""])
	b["shift"] = [top_revs * 0.4, top_revs * 0.8]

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

func _physics_process(dt: float) -> void:
	var held := has_meta(&"carried_by") or _held_by_other()
	if _in_hand and not has_meta(&"carried_by") and not _remote:
		# Out of your hands it doesn't fly across the desert.
		linear_velocity = linear_velocity.limit_length(5.0)
		angular_velocity = angular_velocity.limit_length(2.0)
	_in_hand = has_meta(&"carried_by")
	# The game only lets go of the roof it stood on when you drive off. Without this it flew back up there after a throw.
	if has_meta(&"on_deck") and (held or has_meta(&"grabbed_by") or has_meta(&"tld_slot_saved")):
		leave_deck()
	if not _remote and not freeze and gravity_scale == 0.0 and not has_meta(&"on_deck"):
		gravity_scale = 1.0
	# Swinging it around isn't a car running somebody over, and putting it down isn't a crash.
	_safe = 2.5 if held else maxf(_safe - dt, 0.0)
	if (_safe > 0.0) == is_in_group(&"tld_cars"):
		if _safe > 0.0:
			remove_from_group(&"tld_cars")
			set_meta(&"glovebox_soft", true)
		else:
			add_to_group(&"tld_cars")
			remove_meta(&"glovebox_soft")
	_look -= dt
	if _look <= 0.0:
		_look = 0.1
		# Harder springs while there's the nose of a trailer on the back.
		var k := 2.4 if _pulls() else 1.0
		spring = _soft_spring * k
		damping = _soft_damping * sqrt(k)
		_ride()
	super(dt)
	if _away:
		_pocket()
	# On a roof or a trailer it goes along with that, also sideways, and its wheels don't roll. For the game that was one long skid.
	var rides := held or _away or has_meta(&"on_deck")
	for w in wheels:
		if rides or driver() == null and w.contact and w.ground_body is Vehicle:
			w.contact = false
			w.slip = 0.0
			w.wheelspin = 0.0
			w.speed = 0.0
	_mind_glass(dt)

func leave_deck() -> void:
	super()
	if _remote:
		gravity_scale = 0.0     # another player moves it now

var _away := false
var _layers := []

# In your pocket. The game makes the car itself pass through everything, but not the parts of it that people and things stand on.
func _pocket() -> void:
	var away := has_meta(&"tld_slot_saved") and not visible
	if away:
		for o: CollisionObject3D in find_children("*", "CollisionObject3D", true, false):
			if o.collision_layer != 0:
				if not _layers.any(func(l: Array) -> bool: return is_same(l[0], o)):
					_layers.append([o, o.collision_layer])
				o.collision_layer = 0
	elif _away:
		for l: Array in _layers:
			if is_instance_valid(l[0]):
				(l[0] as CollisionObject3D).collision_layer = l[1]
		_layers.clear()
		for b: Node3D in [ghost, cargo]:
			if b:
				b.global_transform = global_transform
	_away = away

# ---------- the windows ----------

var _calm := 0.0            # how long nothing that happens to it counts as a crash
var _who_sat: Variant
var _door_at := 0.0
var _fast := 0.0
var _jump := 0.0
var _was_v := Vector3.ZERO
var _glass_t := 0.0
var _broken := -1

# Getting in, shutting the door or putting it down never breaks the glass, whatever that does to something this light.
# When windows do break, log.txt gets a line about how.
func _mind_glass(dt: float) -> void:
	var who: Variant = driver()
	var door := _door.amount if is_instance_valid(_door) else 0.0
	if not is_same(who, _who_sat) or absf(door - _door_at) > 0.001 or _safe > 0.0:
		_calm = 1.5
	_who_sat = who
	_door_at = door
	_calm -= dt
	_jump = maxf(_jump * (1.0 - dt), (linear_velocity - _was_v).length() * 3.6)
	_fast = maxf(_fast * (1.0 - dt), linear_velocity.length() * 3.6)
	_was_v = linear_velocity
	var sc := get_tree().current_scene
	var glass := sc.get_node_or_null(^"Glass") if sc else null
	if glass == null:
		return
	if _calm > 0.0 and (absf(throttle_input) < 0.05 or _fast < 25.0):
		var crash := glass.get_node_or_null(^"Crash")
		if crash and crash.get("_was") is Dictionary:
			(crash.get("_was") as Dictionary).erase(get_instance_id())
	_glass_t -= dt
	if _glass_t > 0.0:
		return
	_glass_t = 0.25
	var mine := str(sc.get_path_to(self)) + "|"
	var state: Dictionary = glass.get("_state")
	var n := 0
	for k: String in state:
		if k.begins_with(mine) and int((state[k] as Array)[0]) >= 2:
			n += 1
	if n > _broken and _broken >= 0:
		var g := get_node_or_null(^"/root/Glovebox")
		if g:
			var near := get_tree().get_nodes_in_group(&"vehicle").filter(func(o: Node) -> bool: return o != self and o is Node3D and (o as Node3D).global_position.distance_to(global_position) < 6.0).map(func(o: Node) -> String: return str(o.name))
			var it: Node = who.get_node_or_null(^"Interactor") if who is Node and is_instance_valid(who) else null
			g.call("say", "[Peel] %d of its windows broke. Fastest just now %.0f km/h, biggest jolt %.0f km/h. %s, door %.2f, %s, weighs %.0f, holding %s, cars near: %s." % [n - maxi(_broken, 0), _fast, _jump,
				"somebody in it" if who else "nobody in it", door, "door or seat used just before" if _calm > 0.0 else "nothing used just before", mass, str(it.get("held")) if it else "nothing", near])
	_broken = n

# Standing on a trailer or a truck, it stays where it is, like everything else you put there.
func _ride() -> void:
	if _remote or freeze or has_meta(&"on_deck") or has_meta(&"carried_by") or driver() != null or absf(throttle_input) > 0.05:
		_still = 0.0
		return
	var com := global_transform * center_of_mass
	var q := PhysicsRayQueryParameters3D.create(com, com + Vector3.DOWN * 1.2, Layers.WORLD | Layers.VEHICLES)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var on: Variant = hit.get("collider")
	if not on is Vehicle or (on as Vehicle).freeze or on.has_meta(&"carried_by"):
		_still = 0.0
		return
	var calm := (linear_velocity - (on as Vehicle).point_velocity(com)).length() < 0.6 and (angular_velocity - (on as Vehicle).angular_velocity).length() < 0.6
	_still = _still + 0.1 if calm else 0.0
	if _still >= 0.3:
		_still = 0.0
		enter_deck(on)
