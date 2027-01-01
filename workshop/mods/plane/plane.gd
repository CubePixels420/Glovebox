extends "res://addons/tld_items/tld_car.gd"
# The old plane. Under the skin it's one of the game's own cars on three wheels, so doors, seats, the engine, fuel, lights, paint, saving
# and playing together all work the way they do everywhere else. What flies it is in here and in flight.gd.

const AirHeat := preload("res://addons/tld_items/tld_engine_heat.gd")      # how warm it is outside
const Body := preload("body.gd")
const Model := preload("model.gd")
const Flight := preload("flight.gd")
const Propeller := preload("propeller.gd")
const Hint := preload("hint.gd")
const Wear := preload("wear.gd")
const Cabin := preload("cabin.gd")
const DIR := "res://glovebox/mods/plane/"
const HELI := "res://glovebox/mods/heli/"
const AHEAD_OF := "res://addons/tld_items/tld_car_ahead.gd"      # the game gets the bodies of cars ready before it needs them
const DONOR := "res://assets/items/cars/full/targonca_full/targonca_full.tscn"
const KILOS := 780.0
const TANK := 90.0           # litres
const FIRST := 35.0          # in the tank of a new one
const DOWN := &"crouch"      # the key you crouch with on foot: less throttle. More is the handbrake key of the cars
const RUDDER_LEFT := &"heli_roll_left"       # the same keys the helicopter has for this, the arrows
const RUDDER_RIGHT := &"heli_roll_right"
const EYES := Vector3(0.0, 0.70, 0.04)       # over the hips
const TURNS := 2700.0        # what the propeller does at the most

static var _shell: PackedScene

# ---------- what the others in this folder read ----------

var rotor := 0.0             # how fast the propeller turns, 0 to 1
var gas := 0.0               # the throttle. It stays where you leave it
var collective := 0.0        # what's pressed: 1 more throttle, -1 less
var held := Vector3.ZERO     # the controls: roll to the right, nose up, rudder to the right
var air_speed := 0.0         # m/s
var altitude := 0.0          # metres over the ground
var climb := 0.0             # m/s
var starting := false
var brakes := 0.0            # 0 to 1, while Ctrl is held on the ground
var stalls := false          # too slow for its wings
var hurt := 0.0              # 0 to 1
var broken: bool:            # the propeller hit something, or there's none on it
	get:
		return prop == null or int(prop.call("state")) != 0
var prop: VehicleMount       # where the propeller sits
var landed := true
var gyro := false            # the switch in the dash. On: A and D turn it, and it can't end upside down
var brake := false           # it has none of its own, the helicopter's lights ask for it
var burnt := false

var fly: RefCounted
var hint: CanvasLayer
var burning: Node3D
var fuel_watch: Node
var harm: Node
var _cabin: RefCounted
var _net_rotor := 0.0
var _crank := 0.0

func _init() -> void:
	kind = "targonca_full"
	fly = Flight.new()
	fly.set("plane", self)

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
	# The game may be reading that truck in the background just now, for a building further on. Then it would hand the truck to us, and
	# there'd be a truck with a propeller. So what it has ordered is taken first, and ordered again afterwards.
	var orders := 0
	while orders < 8 and ResourceLoader.load_threaded_get_status(DONOR) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_get(DONOR)
		orders += 1
	# The game builds a car from this file, so for a moment the file is the plane.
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

func _ready() -> void:
	super()
	if not prop in mounts:       # the game finds it by itself
		mounts.append(prop)
	# The cabin and the nose, or people under the wings would be pushed away by thin air.
	_body_box = AABB(Vector3(-0.66, 0.40, -2.50), Vector3(1.32, 1.65, 3.6))
	# Where things that lie around ride along: the floor of the cabin with the seats on it, and the shelf behind them.
	cargo_zones = [AABB(Vector3(-0.58, 0.60, -1.36), Vector3(1.16, 1.45, 1.50)), AABB(Vector3(-0.54, 0.62, 0.14), Vector3(1.08, 1.35, 0.84))]
	InputSetup.add_action(RUDDER_LEFT, [InputSetup.key(KEY_LEFT)])
	InputSetup.add_action(RUDDER_RIGHT, [InputSetup.key(KEY_RIGHT)])
	hint = Hint.new()
	hint.name = "Keys"
	hint.set("plane", self)
	add_child(hint)
	_fit_out()

func _after() -> void:
	handbrake_on = true
	use_picks_up = false
	fuel_cap = TANK
	if fuel == START_FUEL:
		fuel = FIRST
	for o: Node in get_children():
		if o is VehicleOpening:
			o.removable = false
			o.open_angle = deg_to_rad(100.0 if str(o.name) == "Hood" else 72.0) * signf(o.open_angle)
	for w in wheels:             # the one at the tail steers
		w.steers = w.position.z > 2.0
		w.driven = false
		w.handbrake = w.position.z < 2.0
	prop = Propeller.put_on(self, Vector3(0, 1.24, -2.62))
	_cabin = Cabin.new()
	_cabin.call("setup", self, get_node(^"Body"))
	# What the helicopter has as well.
	for q: Array in [[HELI + "fuel.gd", "PlaneFuel"], [HELI + "burn.gd", "PlaneBurn"], [HELI + "harm.gd", "PlaneHarm"], [HELI + "chutes.gd", "PlaneChutes"], [HELI + "solid.gd", "PlaneSolid"], [DIR + "wear.gd", "PlaneWear"], [DIR + "lights.gd", "PlaneLights"], [DIR + "slice.gd", "PlaneSlice"]]:
		if not FileAccess.file_exists(q[0]) or not FileAccess.file_exists(HELI + "heli.gd"):
			continue
		var s := load(q[0]) as GDScript
		if s == null or not s.can_instantiate():
			continue
		var n: Node = s.new()
		n.name = q[1]
		n.set("heli", self)
		match str(q[1]):
			"PlaneFuel":
				fuel_watch = n
				n.set("each_minute", 2.2)
			"PlaneChutes":
				n.set("under", Vector3(0, -0.263, -0.10))
			"PlaneBurn":
				burning = n
				n.set("middle", Vector3(0, 1.3, -0.6))
				n.set("gone", ["Prop", "Fldoor", "Hood"])
				n.set("others", [[0.09, Vector3(0, 1.1, -1.9)], [0.21, Vector3(2.4, 2.1, -0.2)], [0.36, Vector3(-3.0, 2.1, -0.2)]])
				n.set("why", "a plane crash")
			"PlaneHarm":
				harm = n
				n.set("engine", AABB(Vector3(-0.50, 0.80, -2.40), Vector3(1.0, 0.75, 1.0)))
				n.set("tail_at", AABB(Vector3(-1.6, 1.15, 3.7), Vector3(3.2, 1.65, 1.35)))
				n.set("smoke_at", Vector3(0, 1.35, -1.9))
				n.set("over", 99.0)
		add_child(n)
	for q: Array in [["prop.gd", "PlaneProp"], ["sound.gd", "PlaneSound"], ["gust.gd", "PlaneGust"]]:
		var n: Node = (load(DIR + str(q[0])) as GDScript).new()
		n.name = q[1]
		n.set("ship" if q[0] == "gust.gd" else "plane", self)
		add_child(n)

func _apply_wear() -> void:
	var kept := not _cond_saved.is_empty()
	super()
	Wear.paint(self, kept)

func _part_of(n: Node) -> String:
	return str(n.get_meta(&"wear_part")) if n.has_meta(&"wear_part") else super(n)

# ---------- how it's made ----------

func _rear_driven() -> bool:
	return false

func _tune(n: int, com: Node3D) -> void:
	super(n, com)
	base_mass = KILOS
	brake_force = KILOS * 13.0        # two of its three wheels have most of it
	var each := KILOS / 3.0
	suspension_length = 0.24
	suspension_rest = 0.15
	spring = each * 9.8 / (suspension_length - suspension_rest)
	damping = 0.75 * 2.0 * sqrt(spring * each)
	center_of_mass_offset = Vector3(0, 1.15, -0.28)
	max_steer = 0.55
	steer_speed = 2.2
	third_person_distance = 9.5
	third_person_height = 2.4
	brakes_when_empty = true
	air_drag = 0.0
	power_oversteer = false

func _engine() -> void:
	super()
	engine_force = 0.0
	engine_power = 0.0
	_base_force = 0.0
	_base_power = 0.0
	air_drag = 0.0           # flight.gd knows about the air
	fuel_cap = TANK

# On the floor between the two in front, where everybody sees it.
func _add_battery() -> void:
	super()
	var b := get_node_or_null(^"Battery") as VehicleMount
	if b == null:
		return
	var box: AABB = preload("res://addons/tld_items/car01_parts.gd").box_of(b)
	b.basis = Basis()
	b.position = Vector3(0.0, 0.705 + box.size.y * 0.5, -0.60) - box.get_center()
	b.base = b.transform
	b.update_shapes()

# What you bump into and stand on: [left, right, front, back, bottom, top], and "s" for what you can look and reach through.
const SHAPES := [
	[-0.44, 0.44, -1.36, 0.30, 0.66, 0.70], [-0.42, 0.42, 0.30, 0.98, 0.70, 0.79],
	[-0.46, 0.46, -2.40, -1.40, 1.50, 1.58], [-0.40, 0.40, -2.20, -1.40, 0.77, 0.81], [-0.45, 0.45, -2.54, -2.50, 0.90, 1.50, "s"], [-0.56, 0.56, -1.42, -1.36, 0.70, 1.62],
	[-0.53, 0.53, -1.34, -1.03, 1.10, 1.56], [-0.55, 0.55, -0.90, 1.00, 2.03, 2.09], [-0.50, 0.50, 0.97, 1.06, 0.75, 1.93],
	[-0.50, 0.50, -1.30, -1.20, 1.58, 1.80, "s"], [-0.52, 0.52, -1.10, -1.00, 1.78, 2.00, "s"],
	[-0.04, 0.04, 3.85, 5.05, 1.50, 2.74], [-1.62, 1.62, 3.98, 4.84, 1.42, 1.49],
	[-2.60, 2.60, -0.93, 0.52, 2.08, 2.29], [-5.15, -2.60, -0.88, 0.42, 2.15, 2.34], [2.60, 5.15, -0.88, 0.42, 2.15, 2.34],
	[-1.05, -0.45, -0.86, -0.74, 0.42, 0.70], [0.45, 1.05, -0.86, -0.74, 0.42, 0.70]]

func _take_shapes(body: Node3D, _doors: Array = []) -> void:
	for o in body.find_children("*", "CollisionObject3D", true, false):
		if is_instance_valid(o) and o.get_parent():
			o.get_parent().remove_child(o)
			o.free()
	var i := 0
	for w: Array in SHAPES:
		var a := Vector3(w[0], w[4], w[2])
		var b := Vector3(w[1], w[5], w[3])
		_box_shape(i, b - a, Transform3D(Basis(), (a + b) * 0.5), w.size() > 6)
		i += 1
	for q: Array in preload("hull.gd").shapes():
		_shape(i, q[0], Transform3D(), q[1])
		i += 1
	# The engine and the radiator, only while they're in: you look at them through these.
	for q: Array in [["engine_mount", AABB(Vector3(-0.40, 0.94, -2.29), Vector3(0.80, 0.52, 0.84))], ["coolant_mount", AABB(Vector3(-0.27, 1.02, -2.49), Vector3(0.53, 0.38, 0.10))]]:
		_box_shape(i, (q[1] as AABB).size, Transform3D(Basis(), (q[1] as AABB).get_center()), true)
		_part_shapes[q[0]] = get_child(-1)
		i += 1

var _part_shapes := {}

func _apply_mounts(states: Array, now := false) -> void:
	super(states, now)
	for k: String in _part_shapes:
		var m := _place(k)
		(_part_shapes[k] as CollisionShape3D).disabled = m == null or m.get("mounted") != true

func _box_shape(i: int, size: Vector3, where: Transform3D, see: bool) -> void:
	var b := BoxShape3D.new()
	b.size = size.abs()
	_shape(i, b, where, see)

func _shape(i: int, b: Shape3D, where: Transform3D, see: bool) -> void:
	var c := CollisionShape3D.new()
	c.shape = b
	c.name = "BodyShape%d" % i
	c.transform = where
	if see:
		c.set_meta(&"see_through", true)
	add_child(c)

func _look_box(_body: Node3D) -> AABB:
	return AABB(Vector3(-0.64, 0.64, -1.40), Vector3(1.28, 1.44, 2.40))

func _add_seats(_sits: Array[Vector3], _steer_node: Node3D) -> void:
	for i in Body.HIPS.size():
		var p: Vector3 = Body.HIPS[i]
		var side := signf(p.x)
		var seat := VehicleSeat.new()
		seat.name = "Seat%d" % i
		seat.index = i
		seat.title = "Pilot" if i == 0 else "Seat %d" % (i + 1)
		seat.position = p + EYES
		var out: Array[Vector3] = []
		for s: float in [side, -side]:
			for q: Array in [[1.15, -0.15], [1.35, 0.35], [1.6, 0.9], [2.0, 0.2]]:
				out.append(Vector3(s * float(q[0]), 0.0, p.z + float(q[1])))
		out.append(Vector3(0, 2.7, p.z))
		seat.exits = PackedVector3Array(out)
		seat.head_min = Vector3(-0.22, -0.3, -0.45)
		seat.head_max = Vector3(0.22, 0.08, 0.20)
		seat.window_x = 0.58
		seat.enter_look = Vector2(0.0, -0.12)
		seat.cushion_offset = Vector3(0, -0.78, -0.06)
		seat.cushion_size = Vector3(0.44, 0.2, 0.48)
		seat.has_backrest = true
		add_child(seat)
		var sp := Marker3D.new()
		sp.name = "SitPoint%d" % i
		add_child(sp)
		sp.position = p
	for q: Array in [["LeftFootRest", "Pedal_L1"], ["RightFoot", "Pedal_L2"]]:
		var m := Marker3D.new()
		m.name = q[0]
		add_child(m)
		var ped := get_node_or_null(NodePath("Body/" + str(q[1]))) as Node3D
		m.position = (ped.position if ped else Vector3(-0.38 if q[0] == "LeftFootRest" else -0.22, 0.72, -1.20)) + Vector3(0, 0.10, 0.10)

func legs_setup() -> Dictionary:
	return { pedals = { gas = "RightFoot", brake = "RightFoot" }, left_rest = "LeftFootRest", floor = 0.71, feel_seat = false, sits = ["SitPoint0", "SitPoint1"] }

func hand_targets(character: Node) -> Array:
	if seat_of(character) != 0:
		return []
	var y := get_node_or_null(^"Body/Yoke_L") as Node3D
	return [[y, Vector3(-0.150, 0.0, 0.0)], [y, Vector3(0.150, 0.0, 0.0)]] if y else []

# The engine and the wind are in sound.gd. Of the car's sounds the wheels, the doors and the bumps stay.
func _helpers() -> void:
	super()
	var x := get_node_or_null(^"Exhaust")
	if x:
		remove_child(x)
		x.queue_free()
	var s := get_node_or_null(^"Sounds")
	for n: String in ["_idle", "_rev", "_starter", "_reverse"] if s else []:
		var p := s.get(n) as AudioStreamPlayer3D
		if p:
			p.unit_size = 0.001
			p.max_distance = 0.01

func engine_sound() -> Dictionary:
	return {}

func _aim_headlamps() -> void:
	super()
	for s in get_children():
		if s is SpotLight3D and str(s.name).begins_with("HeadLamp"):
			s.rotation.x = -0.14

# ---------- getting in and out ----------

# In through the door on the side you stand on.
func through_doorway(lfrom: Vector3, ldir: Vector3, t: float) -> bool:
	if _look_box(null).grow(-0.05).has_point(lfrom):
		return true
	var side := signf(lfrom.x)
	if absf(ldir.x) < 0.05 or side == 0.0:
		return false
	var k := (side * 0.61 - lfrom.x) / ldir.x
	if k < 0.0 or k > t + 0.1:
		return false
	var at := lfrom + ldir * k
	return at.y > 0.78 and at.y < 1.98 and at.z > -0.88 and at.z < 0.03 and door_open(side < 0.0)

func door_open(left: bool) -> bool:
	var o := get_node_or_null(^"Fldoor" if left else ^"Frdoor") as VehicleOpening
	return o == null or not o.mounted or o.amount > 0.3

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

# Space is more throttle and Ctrl less. Nothing of what a car does with those keys happens. On the ground A and D steer with the tail
# wheel, and Ctrl shuts the throttle and brakes.
func _read_driver() -> void:
	throttle_input = 0.0
	gas_input = 0.0
	brake_input = 0.0
	rev_input = 0.0
	hold_brake = 0.0
	by_hand = false
	if _remote:
		handbrake_input = handbrake_on
		return
	steer_input = 0.0
	var turn := 0.0
	var nose := 0.0
	var foot := 0.0
	var lift := 0.0
	var d := driver()
	var mine: bool = d != null and d.is_in_group(&"player") and d.get("remote") != true
	if mine and Core.mouse_should_be_captured() and not Core.is_moving_blocked():
		turn = _strong(Input.get_axis(STEER_LEFT, STEER_RIGHT), float(d.intent.move.x) if d.get("intent") != null else 0.0)
		nose = _strong(Input.get_axis(action_throttle, action_brake), -float(d.intent.move.y) if d.get("intent") != null else 0.0)
		lift = Input.get_axis(DOWN, HANDBRAKE) if InputMap.has_action(DOWN) else Input.get_action_strength(HANDBRAKE)
		foot = Input.get_axis(RUDDER_LEFT, RUDDER_RIGHT)
		if foot != 0.0:              # the arrows steer as well, but not now
			turn = _keys(STEER_RIGHT) - _keys(STEER_LEFT)
		_set_horn(horn_button or Input.is_action_pressed(action_horn))
	else:
		_set_horn(horn_button)
	collective = clampf(lift, -1.0, 1.0)
	held = Vector3(clampf(turn, -1.0, 1.0), clampf(nose, -1.0, 1.0), clampf(foot, -1.0, 1.0))
	if landed:
		held.z = clampf(held.z + held.x, -1.0, 1.0)
		steer_input = held.z * (1.0 - 0.75 * smoothstep(6.0, 22.0, absf(forward_speed())))      # it's behind, so it turns the other way
	if gyro and foot == 0.0:
		held.z = held.x
	var dt := get_physics_process_delta_time()
	if d != null:
		if engine_on or lift < 0.0:
			gas = clampf(gas + lift * dt * (0.6 if lift > 0.0 or not down() else 2.0), 0.0, 1.0)
		var wants: bool = lift > 0.1 and not engine_on and not broken and not burnt
		if wants and not starter and not _auto_start and has_power():
			_auto_start = true
			ignition = true
			starter = _can_run()
			_starter_left = 0.0
			gas = 0.0
		elif not wants:
			_auto_start = false
	elif landed:
		gas = 0.0
	handbrake_on = landed and gas < 0.03 and absf(forward_speed()) < 1.0 and lift <= 0.0
	handbrake_input = handbrake_on
	brakes = move_toward(brakes, 1.0 if lift < -0.1 and down() else 0.0, dt * 3.0)
	if brakes > 0.0:
		hold_brake = brakes * float(fly.call("nose_room"))

# Any wheel on the ground. When it bounces, for a moment longer.
func down() -> bool:
	return landed or bool(fly.call("near_ground"))

static func _strong(a: float, b: float) -> float:
	return a if absf(a) >= absf(b) else b

# One of the steering keys apart from the arrows.
static func _keys(action: StringName) -> float:
	for e: InputEvent in InputMap.action_get_events(action):
		if e is InputEventKey:
			var k := (e as InputEventKey).physical_keycode if (e as InputEventKey).physical_keycode != 0 else (e as InputEventKey).keycode
			if k != KEY_LEFT and k != KEY_RIGHT and Input.is_physical_key_pressed(k):
				return 1.0
	return 0.0

# ---------- the engine ----------

const HOT := 128.0           # here it quits, and it wants to cool down before it runs again
const COOL := 100.0
const IDLE := 0.26

var _too_hot := false
var _had := true
var _power := 1.0
var _power_t := 0.0

func _place(n: String) -> Node:
	return works.get(n) if works else null

func has_engine() -> bool:
	var m := _place("engine_mount")
	return m == null or m.get("mounted") == true

func engine_src() -> String:
	var m := _place("engine_mount")
	return str(m.get("look_src")) if m else ""

# How hard it pulls, 1 with the V8 it comes with. A moped's engine only turns the propeller, the jet is far too much for it.
func strength() -> float:
	if not has_engine():
		return 0.0
	return _power * (1.0 - 0.6 * oil_weak())

func _weigh_engine() -> void:
	var s := engine_src()
	if s.contains("make_engine:jet"):
		_power = 2.3
	elif s.contains("make_engine:"):
		_power = 1.5
	else:
		var m := _place("engine_mount")
		var i: Dictionary = (load("res://addons/tld_items/tld_engines.gd") as GDScript).call("info_of", str(m.get_meta(&"engine_kind", kind))) if m else {}
		_power = clampf(pow(float(i.get("max_nm", 444.0)) * float(i.get("max_rpm", 6700.0)) / (444.0 * 6700.0), 0.62), 0.04, 1.6)

# How much of the heat the radiator takes away, 0 to 1.
func cooling() -> float:
	var m := _place("coolant_mount")
	if m == null:
		return 1.0
	if m.get("mounted") != true:
		return 0.0
	return clampf(coolant / maxf(coolant_cap * 0.2, 0.1), 0.0, 1.0)

# A new one has the V8 in it, and water and oil. The others get to know from whoever plays the world.
func _fit_out() -> void:
	var net := get_node_or_null(^"/root/Net")
	if net and net.call("is_online") and not net.call("is_server"):
		return
	coolant = coolant_cap * 0.85
	oil = oil_cap * 0.9

# It runs on anything that burns.
func _can_run() -> bool:
	return has_engine() and not _too_hot and not has_meta(&"engine_drowned") and not broken and not burnt and not (harm != null and bool(harm.call("engine_dead"))) and fuel > 0.02 and tank_water < (fuel + tank_water) * 0.2

func _engine_sim(dt: float) -> void:
	_power_t -= dt
	if _power_t <= 0.0:
		_power_t = 0.7
		_weigh_engine()
	if driver() == null and landed:
		ignition = false
	if engine_on and not ignition:
		engine_on = false
	if starter and _starter_left > 0.0:
		_starter_left = maxf(_starter_left - dt, 0.0)
		if _starter_left == 0.0 and _crank <= 0.0:
			starter = false
	if starter and ignition and not engine_on and has_power():
		cranking = 0.5
		_crank += dt
		if _crank > 1.4:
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
	starting = starter
	fuel_rate = 0.0
	if engine_on:
		# A third of a litre a minute idling, 2.4 flat out. The jet drinks more.
		var used := minf((0.35 + 2.05 * gas * maxf(_power, 0.4)) / 60.0 * dt, fuel)
		fuel_oil = maxf(fuel_oil - used * _oil_share(), 0.0)
		fuel_diesel = maxf(fuel_diesel - used * _diesel_share(), 0.0)
		fuel = maxf(fuel - used, 0.0)
		fuel_rate = used / maxf(dt, 0.0001)
	var took := cooling()
	var to := 80.0 + 14.0 * gas + 28.0 * hurt + 62.0 * (1.0 - took) if engine_on else float(AirHeat.air)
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
	# The propeller: up with the throttle, and with the engine off the wind turns it.
	var want := 0.0
	if engine_on:
		want = lerpf(IDLE, 0.90, pow(gas, 0.7)) + 0.10 * smoothstep(20.0, 65.0, air_speed) * gas
	elif cranking > 0.0:
		want = 0.09
	elif not broken and has_engine():
		want = 0.30 * smoothstep(17.0, 50.0, air_speed)
	rotor = lerpf(rotor, want, 1.0 - exp(-dt * (2.6 if want > rotor else 1.4)))
	if want == 0.0 and rotor < 0.02:
		rotor = 0.0
	rpm = rotor * TURNS

func gauge(n: String) -> float:
	match n:
		"rpm":
			return rotor * TURNS
		"speed":
			return air_speed * 3.6
		"height":
			return maxf(altitude, 0.0)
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
	fly.call("step", step_dt)

func _may_nap() -> bool:
	return super() and landed and rotor <= 0.01

func _may_sleep() -> bool:
	return landed and rotor <= 0.01 and not engine_on and super()

# Where the tubes of the underglow go: along the belly.
func glow_places() -> Dictionary:
	return { bars = [AABB(Vector3(-0.40, 0.625, -1.30), Vector3(0.024, 0.026, 2.2)), AABB(Vector3(0.376, 0.625, -1.30), Vector3(0.024, 0.026, 2.2))],
		lamps = [Vector3(0, 0.58, -1.2), Vector3(0, 0.58, -0.2), Vector3(0, 0.66, 0.9)] }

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

func _part_extra(m: VehicleMount) -> Dictionary:
	return { keep_boxes = true, boxes = Propeller.boxes_of() } if m == prop else super(m)

# 0 as new, 1 bent, 2 a wreck, -1 gone.
func set_prop(state: int) -> void:
	if _remote or prop == null:
		return
	var i := mounts.find(prop)
	var all := mount_states()
	if i < 0 or state < 0 and not prop.mounted:
		return
	all[i][0] = state >= 0
	if state >= 0:
		all[i][2] = Propeller.source(state)
	_mount_version += 1
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")) and bool(net.call("is_server")):
		_set_mounts.rpc(all, _mount_version)
	_apply_mounts(all)

func break_rotor(why: String, hard := true) -> void:
	if broken or _remote:
		return
	set_prop(2 if hard else 1)
	engine_on = false
	ignition = false
	starter = false
	hurt = maxf(hurt, 0.5)
	var g := get_node_or_null(^"/root/Glovebox")
	if g:
		g.call("say", "[Old plane] The propeller broke: %s. %.0f km/h, %.0f m up." % [why, linear_velocity.length() * 3.6, altitude])

func has_power() -> bool:
	return not burnt and super()

func explodes() -> bool:
	var h := load(HELI + "heli.gd") as GDScript if FileAccess.file_exists(HELI + "heli.gd") else null
	return burning != null and h != null and h.get("explodes") == true

# Into the ground or into a mountain. Only whoever moves it says so, so it happens once.
func explode(why: String) -> void:
	if burnt or _remote:
		return
	break_rotor(why)
	if int(prop.call("state")) >= 0:
		set_prop(2)
	hurt = 1.0
	if not explodes():
		return
	burnt = true
	rotor = 0.0
	gas = 0.0
	fuel = 0.0
	fuel_oil = 0.0
	fuel_diesel = 0.0
	fly.call("calm", 1.5)
	burning.call("explode")

func shot_at(at: Vector3, dir: Vector3) -> void:
	if harm and not burnt:
		harm.call("shot", at, dir)

func shot_dead() -> bool:
	return harm != null and bool(harm.call("dead"))

# Nothing moves at the tail any more.
func tail_dead() -> bool:
	return harm != null and int(harm.get("tail")) >= 8

# A grenade (0) or a rocket (1) went off.
const HULL := [AABB(Vector3(-0.65, 0.4, -2.9), Vector3(1.3, 1.7, 4.4)), AABB(Vector3(-5.2, 2.05, -0.95), Vector3(10.4, 0.3, 1.5)), AABB(Vector3(-0.3, 1.0, 1.5), Vector3(0.6, 1.4, 3.6))]
func blown(at: Vector3, what: int) -> void:
	if burnt or _remote:
		return
	var a := to_local(at)
	var d := INF
	for b: AABB in HULL:
		d = minf(d, a.distance_to(a.clamp(b.position, b.end)))
	d /= 1.0 if what == 1 else 0.55
	if d < 2.2:
		explode("a rocket" if what == 1 else "a grenade")
	elif d < 4.5:
		hurt = minf(hurt + 0.45, 1.0)
		if harm:
			harm.call("hit_hard", 6)

func music_reach() -> float:
	return 2.0

# The holes patched and back on its wheels, and for whoever isn't there to do it himself a new propeller too.
func mend_it(all := true) -> void:
	if _remote or burnt:
		return
	if all:
		set_prop(0)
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
	return global_basis.y.y < 0.55

func _process(dt: float) -> void:
	super(dt)
	if _remote:
		rotor = lerpf(rotor, _net_rotor, 1.0 - exp(-dt * 4.0))
		starting = cranking > 0.0
	if _cabin:
		_cabin.call("show_it", dt)

# ---------- for the save and for the others ----------

func save_data() -> Dictionary:
	var d := super()
	d["plane"] = { rotor = rotor, gas = gas, hurt = hurt, prop = prop.call("state"), landed = landed, burnt = burnt }
	return d

func load_data(data: Dictionary) -> void:
	super(data)
	_had = has_engine()
	fuel_cap = TANK
	var h: Variant = data.get("plane")
	if h is Dictionary:
		rotor = clampf(float(h.get("rotor", 0.0)), 0.0, 1.0)
		gas = clampf(float(h.get("gas", 0.0)), 0.0, 1.0)
		hurt = clampf(float(h.get("hurt", 0.0)), 0.0, 1.0)
		if not h.has("prop"):            # from before it could come off
			set_prop(2 if h.get("broken", false) == true else 0)
		landed = h.get("landed", true) == true
		if h.get("burnt", false) == true:
			burnt = true
			if burning:
				burning.call("seen", true, false)
	fly.call("calm", 1.5)

func net_spawn_extra() -> Dictionary:
	var d := super()
	d["fuel"] = fuel
	return d

func get_net_extra() -> Array:
	var x := super()
	x.insert(x.size() - 1, ["plane", snappedf(rotor, 0.01), snappedf(gas, 0.05), held.snapped(Vector3.ONE * 0.1), snappedf(hurt, 0.01), broken, landed, 0 if not burnt or burning == null else 2 if float(burning.get("left")) > 0.0 else 1])
	return x

func apply_net_extra(x: Array) -> void:
	super(x)
	if x.size() < 2 or not x[-2] is Array or (x[-2] as Array).size() < 8 or not is_same(typeof(x[-2][0]), TYPE_STRING) or x[-2][0] != "plane" or not _remote:
		return
	var h: Array = x[-2]
	_net_rotor = clampf(float(h[1]), 0.0, 1.0)
	gas = clampf(float(h[2]), 0.0, 1.0)
	if h[3] is Vector3 and (h[3] as Vector3).is_finite():
		held = (h[3] as Vector3).clampf(-1.0, 1.0)
	hurt = clampf(float(h[4]), 0.0, 1.0)
	landed = h[6] == true
	if h[7] is int and int(h[7]) > 0 and not burnt:
		burnt = true
		rotor = 0.0
		_net_rotor = 0.0
		if burning:
			burning.call("seen", true, int(h[7]) == 2)
