extends "res://addons/tld_items/tld_car.gd"
# The limousine. It's the game's own boxy four-door made two metres longer, so driving, saving, parts, paint, fuel and playing together
# all work like in every other car. Only what's different is in here.

const Body := preload("body.gd")
const Lounge := preload("lounge.gd")
const AHEAD_OF := "res://addons/tld_items/tld_car_ahead.gd"      # the game gets the bodies of cars ready before it needs them
const DONOR := "res://assets/items/cars/full/car05_full/car05_full.tscn"
const KILOS := 1390.0
const SOFA := [0.64, 1.09, 1.54]        # where people sit along the side

static var _shell: PackedScene

func _init() -> void:
	kind = "car05_full"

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
	# The game builds a car from this file, so for a moment the file is the limousine.
	_shell.take_over_path(DONOR)
	var ahead := load(AHEAD_OF) as GDScript if ResourceLoader.exists(AHEAD_OF) else null
	var spare: Variant = ahead.call("take", DONOR) if ahead else null      # the other car's body, if the game has one ready
	super()
	if is_instance_valid(spare) and ahead.get("_made") is Dictionary:
		(ahead.get("_made") as Dictionary)[DONOR] = spare
	Body.donor.take_over_path(DONOR)
	for i in orders:
		ResourceLoader.load_threaded_request(DONOR)
	max_steer = 0.76
	third_person_distance = 7.6
	var l := Lounge.new()
	l.name = "Lounge"
	l.car = self
	add_child(l)

# Half again as heavy, so springs, brakes and engine get that much more.
func _tune(n: int, com: Node3D) -> void:
	super(n, com)
	var k := KILOS / base_mass
	base_mass = KILOS
	brake_force *= k
	spring *= k
	damping *= k

func _engine() -> void:
	super()
	engine_force *= 1.4
	engine_power *= 1.4
	_base_force = engine_force
	_base_power = engine_power

func _add_seats(sits: Array[Vector3], steer_node: Node3D) -> void:
	var all := sits.duplicate()
	for z: float in SOFA:
		all.append(Vector3(-0.44, -0.03, z))
	super(all, steer_node)
	for i in all.size():
		var sp := get_node_or_null("SitPoint%d" % i) as Node3D
		var st := get_node_or_null("Seat%d" % i) as Node3D
		if sp and st and on_sofa(sp.position):
			sp.rotation.y = -PI * 0.5
			st.rotation.y = -PI * 0.5
			st.position = sp.position + Vector3(0.05, 0.66, 0.0)

static func on_sofa(p: Vector3) -> bool:
	return p.x < -0.2 and p.z > 0.4 and p.z < 1.9

# There's no door next to the sofa, so you get up whichever way you look.
func exit_looking(ch: Node3D) -> bool:
	var i := seat_of(ch)
	return i >= 0 and i < seats.size() and on_sofa(seats[i].position) or super(ch)

func through_doorway(lfrom: Vector3, ldir: Vector3, t: float) -> bool:
	return true if _look_box(null).grow(-0.1).has_point(lfrom) else super(lfrom, ldir, t)

func _look_box(body: Node3D) -> AABB:
	return super(body) if body else _box
