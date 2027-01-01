extends "res://addons/tld_items/tld_car.gd"
# The helicopter, and what every other kind of helicopter is made from: see kinds.gd. Another kind extends this script and gives other
# answers in the part "what makes it this one". Under the skin it's one of the game's own cars without wheels, so doors, seats, fuel, lights, paint, saving and
# playing together all work the way they do everywhere else. What flies it is in here and in flight.gd.

const AirHeat := preload("res://addons/tld_items/tld_engine_heat.gd")      # how warm it is outside
const Body := preload("body.gd")
const Model := preload("model.gd")
const Flight := preload("flight.gd")
const Hint := preload("hint.gd")
const Wear := preload("wear.gd")
const Fuel := preload("fuel.gd")
const Burn := preload("burn.gd")
const DIR := "res://glovebox/mods/heli/"
const AHEAD_OF := "res://addons/tld_items/tld_car_ahead.gd"      # the game gets the bodies of cars ready before it needs them
const DONOR := "res://assets/items/cars/full/targonca_full/targonca_full.tscn"
const KILOS := 1300.0
const TANK := 120.0          # litres
const FIRST := 45.0          # in the tank of a new one
const DOWN := &"crouch"      # the key you crouch with on foot. Up is the handbrake key of the cars
const ROLL_LEFT := &"heli_roll_left"
const ROLL_RIGHT := &"heli_roll_right"
const EYES := Vector3(0.0, 0.70, 0.04)      # over the hips

static var _shells := {}      # for each kind, the scene its body comes from
static var explodes := true  # the switch in the settings

# ---------- what the others in this folder read ----------

var rotor := 0.0             # how fast the rotor turns, 0 to 1
var collective := 0.0        # -1 down to 1 up
var air_speed := 0.0         # m/s
var height := 0.0            # metres over the ground, under the skids
var starting := false
var stick := Vector2.ZERO    # turn to the right, nose up
var climb := 0.0             # m/s
var hurt := 0.0              # 0 to 1
var broken := false          # the rotor hit something
var landed := true
var brake := false           # the red lever over the seats: the rotor stops dead, in the air too, and then it falls
var hover := false           # position hold, the switch beside that one: with no key pressed it stays over the same spot, also with nobody at the stick
var gyro := true             # the switch over the seats. Off, nothing levels it: it stays how you tilt it, and it can roll over
var bank := 0.0              # to the right, with the arrow keys, only without the gyro
var adrift := false          # its pilot jumped out while it was flying
var _pilot: Variant
var asks := false            # somebody works the controls all the same
var clean := false           # somebody took the rust and the dirt off
var burnt := false           # it came down from high up and there's only a wreck left

var fly: RefCounted
var hint: CanvasLayer
var _needles: RefCounted
var _blades := false
var _bay := AABB()
var _net_rotor := 0.0
var burning: Node3D
var fuel_watch: Node
var harm: Node
var _crank := 0.0

# ---------- what makes it this one ----------

# Its folder. The models come from there.
func home() -> String:
	return DIR

# Where everybody sits: the point between the hips. The first one is the pilot.
func hips() -> Array:
	return Body.HIPS

# Which way they look, for each seat: 0 ahead, PI / 2 to the left.
func turns() -> Array:
	return []

# Everything that has a place or a size. Another kind gives back super().merged({ ... }, true).
#   hub, tail: the middle of the big rotor and of the one at the tail. reach, tail_reach: how long their blades are. sweep: a little less
#   than reach. rpm, tail_rpm: how fast they look. pipe: the end of the exhaust. engine, cooler, radio: where the engine, the radiator and
#   the radio are. com: the centre of mass. hatch: how far the flap on the engine opens, in degrees. cap: 1 fuel cap on the right, -1 left.
#   kilos, tank (litres), carries (kilos on a rope), far (how far away the camera is from outside), room: boxes things can lie in.
#   around: the cabin with its roof, for bumping into people. look: where you can aim at seats. hull: what a rocket can hit.
#   engine_hit, tail_hit: where bullets do harm. over: above this there are only blades. smoke: where it smokes. blast: the middle of it.
#   glow: see glow_places(). shade: how deep the landing lamp looks down.
func sizes() -> Dictionary:
	return { hub = Vector3(0, 3.05, 0), reach = 5.2, sweep = 4.7, rpm = 390.0, tail = Vector3(0.36, 2.10, 6.30), tail_reach = 0.92, tail_rpm = 2085.0, pipe = Vector3(0, 2.36, 1.93), engine = Body.ENGINE,
		cooler = Body.COOLER, radio = Body.RADIO, com = Vector3(0, 1.25, -0.25), hatch = 95.0, cap = 1.0, kilos = KILOS, tank = TANK, carries = 3000.0, far = 12.5,
		room = [AABB(Vector3(-0.80, 0.55, -2.65), Vector3(1.60, 1.35, 2.55))], around = AABB(Vector3(-1.02, 0.0, -3.3), Vector3(2.04, 2.65, 5.3)), look = AABB(Vector3(-0.92, 0.45, -3.25), Vector3(1.84, 1.70, 3.15)),
		hull = HULL, engine_hit = AABB(Vector3(-0.62, 2.02, -0.75), Vector3(1.24, 0.75, 2.85)), tail_hit = AABB(Vector3(-0.30, 1.05, 5.55), Vector3(0.95, 2.35, 1.55)), over = 2.78, smoke = Vector3(0, 2.45, 1.1),
		blast = Vector3(0, 0.95, -0.9), shade = 0.28,
		glow = { bars = [AABB(Vector3(-1.005, 0.045, -1.62), Vector3(0.024, 0.026, 2.85)), AABB(Vector3(0.981, 0.045, -1.62), Vector3(0.024, 0.026, 2.85))],
			lamps = [Vector3(0, 0.44, -2.1), Vector3(0, 0.44, -0.9), Vector3(0, 0.46, 0.4)] } }

# What you bump into and stand on, like SHAPES.
func shapes() -> Array:
	return SHAPES

# Shapes that aren't straight: [size, where it is, can you look through it].
func odd_shapes() -> Array:
	# The front ends of the skids go up.
	return [-1.05, 1.05].map(func(x: float) -> Array: return [Vector3(0.12, 0.07, 0.50), Transform3D(Basis(Vector3.RIGHT, 0.45), Vector3(x, 0.14, -1.79)), false])

# [body, stripe, below the stripe, skids]
func colours(seed_: int) -> Array:
	return Wear.colours(seed_)

# Once everything else is on it: the place for weapons, a winch and the like.
func fittings() -> void:
	pass

var size_: Dictionary = {}      # sizes(), asked once

func _sz(k: String) -> Variant:
	if size_.is_empty():
		size_ = sizes()
	return size_.get(k)

func _init() -> void:
	kind = "targonca_full"
	fly = Flight.new()
	fly.set("heli", self)
	fly.set("HUB", _sz("hub"))
	fly.set("TAIL", _sz("tail"))
	fly.set("SWEEP", _sz("sweep"))
	fly.set("MOST", _sz("carries"))

# While you drive, the game builds the cars further on bit by bit. This one is made out of another car, so it has to be finished in one go.
func put_up(parent: Node3D, at: Transform3D) -> void:
	transform = parent.global_transform.affine_inverse() * at
	parent.add_child(self)

func _build() -> void:
	if Body.donor == null:
		Body.donor = load(DONOR)
	if not _shells.has(home()):
		var n := Node3D.new()
		n.set_script(Body)
		for q: Array in [["dir", home()], ["hips", hips()], ["engine_at", _sz("engine")], ["cooler_at", _sz("cooler")], ["radio_at", _sz("radio")], ["com", _sz("com")], ["cap_out", _sz("cap")]]:
			n.set(q[0], q[1])
		_shells[home()] = PackedScene.new()
		(_shells[home()] as PackedScene).pack(n)
		n.free()
	# The game may be reading that truck in the background just now, for a building further on. Then it would hand the truck to us, and
	# there'd be a helicopter with wheels. So what it has ordered is taken first, and ordered again afterwards.
	var orders := 0
	while orders < 8 and ResourceLoader.load_threaded_get_status(DONOR) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_get(DONOR)
		orders += 1
	# The game builds a car from this file, so for a moment the file is the helicopter.
	(_shells[home()] as PackedScene).take_over_path(DONOR)
	var ahead := load(AHEAD_OF) as GDScript if ResourceLoader.exists(AHEAD_OF) else null
	var spare: Variant = ahead.call("take", DONOR) if ahead else null      # the other car's body, if the game has one ready
	super()
	if is_instance_valid(spare) and ahead.get("_made") is Dictionary:
		(ahead.get("_made") as Dictionary)[DONOR] = spare
	Body.donor.take_over_path(DONOR)
	for i in orders:
		ResourceLoader.load_threaded_request(DONOR)
	_after()

func _ready() -> void:
	super()
	# Around the cabin and not out to the end of the tail, or people beside the tail would be pushed away by thin air.
	_body_box = _sz("around")
	# Where things that lie around ride along: the floor of the cabin with the seats on it, and the luggage room.
	cargo_zones.clear()
	for z: AABB in _sz("room"):
		cargo_zones.append(z)
	if _bay.size != Vector3.ZERO:
		cargo_zones.append(_bay)
	InputSetup.add_action(ROLL_LEFT, [InputSetup.key(KEY_LEFT)])
	InputSetup.add_action(ROLL_RIGHT, [InputSetup.key(KEY_RIGHT)])
	InputSetup.set_label(ROLL_LEFT, "Roll left (gyro off)")
	InputSetup.set_label(ROLL_RIGHT, "Roll right (gyro off)")
	hint = Hint.new()
	hint.name = "Keys"
	hint.set("heli", self)
	add_child(hint)
	_fit_out()
	fittings()

func _after() -> void:
	_ground = 0.0
	handbrake_on = true
	use_picks_up = false
	fuel_cap = _sz("tank")
	if fuel == START_FUEL:
		fuel = FIRST
	for o: VehicleOpening in openings_():
		o.removable = false
		o.open_angle = deg_to_rad(float(_sz("hatch")) if str(o.name) in ["Trunk", "Hood"] else 72.0) * signf(o.open_angle)
	for n: String in Body.APART:
		var p := Model.piece(n, home())
		if p:
			add_child(p)
			for m: Node in p.find_children("*", "MeshInstance3D", true, false):
				m.set_meta(&"tld_no_wear", true)
				m.remove_meta(&"tld_cond")
				(m as MeshInstance3D).visibility_range_end = 0.0
	fuel_watch = Fuel.new()
	fuel_watch.name = "HeliFuel"
	fuel_watch.set("heli", self)
	add_child(fuel_watch)
	burning = Burn.new()
	burning.name = "HeliBurn"
	burning.set("heli", self)
	_place_helper(burning, "burn.gd")
	add_child(burning)
	if FileAccess.file_exists(DIR + "needles.gd"):
		_needles = (load(DIR + "needles.gd") as GDScript).new()
		_needles.call("setup", self, get_node(^"Body"))
	for q: Array in [["wear.gd", "HeliWear"], ["lights.gd", "HeliLights"], ["sound.gd", "HeliSound"], ["wash.gd", "HeliWash"], ["slice.gd", "HeliSlice"], ["harm.gd", "HeliHarm"], ["chutes.gd", "HeliChutes"], ["solid.gd", "HeliSolid"], ["blades.gd", "HeliBlades"], ["gust.gd", "HeliGust"]]:
		if not has(q[0]):
			continue
		var s := load(DIR + str(q[0])) as GDScript
		if s == null or not s.can_instantiate():
			continue
		var n: Variant = s.new()
		if n is Node:
			(n as Node).name = q[1]
			(n as Node).set("ship" if q[0] == "gust.gd" else "heli", self)
			_place_helper(n, q[0])
			add_child(n)
			_blades = _blades or q[0] == "blades.gd"
			if q[0] == "harm.gd":
				harm = n

# Where things are on this kind, for the helpers that have to know.
func _place_helper(n: Object, f: String) -> void:
	var to := {}
	match f:
		"slice.gd":
			to = { HUB = "hub", REACH = "reach", TAIL = "tail", TAIL_REACH = "tail_reach" }
		"sound.gd":
			to = { HUB = "hub", TAIL = "tail", PIPE = "pipe", ENGINE = "engine" }
		"blades.gd":
			to = { RPM = "rpm", TAIL_RPM = "tail_rpm" }
		"harm.gd":
			to = { engine = "engine_hit", tail_at = "tail_hit", smoke_at = "smoke", over = "over" }
		"burn.gd":
			to = { middle = "blast" }
	for k: String in to:
		n.set(k, _sz(to[k]))

static func has(f: String) -> bool:
	return FileAccess.file_exists(DIR + f)

# How old it looks, and the colours it has.
func _apply_wear() -> void:
	var kept := not _cond_saved.is_empty()
	super()
	Wear.style(self, kept)

func _part_of(n: Node) -> String:
	return str(n.get_meta(&"wear_part")) if n.has_meta(&"wear_part") else super(n)

func openings_() -> Array:
	return get_children().filter(func(c: Node) -> bool: return c is VehicleOpening)

# ---------- how it's made ----------

func _rear_driven() -> bool:
	return false

func _tune(n: int, com: Node3D) -> void:
	super(n, com)
	base_mass = _sz("kilos")
	center_of_mass_offset = _sz("com")
	third_person_distance = _sz("far")
	third_person_height = 2.6
	brakes_when_empty = true
	air_drag = 0.0

func _engine() -> void:
	super()
	engine_force = 0.0
	engine_power = 0.0
	_base_force = 0.0
	_base_power = 0.0
	fuel_cap = _sz("tank")

# What you bump into and stand on: [left, right, back, front, bottom, top], and "s" for what you can look and reach through.
const SHAPES := [
	[-1.12, -0.98, -1.58, 1.40, 0.0, 0.09], [0.98, 1.12, -1.58, 1.40, 0.0, 0.09],
	[-0.78, 0.78, -2.75, -0.15, 0.50, 0.65], [-0.62, 0.62, -3.15, -2.70, 0.55, 1.05],
	[-0.64, 0.64, -2.05, 0.43, 2.03, 2.13], [-0.78, 0.78, -2.05, 0.43, 2.00, 2.06], [-0.80, 0.80, -0.14, -0.06, 0.55, 2.10], [-0.66, 0.66, -0.06, 0.43, 0.55, 2.10], [-0.66, 0.66, 0.43, 1.70, 0.55, 1.97],
	[-0.35, 0.35, -0.61, 0.43, 2.12, 2.62], [-0.40, 0.40, 0.43, 1.95, 1.95, 2.09],
	[-0.33, 0.35, 0.43, 1.36, 2.58, 2.62], [0.31, 0.37, 0.43, 1.36, 2.09, 2.60], [-0.30, 0.30, 1.36, 1.80, 2.00, 2.20], [-0.16, 0.16, 1.36, 1.93, 2.20, 2.53],
	[-0.86, -0.78, -0.27, -0.10, 0.60, 2.10], [0.78, 0.86, -0.27, -0.10, 0.60, 2.10],
	[-0.87, -0.80, -1.29, -1.21, 0.60, 2.10], [0.80, 0.87, -1.29, -1.21, 0.60, 2.10],
	[-0.74, 0.74, -2.80, -2.72, 1.05, 1.50, "s"], [-0.70, 0.70, -2.50, -2.42, 1.50, 1.90, "s"],
	[-0.44, 0.44, -2.70, -2.36, 0.90, 1.30],
	[-0.30, 0.30, 1.60, 3.50, 1.50, 2.05], [-0.18, 0.18, 3.50, 6.60, 1.70, 2.06], [-0.05, 0.05, 6.10, 6.90, 1.10, 3.30], [-1.12, 1.12, 5.05, 5.45, 1.86, 1.94]]

func _take_shapes(body: Node3D, _doors: Array = []) -> void:
	for o in body.find_children("*", "CollisionObject3D", true, false):
		if is_instance_valid(o) and o.get_parent():
			o.get_parent().remove_child(o)
			o.free()
	var i := 0
	_bay = _find_bay(body)
	var hole := _bay
	if hole.size != Vector3.ZERO:
		# Open on the left. The wall to the cabin and the one on the right stay.
		hole = AABB(Vector3(-1.3, _bay.position.y, -0.06), Vector3(1.92, _bay.size.y, _bay.end.z + 0.06))
	for w: Array in shapes() + _seat_shapes():
		var a := Vector3(w[0], w[4], w[2])
		var b := Vector3(w[1], w[5], w[3])
		for box: AABB in _around(AABB(a, b - a), hole):
			_box_shape(i, box.size, Transform3D(Basis(), box.get_center()), w.size() > 6)
			i += 1
	for w: Array in odd_shapes():
		_box_shape(i, w[0], w[1], w[2])
		i += 1

	# The engine and the radiator, only while they're in: you look at them through these.
	for q: Array in [["engine_mount", AABB((_sz("engine") as Vector3) + Vector3(-0.22, -0.235, -0.45), Vector3(0.44, 0.44, 0.84))], ["coolant_mount", AABB((_sz("cooler") as Vector3) + Vector3(-0.17, -0.10, -0.05), Vector3(0.53, 0.37, 0.10))]]:
		_box_shape(i, (q[1] as AABB).size, Transform3D(Basis(), (q[1] as AABB).get_center()), true)
		_part_shapes[q[0]] = get_child(-1)
		i += 1

var _part_shapes := {}

func _apply_mounts(states: Array, now := false) -> void:
	super(states, now)
	for k: String in _part_shapes:
		var m := _place(k)
		(_part_shapes[k] as CollisionShape3D).disabled = m == null or m.get("mounted") != true

# The room for luggage behind the left rear door, from the piece that lines it.
func _find_bay(body: Node3D) -> AABB:
	var m := body.get_node_or_null(^"Bay") as MeshInstance3D
	if m == null or m.mesh == null:
		return AABB()
	var b := m.transform * m.get_aabb()
	for c in m.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh:
			b = b.merge(m.transform * (c as MeshInstance3D).transform * (c as MeshInstance3D).get_aabb())
	return b

# What's left of a solid box when there's a hole in it.
static func _around(b: AABB, hole: AABB) -> Array[AABB]:
	var out: Array[AABB] = []
	if hole.size == Vector3.ZERO or not b.intersects(hole):
		return [b]
	var lo := b.position
	var hi := b.end
	for k: int in [2, 1, 0]:
		for far: bool in [false, true]:
			var a := lo
			var e := hi
			if far:
				a[k] = maxf(hole.end[k], lo[k])
			else:
				e[k] = minf(hole.position[k], hi[k])
			if e[k] - a[k] > 0.01:
				out.append(AABB(a, e - a))
		lo[k] = maxf(lo[k], hole.position[k])
		hi[k] = minf(hi[k], hole.end[k])
	return out

func _box_shape(i: int, size: Vector3, where: Transform3D, see: bool) -> void:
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
	return _sz("look")

func _add_seats(_sits: Array[Vector3], _steer_node: Node3D) -> void:
	var at := hips()
	var turned := turns()
	for i in at.size():
		var p: Vector3 = at[i]
		var turn := float(turned[i]) if i < turned.size() else 0.0
		var side := signf(p.x) if absf(p.x) > 0.05 else 1.0
		var seat := VehicleSeat.new()
		seat.name = "Seat%d" % i
		seat.index = i
		seat.title = "Pilot" if i == 0 else "Seat %d" % (i + 1)
		seat.position = p + EYES
		var out: Array[Vector3] = []
		for s: float in [side, -side]:
			for q: Array in [[1.55, 0.1], [1.55, 0.6], [1.95, -0.3], [2.1, 0.8]]:
				out.append(Vector3(s * float(q[0]), 0.0, p.z + float(q[1])))
		out.append(Vector3(0, 2.7, p.z))
		seat.exits = PackedVector3Array(out)
		seat.head_min = Vector3(-0.35, -0.3, -0.45)
		seat.head_max = Vector3(0.35, 0.10, 0.25)
		seat.window_x = 0.80
		seat.enter_look = Vector2(0.0, -0.12)
		seat.cushion_offset = Vector3(0, -0.78, -0.06)
		seat.cushion_size = Vector3(0.46, 0.2, 0.5)
		seat.has_backrest = true
		seat.rotation.y = turn
		if turn != 0.0:
			seat.position = p + Basis(Vector3.UP, turn) * EYES
		add_child(seat)
		var sp := Marker3D.new()
		sp.name = "SitPoint%d" % i
		sp.rotation.y = turn
		add_child(sp)
		sp.position = p
	for q: Array in [["LeftFootRest", "Pedal_L1"], ["RightFoot", "Pedal_L2"]]:
		var m := Marker3D.new()
		m.name = q[0]
		add_child(m)
		var ped := get_node_or_null(NodePath("Body/" + str(q[1]))) as Node3D
		m.position = (ped.position if ped else Vector3(-0.52 if q[0] == "LeftFootRest" else -0.32, 0.72, -2.35)) + Vector3(0, 0.10, 0.10)

func legs_setup() -> Dictionary:
	return { pedals = { gas = "RightFoot", brake = "RightFoot" }, left_rest = "LeftFootRest", floor = (hips()[0] as Vector3).y - 0.35, feel_seat = false,
		sits = range(hips().size()).map(func(i: int) -> String: return "SitPoint%d" % i) }

func hand_targets(character: Node) -> Array:
	if seat_of(character) != 0:
		return []
	var c := get_node_or_null(^"Body/Collective_L") as Node3D
	var s := get_node_or_null(^"Body/Cyclic_L") as Node3D
	if c == null or s == null:
		return []
	return [[c, Vector3(0.0, 0.14, -0.42)], [s, Vector3(0.0, 0.36, -0.03)]]

# Its own sounds are in sound.gd. Of the car's, the doors and the bumps stay.
func _helpers() -> void:
	super()
	for n: String in ["Tracks", "Dust", "Skids", "Exhaust"]:
		var h := get_node_or_null(NodePath(n))
		if h:
			remove_child(h)
			h.queue_free()
	var s := get_node_or_null(^"Sounds")
	for n: String in ["_idle", "_rev", "_starter", "_reverse", "_roll", "_slide", "_skid", "_wet", "_spray", "_brake"] if s else []:
		var p := s.get(n) as AudioStreamPlayer3D
		if p:
			p.unit_size = 0.001
			p.max_distance = 0.01

func engine_sound() -> Dictionary:
	return {}

# The lamp under the nose looks down a little.
func _aim_headlamps() -> void:
	super()
	for s in get_children():
		if s is SpotLight3D and str(s.name).begins_with("HeadLamp"):
			s.rotation.x = -float(_sz("shade"))

# ---------- getting in and out ----------

# In through the door that belongs to the seat, or whichever side you stand on.
func through_doorway(lfrom: Vector3, ldir: Vector3, t: float) -> bool:
	if _look_box(null).grow(-0.05).has_point(lfrom):
		return true
	var side := signf(lfrom.x)
	if absf(ldir.x) < 0.05 or side == 0.0:
		return false
	var k := (side * 0.88 - lfrom.x) / ldir.x
	if k < 0.0 or k > t + 0.1:
		return false
	var at := lfrom + ldir * k
	if at.y < 0.6 or at.y > 2.0 or at.z < -2.5 or at.z > -0.2:
		return false
	return door_open(side < 0.0, at.z < -1.25)

func door_open(left: bool, front: bool) -> bool:
	var o := get_node_or_null(NodePath(("Fl" if left else "Fr") + "door" if front else ("Rl" if left else "Rr") + "door")) as VehicleOpening
	return o == null or not o.mounted or o.amount > 0.3

# The one in the middle of the bench gets out like the others.
func own_door(seat: int) -> int:
	if seat != 3:
		return super(seat)
	for left: bool in [false, true]:
		if door_open(left, false):
			return openings.find(get_node_or_null(^"Rldoor" if left else ^"Rrdoor"))
	return openings.find(get_node_or_null(^"Rrdoor"))

func _apply_seats(now: Array) -> void:
	super(now)
	if hint:
		hint.call("sat", driver())

func can_interact(by: Node) -> bool:
	can_be_picked_up = false
	return super(by)

func inside() -> bool:
	var me := _local_occupant()
	if me == null:
		return false
	var rig := me.get_node_or_null(^"CameraRig")
	return rig == null or not bool(rig.call("is_third_person_view"))

# ---------- the keys ----------

# Space goes up and Ctrl goes down in here. Nothing of what a car does with those keys happens.
func _read_driver() -> void:
	throttle_input = 0.0
	steer_input = 0.0
	gas_input = 0.0
	brake_input = 0.0
	rev_input = 0.0
	hold_brake = 0.0
	by_hand = false
	handbrake_input = landed
	handbrake_on = landed
	if _remote:
		return
	bank = 0.0
	var turn := 0.0
	var nose := 0.0
	var lift := 0.0
	var d := driver()
	if d != null and d.get("remote") != true:
		var intent: Variant = d.get("intent")
		if intent != null:
			turn = float(intent.move.x)
			nose = -float(intent.move.y)
			lift = float(intent.get("jump") == true) - float(intent.get("crouch") == true)
			var fine: Variant = intent.get("lift")      # the driver bot gives it a little or a lot
			if fine is float and lift == 0.0:
				lift = fine
		if d.is_in_group(&"player"):
			if Core.mouse_should_be_captured() and not Core.is_moving_blocked():
				var t := Input.get_axis(STEER_LEFT, STEER_RIGHT)
				var n := Input.get_axis(action_throttle, action_brake)
				var up := Input.get_axis(DOWN, HANDBRAKE) if InputMap.has_action(DOWN) else Input.get_action_strength(HANDBRAKE)
				if acro():
					bank = Input.get_axis(ROLL_LEFT, ROLL_RIGHT)
					if bank != 0.0:      # the arrows steer as well, but not now
						t = _keys(STEER_RIGHT) - _keys(STEER_LEFT)
						turn = 0.0
				turn = t if absf(t) > absf(turn) else turn
				nose = n if absf(n) > absf(nose) else nose
				lift = up if absf(up) > absf(lift) else lift
				_set_horn(horn_button or Input.is_action_pressed(action_horn))
			else:
				_set_horn(horn_button)
		# Like in a car, going somewhere starts it.
		asks = absf(turn) + absf(nose) + absf(lift) > 0.1
		if brake and not broken:
			turn = 0.0
			nose = 0.0
			lift = 0.0
			bank = 0.0
		if (lift > 0.1 or nose < -0.1) and not engine_on and not starter and not broken and _can_run() and has_power() and not _auto_start:
			_auto_start = true
			ignition = true
			starter = true
			_starter_left = 0.0
		elif lift <= 0.1 and nose >= -0.1:
			_auto_start = false
	else:
		_set_horn(horn_button)
	stick = Vector2(clampf(turn, -1.0, 1.0), clampf(nose, -1.0, 1.0))
	collective = clampf(lift, -1.0, 1.0)

# Without the gyro, and with somebody at the stick who wants it that way. The driver bot always flies with it.
func acro() -> bool:
	var d: Variant = driver()
	return not gyro and d != null and (d as Node).is_in_group(&"player")

# One of the steering keys apart from the arrows.
static func _keys(action: StringName) -> float:
	for e: InputEvent in InputMap.action_get_events(action):
		if e is InputEventKey:
			var k := (e as InputEventKey).physical_keycode if (e as InputEventKey).physical_keycode != 0 else (e as InputEventKey).keycode
			if k != KEY_LEFT and k != KEY_RIGHT and Input.is_physical_key_pressed(k):
				return 1.0
	return 0.0

# ---------- the engine ----------

const JET_SRC := "maker:res://glovebox/mods/fast-parts/parts.gd|make_engine:jet"
const FAST_KIND := "car07_full:car07engine1"
const HOT := 128.0           # here it quits, and it wants to cool down before it runs again
const COOL := 100.0

var _too_hot := false
var _had := true

func _place(n: String) -> Node:
	return works.get(n) if works else null

func has_engine() -> bool:
	var m := _place("engine_mount")
	return m == null or m.get("mounted") == true

func engine_src() -> String:
	var m := _place("engine_mount")
	return str(m.get("look_src")) if m else JET_SRC

# How well it lifts: the jet is made for it, the engine of a car gets it off the ground and not much more.
func strength() -> float:
	if not has_engine():
		return 0.0
	var s := engine_src()
	var own := 1.0 if s.contains("make_engine:jet") else 0.75 if s.contains("make_engine:") else 0.45
	return own * (1.0 - 0.6 * oil_weak())

# How much of the heat the radiator takes away, 0 to 1.
func cooling() -> float:
	var m := _place("coolant_mount")
	if m == null:
		return 1.0
	if m.get("mounted") != true:
		return 0.0
	return clampf(coolant / maxf(coolant_cap * 0.2, 0.1), 0.0, 1.0)

# A new one has the jet in it, and water and oil. The others get to know from whoever plays the world.
func _fit_out() -> void:
	var net := get_node_or_null(^"/root/Net")
	if net and net.call("is_online") and not net.call("is_server") or not FileAccess.file_exists("res://glovebox/mods/fast-parts/jet.gd"):
		return
	var m := _place("engine_mount")
	var i := mounts.find(m)
	if m == null or i < 0:
		return
	coolant = coolant_cap * 0.85
	oil = oil_cap * 0.9
	var states: Array = mount_states()
	states[i][2] = JET_SRC
	states[i][3] = FAST_KIND
	_mount_version += 1
	_apply_mounts(states)
	coolant = coolant_cap * 0.85
	oil = oil_cap * 0.9

# It runs on anything that burns.
func _can_run() -> bool:
	return has_engine() and not _too_hot and not has_meta(&"engine_drowned") and not broken and not shot_dead() and fuel > 0.02 and tank_water < (fuel + tank_water) * 0.2

func _engine_sim(dt: float) -> void:
	if driver() == null and not engine_on and not starter:
		ignition = false
	if brake and (engine_on or starter):
		engine_on = false
		starter = false
		_starter_left = 0.0
	if engine_on and not ignition:
		engine_on = false
	if starter and _starter_left > 0.0:
		_starter_left = maxf(_starter_left - dt, 0.0)
		if _starter_left == 0.0 and _crank <= 0.0:
			starter = false
	if starter and ignition and not engine_on and has_power():
		cranking = 0.5
		_crank += dt
		if _crank > 1.8:
			starter = false
			engine_on = _can_run()
			_crank = 0.0
	else:
		cranking = 0.0
		_crank = 0.0
		if engine_on:
			starter = false
	if engine_on and not _can_run():
		engine_on = false
	starting = starter or engine_on and rotor < 0.95 and not broken
	fuel_rate = 0.0
	if engine_on:
		# 0.6 litres a minute standing, up to 2.2 when it works hard.
		var used := minf((0.6 + 1.0 * rotor + 0.6 * maxf(collective, 0.0)) / 60.0 * dt, fuel)
		fuel_oil = maxf(fuel_oil - used * _oil_share(), 0.0)
		fuel_diesel = maxf(fuel_diesel - used * _diesel_share(), 0.0)
		fuel = maxf(fuel - used, 0.0)
		fuel_rate = used / maxf(dt, 0.0001)
	var took := cooling()
	var to := 82.0 + 14.0 * maxf(collective, 0.0) + 28.0 * hurt + 62.0 * (1.0 - took) if engine_on else float(AirHeat.air)
	engine_temp = lerpf(engine_temp, to, 1.0 - exp(-dt / (90.0 if not engine_on else lerpf(60.0, 14.0, took) if to > engine_temp else 14.0)))
	boiling = 0.0
	if engine_temp > 110.0 and coolant > 0.0 and _place("coolant_mount") and took > 0.0:
		boiling = clampf((engine_temp - 110.0) / 25.0, 0.0, 1.0)
		coolant = maxf(coolant - 0.01 * boiling * dt, 0.0)
	if engine_temp > HOT:
		_too_hot = true
	elif engine_temp < COOL:
		_too_hot = false
	var there := has_engine()
	if there and not _had and harm:
		harm.call("mend")            # another engine, so the holes in the old one are gone
	_had = there
	rpm = rotor * 6000.0

func gauge(n: String) -> float:
	match n:
		"rotor":
			return rotor
		"speed":
			return air_speed * 3.6
		"height":
			return maxf(height, 0.0)
		"fuel":
			return (fuel + tank_water) / maxf(fuel_cap, 1.0)
		"temp":
			return engine_temp
		"climb":
			return climb
	return 0.0

# ---------- every step ----------

# The game holds back a car that shoots up into the air. This one is meant to.
func _not_flung() -> void:
	pass

func _physics_process(dt: float) -> void:
	super(dt)
	if napping or step_dt <= 0.0:
		return
	_mind_pilot()
	fly.call("step", step_dt)

# Changing seats is all right, then it comes down by itself. Standing up in the back is too, then it holds its position. With nobody left
# who flew it, it's lost, unless it was told to stay where it is.
func _mind_pilot() -> void:
	var d: Variant = driver()
	if d != null or landed:
		adrift = false
		_pilot = d
	elif not adrift and _pilot != null:
		if not is_instance_valid(_pilot) or not occupants.has(_pilot):
			if not hover and is_instance_valid(_pilot) and keeps_rider((_pilot as Node3D).global_position) and engine_on and not broken:
				var l := get_node_or_null(^"HeliLights")
				if l:
					l.call("hold", true)
			adrift = not hover
			_pilot = null
	if adrift and not _remote and (engine_on or starter):
		engine_on = false
		starter = false
		ignition = false

# Nothing holds it straight any more.
func lost() -> bool:
	return adrift or shot_dead()

func _may_nap() -> bool:
	return super() and rotor <= 0.01

func _may_sleep() -> bool:
	return landed and rotor <= 0.01 and not engine_on and super()

# Where the tubes of the underglow go: one along the inside of each skid, and one across under the belly, front and back.
func glow_places() -> Dictionary:
	return _sz("glow")

# ---------- standing up ----------

# The floor somebody can walk on in a crouch, in the helicopter's measures. Nothing when there's no room, like in the first one.
func aisle() -> AABB:
	return AABB()

# In the air you get up and not out. Out is through an open door, on your own feet.
func exit_position(seat: int) -> Vector3:
	if aisle().size != Vector3.ZERO and not landed and height > 1.0 and global_basis.y.y > 0.6:
		var at := _stand_by(seat)
		var who: Variant = _leaving.get(seat)
		if at.is_finite():
			if is_instance_valid(who):
				(who as Node).set(&"exit_low", true)
			return at
	return super(seat)

# The free place nearest to the seat.
func _stand_by(seat: int) -> Vector3:
	var all := hips()
	var from: Vector3 = all[clampi(seat, 0, all.size() - 1)]
	var a := aisle()
	var spots: Array[Vector3] = []
	for i in 9:
		for j in 7:
			spots.append(a.position + Vector3(a.size.x * i / 8.0, 0.03, a.size.z * j / 6.0))
	spots.sort_custom(func(p: Vector3, q: Vector3) -> bool: return Vector2(p.x - from.x, p.z - from.z).length_squared() < Vector2(q.x - from.x, q.z - from.z).length_squared())
	var s := CapsuleShape3D.new()
	s.radius = 0.38
	s.height = 1.06
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = s
	q.collision_mask = Layers.VEHICLES | Layers.PROPS | Layers.CHARACTERS
	var skip: Array[RID] = []
	for o: Variant in occupants + _leaving.values():
		if is_instance_valid(o) and o is CollisionObject3D:
			skip.append((o as CollisionObject3D).get_rid())
	q.exclude = skip
	# Between two steps the physics is already a bit further on than what you see.
	var st := PhysicsServer3D.body_get_direct_state(get_rid())
	var now := (st.transform if st else global_transform).orthonormalized()
	for p in spots:
		q.transform = now * Transform3D(Basis(), p + Vector3(0, 0.58, 0))
		if get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			return global_transform.orthonormalized() * p
	return Vector3.INF

# Whoever stands in the cabin goes along with it, however it moves.
func keeps_rider(at: Vector3) -> bool:
	if aisle().size == Vector3.ZERO:
		return super(at)
	var room: Array = _sz("room")
	return (room[0] as AABB).grow(0.08).has_point(global_transform.affine_inverse() * at)

# You don't walk through the seats.
func _seat_shapes() -> Array:
	var out := []
	if aisle().size == Vector3.ZERO:
		return out
	var low := aisle().position.y
	for p: Vector3 in hips():
		out.append([p.x - 0.23, p.x + 0.23, p.z - 0.24, p.z + 0.26, low, p.y + 0.16, "s"])
	return out

# Things you let go of in here stay right there.
func holds_at(p: Vector3) -> bool:
	return cargo_zones.any(func(z: AABB) -> bool: return z.grow(0.12).has_point(p))

# High up nobody needs the ground to be there yet.
func _wait_for_ground() -> void:
	if _load_hold <= 0.0 and not landed and (_terrain == null or not is_instance_valid(_terrain) or not _terrain.has_collision_at(global_position, 3.5)):
		if _terrain == null or not is_instance_valid(_terrain):
			_terrain = get_tree().get_first_node_in_group(&"alapok_terrain")
		if _terrain_wait or _under_hold:
			_terrain_wait = false
			_under_hold = false
			freeze = false
		return
	super()

func set_remote(remote: bool) -> void:
	super(remote)
	fly.call("calm", 0.6)

func on_origin_shift(offset: Vector3) -> void:
	super(offset)
	fly.call("shifted", offset)

func break_rotor(why: String) -> void:
	if broken or _remote:
		return
	broken = true
	engine_on = false
	ignition = false
	starter = false
	hurt = maxf(hurt, 0.6)
	var g := get_node_or_null(^"/root/Glovebox")
	if g:
		g.call("say", "[Helicopter] The rotor broke: %s. %.0f km/h, %.0f m up." % [why, linear_velocity.length() * 3.6, height])

func has_power() -> bool:
	return not burnt and super()

# From high up into the ground. Only whoever moves it says so, so it happens once.
func explode(why: String) -> void:
	if burnt or _remote or not explodes:
		return
	break_rotor(why)
	burnt = true
	broken = true
	hurt = 1.0
	rotor = 0.0
	engine_on = false
	starter = false
	ignition = false
	fuel = 0.0
	fuel_oil = 0.0
	fuel_diesel = 0.0
	fly.call("calm", 1.5)
	burning.call("explode")

# From the guns.
func shot_at(at: Vector3, dir: Vector3) -> void:
	if harm and not burnt:
		harm.call("shot", at, dir)

# A grenade (0) or a rocket (1) went off. A rocket on it or right beside it is the end, a grenade has to be closer.
const HULL := [AABB(Vector3(-0.95, 0.4, -3.3), Vector3(1.9, 2.35, 5.4)), AABB(Vector3(-0.35, 1.2, 2.0), Vector3(0.7, 1.4, 5.0))]
func blown(at: Vector3, what: int) -> void:
	if burnt or _remote:
		return
	var a := to_local(at)
	var d := INF
	for b: AABB in _sz("hull"):
		d = minf(d, a.distance_to(a.clamp(b.position, b.end)))
	d /= 1.0 if what == 1 else 0.55
	if d < 2.2:
		if explodes:
			explode("a rocket" if what == 1 else "a grenade")
		else:
			break_rotor("a rocket" if what == 1 else "a grenade")
	elif d < 4.5:
		hurt = minf(hurt + 0.45, 1.0)
		if harm:
			harm.call("hit_hard", 6)

func shot_dead() -> bool:
	return harm != null and bool(harm.call("dead"))

# Its music is meant to be heard on the ground.
func music_reach() -> float:
	return 4.0

# New blades. Whoever moves the helicopter does it, and that's the pilot.
func mend_it() -> void:
	if _remote or burnt:
		return
	broken = false
	if harm:
		harm.call("mend")
	hurt = 0.0
	rotor = 0.0
	engine_on = false
	starter = false
	if tipped():
		flip_upright()
	landed = true
	fly.call("calm", 2.0)

func tipped() -> bool:
	return global_basis.y.y < 0.6

func _process(dt: float) -> void:
	super(dt)
	if _remote:
		rotor = lerpf(rotor, _net_rotor, 1.0 - exp(-dt * 4.0))
		starting = cranking > 0.0 or engine_on and rotor < 0.95
	if _needles:
		_needles.call("show_it", dt)
	if not _blades:
		for q: Array in [[^"Rotor", Vector3.UP, 24.0], [^"TailRotor", Vector3.RIGHT, 60.0]]:
			var n := get_node_or_null(q[0]) as Node3D
			if n:
				n.rotate_object_local(q[1], float(q[2]) * rotor * dt)
	_look_broken()

var _seen_broken := false

# Two of its blades are gone and the third one is bent.
func _look_broken() -> void:
	if broken == _seen_broken:
		return
	_seen_broken = broken
	var r := get_node_or_null(^"Rotor") as Node3D
	for i in 8:
		var b := r.find_child("Blade_%d" % (i + 1), true, false) as Node3D if r else null
		if b == null:
			break
		if not b.has_meta(&"whole"):
			b.set_meta(&"whole", b.transform)
		var w: Transform3D = b.get_meta(&"whole")
		b.transform = w.scaled_local(Vector3(0.22 + 0.14 * (i % 3), 1, 0.22 + 0.14 * (i % 3))) if broken else w

# ---------- for the save and for the others ----------

func save_data() -> Dictionary:
	var d := super()
	d["heli"] = { rotor = rotor, hurt = hurt, broken = broken, landed = landed, burnt = burnt, clean = clean }
	return d

func load_data(data: Dictionary) -> void:
	super(data)
	if not "Part_CoolantSlot" in data.get("part_names", []):      # saved before it had a radiator
		coolant = coolant_cap * 0.85
		oil = oil_cap * 0.9
	_had = has_engine()
	fuel_cap = _sz("tank")
	var h: Variant = data.get("heli")
	if h is Dictionary:
		rotor = clampf(float(h.get("rotor", 0.0)), 0.0, 1.0)
		hurt = clampf(float(h.get("hurt", 0.0)), 0.0, 1.0)
		broken = h.get("broken", false) == true
		landed = h.get("landed", true) == true
		clean = h.get("clean", false) == true
		if h.get("burnt", false) == true:
			burnt = true
			broken = true
			burning.call("seen", true, false)
	fly.call("calm", 1.5)

func net_spawn_extra() -> Dictionary:
	var d := super()
	d["fuel"] = fuel
	return d

func get_net_extra() -> Array:
	var x := super()
	x.insert(x.size() - 1, ["heli", snappedf(rotor, 0.01), snappedf(collective, 0.1), stick, snappedf(hurt, 0.01), broken, landed, 0 if not burnt else 2 if float(burning.get("left")) > 0.0 else 1, clean])
	return x

func apply_net_extra(x: Array) -> void:
	super(x)
	if x.size() < 2 or not x[-2] is Array or (x[-2] as Array).size() < 7 or not is_same(typeof(x[-2][0]), TYPE_STRING) or x[-2][0] != "heli" or not _remote:
		return
	var h: Array = x[-2]
	_net_rotor = clampf(float(h[1]), 0.0, 1.0)
	collective = clampf(float(h[2]), -1.0, 1.0)
	if h[3] is Vector2 and (h[3] as Vector2).is_finite():
		stick = (h[3] as Vector2).limit_length(1.5)
	hurt = clampf(float(h[4]), 0.0, 1.0)
	broken = h[5] == true
	landed = h[6] == true
	clean = h.size() > 8 and h[8] == true
	if h.size() > 7 and h[7] is int and int(h[7]) > 0 and not burnt:
		burnt = true
		rotor = 0.0
		_net_rotor = 0.0
		burning.call("seen", true, int(h[7]) == 2)
