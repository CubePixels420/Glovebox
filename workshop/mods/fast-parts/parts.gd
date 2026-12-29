extends Node
# The fast engine and the high-grip wheels.
# This script builds their looks, and one copy of it sits on every car and does the boosting while they are fitted.

const SELF := "res://glovebox/mods/fast-parts/parts.gd"
const FOUND := "res://addons/tld_items/tld_found_parts.gd"
const ENGINES := "res://addons/tld_items/tld_engines.gd"
const PART := "res://addons/tld_items/car01_part.tscn"
const DIR := "assets/items/pickupable/parts/variation/"

# The game reads this as the big V8, so a save or a friend without Glovebox still gets a working engine. Only Glovebox knows it's the fast one.
const FAST := "car07_full:car07engine1"
const V8 := "car07engine1"
const PULL := 12.0        # m/s2 at full throttle, before the tyres give up
const POWER := 380.0      # watts for every kilogram, about 500 hp per tonne
const TOP := 90.0         # m/s, 324 km/h
const COOL := 100.0       # it never overheats
const MODEL := "engine.glb"

const GRIP := 1.7         # times the car's own grip with four of them
const GRIP_SOFT := 1.0    # and sand counts as good ground
const WHEELS := { small = "wheel/wheel.tscn", big = "car07felnitire/car07felnitire.tscn", bus = "bus01_wheel_full/bus01_wheel_full.tscn" }

static var _model: Node3D
static var _tried := false
static var _rim: StandardMaterial3D

# --- what gets spawned ---

static func engine_data() -> Dictionary:
	var E: GDScript = load(ENGINES)
	var b: AABB = E.call("spec", V8).box
	return { type = "tld_" + V8, title = "Fast engine", mass = 90.0, engine = true, engine_kind = FAST,
			engine_load = { oil = float(E.call("oil_cap_of", FAST)), caps = {} }, source = "maker:%s|make_engine:fast" % SELF,
			boxes = [[b.size, Transform3D(Basis(), b.get_center())]] }

static func wheel_data(size: String) -> Dictionary:
	var r: float = { small = 0.3, big = 0.347, bus = 0.514 }[size]
	return { type = "wheel", title = "High-grip wheel", mass = 60.0 if size == "bus" else 17.0, tyre = true,
			source = "maker:%s|make_wheel:L~%s%s" % [SELF, DIR, WHEELS[size]], boxes = [[Vector3(0.2, r * 2.0, r * 2.0), Transform3D()]] }

# --- looks ---

static func home_frame(_what: String) -> Transform3D:
	return Transform3D()

static func make_engine(into: Node3D, _what: String) -> void:
	var E: GDScript = load(ENGINES)
	var room: AABB = E.call("spec", V8).box
	var m := _own_model()
	if m:
		var look := m.duplicate() as Node3D
		into.add_child(look)
		var b := VehicleMount._bounds_in(look, into, [])
		if b.size.y > 0.001:
			var k := minf(room.size.x / maxf(b.size.x, 0.001), minf(room.size.y * 1.25 / b.size.y, room.size.z / maxf(b.size.z, 0.001)))
			look.transform = Transform3D(Basis.from_scale(Vector3.ONE * k), Vector3.ZERO) * look.transform
			b = VehicleMount._bounds_in(look, into, [])
			look.position += Vector3(room.get_center().x, room.position.y, room.get_center().z) - Vector3(b.get_center().x, b.position.y, b.get_center().z)
		return
	E.call("make", into, V8)
	for c: MeshInstance3D in into.find_children("*", "MeshInstance3D", true, false):
		c.material_override = _paint()

static func make_wheel(into: Node3D, what: String) -> void:
	(load(FOUND) as GDScript).call("make_wheel", into, what)
	for c: Node in into.get_children():
		if c is MeshInstance3D and not VehiclePart.is_tyre(c):
			(c as MeshInstance3D).material_override = _paint()

static func _paint() -> StandardMaterial3D:
	if _rim == null:
		_rim = StandardMaterial3D.new()
		_rim.albedo_color = Color(0.85, 0.16, 0.05)
		_rim.metallic = 0.4
		_rim.roughness = 0.35
	return _rim

# A model of your own for the engine: glovebox/mods/fast-parts/engine.glb
static func _own_model() -> Node3D:
	if _tried:
		return _model
	_tried = true
	var path := SELF.get_base_dir().path_join(MODEL)
	if not FileAccess.file_exists(path):
		return null
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(path), "", st) != OK:
		return null
	var made := doc.generate_scene(st) as Node3D
	if made == null or made.find_children("*", "MeshInstance3D", true, false).is_empty():
		return null
	# Keep the shapes only: no bones, animations or lights.
	_model = Node3D.new()
	for m: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
		var c := MeshInstance3D.new()
		c.name = "Model"
		c.mesh = m.mesh
		c.material_override = m.material_override
		for i in m.get_surface_override_material_count():
			c.set_surface_override_material(i, m.get_surface_override_material(i))
		var x := Transform3D()
		var n: Node = m
		while n:
			if n is Node3D:
				x = (n as Node3D).transform * x
			n = n.get_parent()
		c.transform = x
		_model.add_child(c, true)
	made.free()
	return _model

# --- on the car ---

var car: Node
var own_grip := -1.0
var own_ground := 0.0
var own_side := 1.0
var own_power := 0.0
var tip := 9.0            # sideways grip at which the car would roll over
var fast := false
var _t := 0.0

func _ready() -> void:
	car = get_parent()
	own_grip = float(car.get("grip"))
	own_ground = float(car.get("min_ground_grip"))
	own_side = float(car.get("side_grip"))
	own_power = float(car.get("engine_power"))
	engine_changed()

func _mount() -> Node:
	for m: Node in car.get("mounts"):
		if m.has_meta(&"engine"):
			return m
	return null

# The game calls this on everything that sits on the car, right after it has worked out the engine's numbers.
func engine_changed() -> void:
	var m := _mount()
	fast = m != null and str(m.get_meta(&"engine_kind", "")) == FAST
	if not fast:
		if not "_base_force" in car:
			car.set("engine_power", own_power)   # the starter car doesn't put this back itself
		return
	var weight := float(car.get("base_mass"))
	if weight <= 0.0:
		weight = float(car.get("mass"))
	car.set("engine_force", maxf(float(car.get("engine_force")), weight * PULL))
	car.set("max_speed", TOP)
	car.set("top_speed", TOP * 3.5)
	if "_base_force" in car:
		car.set("_base_force", car.get("engine_force"))
		car.set("_base_power", weight * POWER)
	car.set("engine_power", weight * POWER)

func _physics_process(dt: float) -> void:
	if fast and "engine_temp" in car and float(car.get("engine_temp")) > COOL:
		car.set("engine_temp", COOL)
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.25
	var on := 0
	var good := 0
	for m: Node in car.get("mounts"):
		if m is VehicleWheel and m.mounted:
			on += 1
			if m.look_src.begins_with("maker:%s|make_wheel" % SELF) and not m.has_meta(&"no_tyre"):
				good += 1
	var k := float(good) / float(maxi(on, 1))
	var g := own_grip * lerpf(1.0, GRIP, k)
	car.set("grip", g)
	# Tall cars would roll over with this much grip, so theirs stops short of that sideways.
	if good > 0:
		_measure()
	car.set("side_grip", clampf(minf(tip * 0.7, 1.5) / g, minf(own_side, own_grip * own_side / g), own_side) if good > 0 else own_side)
	car.set("min_ground_grip", lerpf(own_ground, maxf(own_ground, GRIP_SOFT), k))

func _measure() -> void:
	var half := 0.0
	var ground := 0.0
	for m: Node in car.get("mounts"):
		if m is VehicleWheel:
			half = maxf(half, absf((m as Node3D).position.x))
			ground = minf(ground, (m as Node3D).position.y - float(m.get("radius")))
	var high: float = (car as RigidBody3D).center_of_mass.y - ground
	tip = half / high if half > 0.2 and high > 0.05 else 9.0
