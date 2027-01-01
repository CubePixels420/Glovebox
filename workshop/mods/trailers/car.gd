extends "res://addons/tld_items/tld_car.gd"
# A trailer. Under the skin it's the game's own small one, so hitching up, pulling by hand, saving, paint and playing together all work
# the same way. Only what's different is in here.

const Body := preload("body.gd")
const Kit := preload("kit.gd")
const Holder := preload("holder.gd")
const Fit := preload("fit.gd")
const AHEAD_OF := "res://addons/tld_items/tld_car_ahead.gd"      # the game gets the bodies of cars ready before it needs them
const DONOR := "res://assets/items/cars/full/utan_futo_full/utan_futo_full.tscn"
const MARK := 7800000        # a paint number from here on also says what's on it
const SIDES := ["", "Boards", "Stakes", "Box", "Tarp"]
const NOSES := ["", "Tools", "Spare", "Cans"]
const PAIR := 6.0
const KILOS := { "S": 240.0, "L": 520.0, "C": 640.0 }
const SPRING := { "S": 25000.0, "L": 23000.0, "C": 41000.0 }
# What you bump into: [size, middle, seen through]
const WALLS := {
	"S": [[Vector3(1.30, 0.10, 2.50), Vector3(0, 0.45, 0.40)], [Vector3(0.24, 0.03, 0.72), Vector3(0.78, 0.755, 0.45)], [Vector3(0.24, 0.03, 0.72), Vector3(-0.78, 0.755, 0.45)], [Vector3(0.10, 0.10, 0.72), Vector3(0, 0.42, -1.18)]],
	"L": [[Vector3(1.88, 0.10, 4.40), Vector3(0, 0.45, 1.35)], [Vector3(0.25, 0.03, 1.42), Vector3(1.07, 0.755, 1.475)], [Vector3(0.25, 0.03, 1.42), Vector3(-1.07, 0.755, 1.475)], [Vector3(0.10, 0.10, 0.72), Vector3(0, 0.42, -1.18)]],
}

static var _shell: PackedScene

var what := "S"
var _hold := Vector3.ZERO
var _spare: VehicleWheel

func _init() -> void:
	kind = "utan_futo_full"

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
	Body.what = what
	# What the game is reading in the background just now is taken first, and ordered again afterwards. Else it would hand us the other one.
	var orders := 0
	while orders < 8 and ResourceLoader.load_threaded_get_status(DONOR) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_get(DONOR)
		orders += 1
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
	wheels.erase(_spare)      # that one only hangs there

func _after() -> void:
	third_person_distance = 6.0
	if what != "C":
		for nose: bool in [false, true]:
			var m := Kit.put_on(self, nose)
			var k := on_it(paint_seed, nose)
			if k != "":
				m.set_look(Kit.src(k))
				m.set_mounted(true)
		_spare = Holder.put_on(self, get_node(^"TrailerNose"), Vector3(0, 0.80, -1.205))
		_spare.set_mounted(on_it(paint_seed, true) == "Spare" and (paint_seed >= MARK or hash([paint_seed, 7]) % 2 == 0))
		var d := Node.new()
		d.name = "Deck"
		d.set_script(load("res://addons/tld_items/tld_car_deck.gd"))      # cars that stand on it stay there
		add_child(d)
		var bed: Array = Kit.BED[what]
		var zones: Array[AABB] = [AABB(Vector3(-float(bed[0]) - 0.05, 0.45, bed[1]), Vector3(float(bed[0]) * 2.0 + 0.1, 1.9, float(bed[2]) - float(bed[1]) + 0.1)), AABB(Vector3(-0.45, 0.44, -1.30), Vector3(0.9, 0.62, 0.42))]
		cargo_zones = zones
	var f := Fit.new()
	f.name = "TrailerFit"
	f.car = self
	add_child(f)

# What a new one has on it. Ordered from the menu it's in the number, one you find has something by chance.
static func on_it(number: int, nose: bool) -> String:
	if number >= MARK:
		var n := number - MARK
		return NOSES[(n / 10) % NOSES.size()] if nose else SIDES[n % 10 % SIDES.size()]
	var by := hash([number, nose]) % 100
	if nose:
		return "" if by < 45 else NOSES[1 + by % 3]
	return "" if by < 25 else SIDES[1 + by % 4]

func _tune(n: int, com: Node3D) -> void:
	super(n, com)
	base_mass = KILOS[what]
	spring = SPRING[what]
	var each := base_mass / (4.0 if what == "L" else 2.0)
	damping = 1.15 * sqrt(spring * each)
	brake_force = base_mass * 0.9
	_hold = Body.PLAN[what].com

# The game's trailer has two wheels. The long one has four.
func _add_wheel(body: Node3D, i: int, c: Array, front: bool, colliders: Array, used: Array[Node]) -> float:
	var more: Array = []
	if what == "L" and i == 0:
		for n: String in ["WheelR2", "WheelL2"]:
			var w := body.get_node(NodePath(n)) as Node3D
			more.append([w.position, c[1], w])
	if not more.is_empty():
		colliders = colliders + more
	var low := super(body, i, c, front, colliders, used)
	for k in more.size():
		low = minf(low, super(body, 2 + k, more[k], false, colliders, used))
	return low

func _find_openings(body: Node3D) -> Array:
	var out: Array = await super(body)      # the game makes a car a bit at a time
	if what == "C":
		var d := body.get_node(^"CamperDoor") as Node3D
		d.set_meta(&"tld_title", "Door")
		out.append([d, 2.0, "camperdoor", Vector3.UP])
	else:
		var g := body.get_node(^"Gate") as Node3D
		g.set_meta(&"tld_title", "Ramp")
		var bed: Array = Kit.BED[what]
		var tall := 0.86 if what == "S" else 1.90
		out.append([g, deg_to_rad(124.0 if what == "S" else 105.6), "ramp", Vector3.RIGHT, [[Vector3(float(bed[0]) * 2.0 - 0.04, tall, 0.04), Transform3D(Basis(), Vector3(0, 0.49 + tall * 0.5, float(bed[2]) + 0.03))]]])
	return out

func _take_shapes(body: Node3D, doors: Array = []) -> void:
	super(body, doors)
	var i := 500
	for w: Array in _walls():
		var c := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = w[0]
		c.shape = b
		c.name = "BodyShape%d" % i
		c.position = w[1]
		if w.size() > 2 and w[2] == true:
			c.set_meta(&"see_through", true)
		add_child(c)
		i += 1

func _walls() -> Array:
	return WALLS.get(what, [])

func _physics_process(dt: float) -> void:
	# The game puts the weight of a trailer that's hitched up where the small one has it. This one has it over its own wheels.
	if trailer and trailer.get("towed") != null and center_of_mass_offset != _hold:
		center_of_mass_offset = _hold
		center_of_mass = _hold
	if trailer and trailer.get("towed") != null and not _remote and not freeze and not sleeping:
		_calm(trailer.get("towed"))
	super(dt)

# A long, heavy trailer swings. The faster you go, the more of that is taken out, or it would push the car around.
func _calm(car_: Variant) -> void:
	if not is_instance_valid(car_):
		return
	var fast := clampf((linear_velocity.length() - 4.0) / 14.0, 0.0, 1.0)
	if fast <= 0.0 or what == "S":
		return
	var up := global_basis.y.normalized()
	var turn := (angular_velocity - (car_ as RigidBody3D).angular_velocity).dot(up)
	var heavy := mass
	for v in get_tree().get_nodes_in_group(&"vehicle"):
		if v is Vehicle and v.has_meta(&"on_deck") and is_same(v.get_meta(&"on_deck"), self):
			heavy += (v as Vehicle).mass
	var t := up * turn * heavy * PAIR * fast
	apply_torque(-t)
	(car_ as RigidBody3D).apply_torque(t)
