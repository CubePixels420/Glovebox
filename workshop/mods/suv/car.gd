extends "res://addons/tld_items/tld_car.gd"
# The SUV. Under the skin it's the game's V8 car, so driving, saving, lights, radio, fuel, taking parts off and playing together all work
# the way they do everywhere else. Only what's different is in here. All four wheels are driven.

const Body := preload("body.gd")
const Gauges := preload("gauges.gd")
const AHEAD_OF := "res://addons/tld_items/tld_car_ahead.gd"      # the game gets the bodies of cars ready before it needs them
const DONOR := "res://assets/items/cars/full/car07_full/car07_full.tscn"
const KILOS := 2250.0
const SITS := [[0.44, 1.05, -0.20], [-0.505, 1.03, 0.70], [0.0, 1.03, 0.70], [0.505, 1.03, 0.70], [-0.28, 1.13, 1.59], [0.28, 1.13, 1.59]]

static var _shell: PackedScene

static func at(x: float, y: float, z: float) -> Vector3:
	return Body.at(x, y, z)

func _init() -> void:
	kind = "car07_full"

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
	# The game builds a car from this file, so for a moment the file is the SUV.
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
	for o: VehicleOpening in find_children("*", "VehicleOpening", false, false):
		match str(o.name):
			"Hood":
				o.axis = Vector3.RIGHT
				o.open_angle = 0.98
			"Trunk":
				o.axis = Vector3.RIGHT
				o.open_angle = -1.72
			"Fldoor", "Rldoor":
				o.open_angle = -1.15
			"Frdoor", "Rrdoor":
				o.open_angle = 1.15
	for p: Array in works.get("_pedals"):
		match str(p[4]):
			"gas": p[3] = 9.0
			"brake": p[3] = -13.0
			"handbrake":
				p[2] = [1, 0, 0]
				p[3] = -24.0
				p[5] = false
	for w in get_children():
		if w is VehicleWheel:
			w.driven = true
	power_oversteer = false
	var g := Gauges.new()
	g.name = "Gauges"
	g.car = self
	add_child(g)
	var zones: Array[AABB] = [AABB(at(-0.92, 0.55, -1.0), Vector3(1.84, 1.38, 3.62))]
	cargo_zones = zones

# The V8 was made for a car half as heavy. It gets as much more power as it has to carry, and a bit on top.
func _engine() -> void:
	super()
	engine_force *= 1.5
	engine_power *= 2.3
	_base_force = engine_force
	_base_power = engine_power

func _look_box(_body: Node3D) -> AABB:
	return AABB(at(-0.98, 0.34, -2.55), Vector3(1.96, 1.62, 5.32))

# What you bump into: [left, right, bottom, top, front, back], and "s" for what you can look and reach through.
const WALLS := [
	[-0.90, 0.90, 0.50, 0.62, -1.02, 1.14], [-0.90, 0.90, 0.60, 0.72, 1.14, 2.58], [-0.50, 0.50, 0.40, 0.60, -2.35, 2.55],
	[-0.97, -0.70, 0.90, 1.14, -2.38, -1.02], [0.70, 0.97, 0.90, 1.14, -2.38, -1.02], [-0.97, -0.80, 0.52, 0.92, -2.42, -2.20], [0.80, 0.97, 0.52, 0.92, -2.42, -2.20],
	[-0.95, 0.95, 0.52, 1.10, -2.44, -2.36], [-0.90, 0.90, 0.60, 1.22, -1.08, -0.98], [-0.86, 0.86, 0.90, 1.24, -1.0, -0.76],
	[-0.96, -0.88, 0.50, 1.24, -1.02, -0.94], [0.88, 0.96, 0.50, 1.24, -1.02, -0.94],
	[-0.96, -0.83, 0.50, 1.28, 0.165, 0.205], [0.83, 0.96, 0.50, 1.28, 0.165, 0.205], [-0.91, -0.80, 1.28, 1.86, 0.165, 0.205], [0.80, 0.91, 1.28, 1.86, 0.165, 0.205],
	[-0.97, -0.90, 0.88, 1.30, 1.13, 2.56], [0.90, 0.97, 0.88, 1.30, 1.13, 2.56], [-0.97, -0.90, 0.52, 0.90, 2.18, 2.58], [0.90, 0.97, 0.52, 0.90, 2.18, 2.58],
	[-0.93, -0.84, 1.28, 1.84, 1.13, 1.23], [0.84, 0.93, 1.28, 1.84, 1.13, 1.23], [-0.93, -0.84, 1.30, 1.80, 1.23, 2.36, "s"], [0.84, 0.93, 1.30, 1.80, 1.23, 2.36, "s"],
	[-0.95, -0.76, 1.28, 1.86, 2.36, 2.52], [0.76, 0.95, 1.28, 1.86, 2.36, 2.52], [-0.95, -0.78, 0.60, 1.30, 2.50, 2.62], [0.78, 0.95, 0.60, 1.30, 2.50, 2.62],
	[-0.82, 0.82, 1.88, 1.965, -0.42, 2.47], [-0.68, 0.68, 1.96, 2.00, 0.0, 2.2],
	[-0.70, -0.20, 0.62, 0.99, -0.46, 0.02], [0.20, 0.70, 0.62, 0.99, -0.46, 0.02], [-0.70, -0.20, 0.95, 1.50, 0.02, 0.14], [0.20, 0.70, 0.95, 1.50, 0.02, 0.14],
	[-0.12, 0.12, 0.62, 0.90, -0.60, 0.12], [-0.76, 0.76, 0.62, 0.97, 0.48, 0.96], [-0.76, 0.76, 0.95, 1.44, 0.95, 1.08], [-0.56, 0.56, 0.72, 1.07, 1.37, 1.85], [-0.56, 0.56, 1.05, 1.54, 1.84, 1.97],
	[-0.90, -0.60, 0.70, 1.02, 1.20, 2.12], [0.60, 0.90, 0.70, 1.02, 1.20, 2.12], [-1.03, -0.94, 0.34, 0.41, -1.0, 1.05], [0.94, 1.03, 0.34, 0.41, -1.0, 1.05],
]

func _take_shapes(body: Node3D, _doors: Array = []) -> void:
	for o in body.find_children("*", "CollisionObject3D", true, false):
		if is_instance_valid(o) and o.get_parent():
			o.get_parent().remove_child(o)
			o.free()
	var i := 0
	for w: Array in WALLS:
		var a := at(w[0], w[2], w[4])
		var b := at(w[1], w[3], w[5])
		_shape(i, b - a, Transform3D(Basis(), (a + b) * 0.5), w.size() > 6)
		i += 1
	var lo := at(0, 1.24, -1.0)
	var hi := at(0, 1.88, -0.44)
	var d := hi - lo
	_shape(i, Vector3(1.64, d.length(), 0.05), Transform3D(Basis(Vector3.RIGHT, atan2(d.z, d.y)), (lo + hi) * 0.5), true)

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

func _tune(n: int, com: Node3D) -> void:
	super(n, com)
	base_mass = KILOS
	brake_force = KILOS * 9.0
	var each := KILOS / 4.0
	suspension_length = 0.32
	suspension_rest = 0.21
	spring = each * 9.8 / (suspension_length - suspension_rest)
	damping = 0.75 * sqrt(spring * each)
	third_person_distance = 7.4
	third_person_height = 1.5
	max_steer = 0.62
	min_ground_grip = 0.56      # big tires and four driven wheels: sand gives way less under it (the game's sand is 0.36)

# The game guesses from the wheel's outline which way it turns, and with this one it guesses wrong.
func _build_steering(old: Node3D, colliders: Array) -> void:
	super(old, colliders)
	var p := get_node_or_null(^"SteeringPivot") as Node3D
	var w := get_node_or_null(^"SteeringPivot/SteeringWheel") as Node3D
	if p == null or w == null:
		return
	var right := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(55.0)), p.position)
	for m in w.get_children():
		if m is Node3D:
			m.transform = right.affine_inverse() * p.transform * m.transform
	p.transform = right

const LAMPS := "res://addons/tld_items/tld_headlamps.gd"
const TAILS := "res://addons/tld_items/tld_taillamps.gd"
const TAIL_LAMP := "tld_car11tail"

# Two of the game's square head lights on top of each other on each side. They come off and go onto other cars like all of them.
func _hang_head_lamps() -> void:
	var L := load(LAMPS) as GDScript
	for s: String in ["L", "R"]:
		for i in 2:
			var m := L.call("_place", self, "HeadLamp%s%d" % [s, i], "tld_squareheadlight", Transform3D(Basis(), at((-1.0 if s == "L" else 1.0) * 0.724, 0.859 + 0.146 * i, -2.343))) as VehicleMount
			L.call("make_lamp", m, m.part_type)
			L.call("_aimed", m)

# One of the game's long tail lights on each side, stood on end. It only knows how to hang them on the car they're from, so that's done here the same way.
func _hang_tail_lamps() -> void:
	var T := load(TAILS) as GDScript
	var P := load("res://addons/tld_items/car01_parts.gd") as GDScript
	var every: Array = (load(LAMPS) as GDScript).call("every")
	var list := []
	for s: String in ["l", "r"]:
		var d: Dictionary = T.call("_of", TAIL_LAMP, s)
		var m := VehicleMount.new()
		m.name = "TailLamp" + s.to_upper()
		m.title = "Tail light"
		m.part_type = TAIL_LAMP
		m.part_mass = 1.0
		m.transform = Transform3D(Basis(Vector3.RIGHT, -0.1046) * Basis(Vector3.BACK, PI * 0.5 * (1.0 if s == "l" else -1.0)), at((-1.0 if s == "l" else 1.0) * 0.868, 1.04, 2.568 + 0.006))
		m.vehicle = self
		m.set_meta(&"tail_place", s)
		m.set_meta(&"lamp_late", true)
		m.set_meta(&"open_side", Vector3(0, 0, 1))
		m.set_meta(&"takes", every)
		m.set_meta(&"also_fits", every)
		VehicleMount.turners[TAIL_LAMP] = T.resource_path
		add_child(m)
		m.base = m.transform
		T.call("_draw", m, d)
		var b: Array = P.call("solid", d.box)
		m.add_box(b[0], b[1], false)
		var hole := T.call("_mesh", self, "TailHole" + s.to_upper(), d.hole, T.call("_dark")) as MeshInstance3D
		hole.transform = m.transform
		hole.visible = false
		list.append([m, null, hole.transform, hole, []])
	set_meta(&"tails", list)

func _add_battery() -> void:
	super()
	_hang_head_lamps()
	_hang_tail_lamps()
	var b := get_node_or_null(^"Battery") as VehicleMount
	if b == null:
		return
	var P := preload("res://addons/tld_items/car01_parts.gd")
	var box: AABB = P.box_of(b)
	b.basis = Basis()
	b.position = at(0.56, 0.86, -2.02) - box.get_center()
	b.base = b.transform
	b.update_shapes()

func _add_seats(_sits: Array[Vector3], steer_node: Node3D) -> void:
	var all: Array[Vector3] = [at(-0.44, 1.05, -0.20)]
	for s: Array in SITS:
		all.append(at(s[0], s[1], s[2]))
	super(all, steer_node)
