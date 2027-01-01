extends Node
# The fast engine and the high-grip wheels.
# This script builds their looks, and one copy of it sits on every car and does the boosting while they are fitted.

const Spacer := preload("spacer.gd")
const Boost := preload("boost.gd")
const Jet := preload("jet.gd")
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
const CALM := 0.6         # how much a car with it is held straight, whatever the tyres
const TURNS := Vector2(11.0, 17.0)   # m/s: the handbrake still swings the car round below the first, and never above the second
const COOL := 100.0       # it never overheats
const MODEL := "engine.glb"

const GRIP := 1.7         # times the car's own grip with four of them
const GRIP_SOFT := 1.0    # and sand counts as good ground
const WHEELS := { small = "wheel/wheel.tscn", big = "car07felnitire/car07felnitire.tscn", bike = "bike01_wheel/bike01_wheel.tscn", bus = "bus01_wheel_full/bus01_wheel_full.tscn" }
const RADIUS := { small = 0.3, big = 0.347, bike = 0.314, bus = 0.514 }
const WIDTH := { small = 0.17, big = 0.197, bike = 0.095, bus = 0.29 }
const MASS := { small = 17.0, big = 20.0, bike = 7.0, bus = 60.0 }
const CAR_SIZES := Vector2(0.1, 0.42)     # wheels the "fits any car" kind changes its size for

# How a wheel is set up. It's written into the wheel's own name for its looks, so it's saved and every player gets the same.
# f: takes the car's own wheel size. n: which look, see LOOKS. g: grip. b: stability. s: size. w: width.
const PLAIN := { f = 0.0, n = 0.0, g = GRIP, b = 0.5, s = 1.0, w = 1.0 }
const LIMITS := { f = Vector2(0, 1), n = Vector2(0, 2), g = Vector2(0.1, 3), b = Vector2(0, 1), s = Vector2(0.1, 1.5), w = Vector2(0.6, 2.5) }
const MARK := "|make_wheel"
# The looks: name, what it's called in wheels.glb, how much wider than the car's own tyre.
const LOOKS := [["Red", "", 1.0], ["NT03, semi slick", "NT", 1.18], ["Big rig show wheel", "Show", 1.25]]

static var _model: Node3D
static var _tried := false
static var _rim: StandardMaterial3D
static var _hg: TextMesh
static var _wheels := {}      # what is in wheels.glb

# --- what gets spawned ---

static func engine_data() -> Dictionary:
	var E: GDScript = load(ENGINES)
	var b: AABB = E.call("spec", V8).box
	return { type = "tld_" + V8, title = "Fast engine", mass = 90.0, engine = true, engine_kind = FAST,
			engine_load = { oil = float(E.call("oil_cap_of", FAST)), caps = {} }, source = "maker:%s|make_engine:fast" % SELF,
			boxes = [[b.size, Transform3D(Basis(), b.get_center())]] }

static func wheel_data(size: String, how := {}) -> Dictionary:
	var h := PLAIN.duplicate()
	h.f = 1.0 if size == "small" else 0.0
	h.merge(how, true)
	var r: float = RADIUS[size] * h.s
	return { type = "wheel", title = ("Low-grip wheel" if h.g < 0.999 else "High-grip wheel") if not plain(h) else ["Red wheel", "NT03 wheel", "Big rig wheel"][clampi(roundi(h.n), 0, 2)], mass = MASS[size], tyre = true,
			source = "maker:%s%s:L~%s%s#%s" % [SELF, MARK, DIR, WHEELS[size], write(h)], boxes = [[Vector3(WIDTH[size] * h.w * minf(1.0, h.s / 0.7), r * 2.0, r * 2.0), Transform3D()]] }

static func write(h: Dictionary) -> String:
	return ",".join(PLAIN.keys().map(func(k: String) -> String: return "%s=%.3f" % [k, h[k]]))

static func read(src: String) -> Dictionary:
	var out := PLAIN.duplicate()
	for e in src.get_slice("#", 1).split(",") if src.contains("#") else PackedStringArray():
		var k := e.get_slice("=", 0)
		if out.has(k) and e.get_slice("=", 1).is_valid_float():
			out[k] = clampf(e.get_slice("=", 1).to_float(), LIMITS[k].x, LIMITS[k].y)
	return out

# One of ours that only looks good: as much grip as the car's own.
static func plain(h: Dictionary) -> bool:
	return absf(h.g - 1.0) <= 0.001 and h.b <= 0.001

static func is_grip(src: String) -> bool:
	return src.begins_with("maker:" + SELF + MARK)

static func spacer_data(mm: float) -> Dictionary:
	return Spacer.data(mm)

# --- looks ---

static func home_frame(_what: String) -> Transform3D:
	return Transform3D()

static func make_engine(into: Node3D, what: String) -> void:
	if what.begins_with("jet"):
		Jet.make(into)
		return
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
	if bool(Boost.v8(into, what)):
		return
	E.call("make", into, V8)
	for c: MeshInstance3D in into.find_children("*", "MeshInstance3D", true, false):
		c.material_override = _paint()

static func make_wheel(into: Node3D, what: String) -> void:
	var h := read(what)
	var wide := 1.0
	if h.n > 0.5 and not what.contains("bike") and _own_wheel(into, roundi(h.n), what):
		wide = LOOKS[roundi(h.n)][2]
	else:
		(load(FOUND) as GDScript).call("make_wheel", into, what.get_slice("#", 0))
		for c: Node in into.get_children():
			if c is MeshInstance3D and not VehiclePart.is_tyre(c):
				(c as MeshInstance3D).material_override = _paint()
		_letters(into, what.begins_with("R"), what.contains("bike"))
	# Small ones get narrower too, or they would look like rollers.
	var k := Vector3(h.w * minf(1.0, h.s / 0.7), h.s, h.s)
	var across := 0.0
	var on := _wheel_of(into)
	if on and h.f > 0.5:
		var own := own_size(on)
		var mine := _tyre_box(into, into)
		if own.radius >= CAR_SIZES.x and own.radius <= CAR_SIZES.y and mine.size.y > 0.1:
			k.y *= own.radius * 2.0 / mine.size.y
			k.z = k.y
			k.x *= own.width * wide / maxf(mine.size.x, 0.05)
			across = own.middle - mine.get_center().x * k.x
	into.transform = Transform3D(Basis.from_scale(k), Vector3(across, 0, 0)) * into.transform

# One of the two wheels from wheels.glb, as big as the wheel it stands in for. Further away the rim has fewer triangles.
static func _own_wheel(into: Node3D, look: int, what: String) -> bool:
	if _wheels.is_empty():
		_wheels["none"] = null
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(SELF.get_base_dir().path_join("wheels.glb")), "", st) == OK:
			var made := doc.generate_scene(st)
			for m: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
				_wheels[str(m.name)] = m.mesh
			made.free()
	var n: String = LOOKS[look][1]
	if not _wheels.has(n + "_Rim"):
		return false
	var size := "small"
	for s: String in WHEELS:
		if what.contains(WHEELS[s]):
			size = s
	var k := Vector3(WIDTH[size] * LOOKS[look][2] / (_wheels[n + "_Tire"] as Mesh).get_aabb().size.x, RADIUS[size] / 0.3, RADIUS[size] / 0.3)
	for e: Array in [["Tire", 0.0, 90.0], ["Rim", 0.0, 9.0], ["RimLow", 9.0, 90.0]]:
		var m := MeshInstance3D.new()
		m.name = e[0]
		m.mesh = _wheels[n + "_" + e[0]]
		m.visibility_range_begin = e[1]
		m.visibility_range_end = e[2]
		m.set_meta(&"tld_no_wear", true)
		m.transform = Transform3D(Basis(Vector3.UP, PI if what.begins_with("R") else 0.0) * Basis.from_scale(k), Vector3.ZERO)
		into.add_child(m)
	return true

# White HG on the side of the tyre, twice.
static func _letters(into: Node3D, right: bool, thin: bool) -> void:
	var tyre := _tyre_box(into, into)
	if tyre.size.y < 0.1:
		return
	if _hg == null:
		_hg = TextMesh.new()
		_hg.text = "HG"
		_hg.font_size = 64
		_hg.pixel_size = 0.0016
		_hg.depth = 0.003
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.95, 0.95, 0.92)
		m.roughness = 0.8
		_hg.material = m
	var out := 1.0 if right else -1.0
	var r := tyre.size.y * 0.5
	var at := 0.91 if thin else 0.83
	for turn: float in [0.0, PI]:
		var l := MeshInstance3D.new()
		l.name = "HG"
		l.mesh = _hg
		l.set_meta(&"glovebox_letters", true)
		var up := Vector3(0, cos(turn), sin(turn))
		var z := Vector3(out, 0, 0)
		l.transform = Transform3D(Basis(up.cross(z), up, z).scaled(Vector3.ONE * (0.55 if thin else r / 0.3)), Vector3(tyre.get_center().x + out * (tyre.size.x * 0.5 + 0.001), up.y * r * at, up.z * r * at))
		into.add_child(l)

static func _wheel_of(n: Node) -> VehicleWheel:
	for i in 3:
		n = n.get_parent() if n else null
		if n is VehicleWheel:
			return n
	return null

static func _tyre_box(n: Node, frame: Node3D) -> AABB:
	var tyres := n.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return VehiclePart.is_tyre(m) and not str(frame.get_path_to(m)).begins_with("Look"))
	return VehicleMount._bounds_in(n, frame, tyres) if not tyres.is_empty() else AABB()

# The wheel this car came with.
static func own_size(w: VehicleWheel) -> Dictionary:
	if not w.has_meta(&"glovebox_own"):
		var b := _tyre_box(w, w)
		var r := float(w.get_meta(&"own_radius", w.radius))
		var ok := b.size.y > 0.1
		w.set_meta(&"glovebox_own", { radius = b.size.y * 0.5 if ok else r, width = b.size.x if ok else r * 0.57, middle = b.get_center().x if ok else 0.0 })
	return w.get_meta(&"glovebox_own")

static func paint() -> StandardMaterial3D:
	return _paint()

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
var _pulled := 0.0
var _diesel := 0.0        # litres of diesel in the tank while the fast engine is in
var _fuel := 0.0
var _seen := -1
var _full := 0.0          # the fast engine's whole push on this car
var stable := 0.0         # 0 to 1, how much the wheels hold the car straight and upright
var _t := 0.0
var _kind := ""
var _own_com := 0.0
var _low := -INF

func _ready() -> void:
	car = get_parent()
	own_grip = float(car.get("grip"))
	own_ground = float(car.get("min_ground_grip"))
	own_side = float(car.get("side_grip"))
	own_power = float(car.get("engine_power"))
	_kind = str(car.get("vclass"))
	if _kind != "bike":
		var on := {}
		for n in Spacer.STACK:
			for w: Node in (car.get("mounts") as Array).duplicate():
				if w is VehicleWheel and (w as VehicleWheel).radius > 0.15:
					on[w] = Spacer.fit(car, w, on.get(w), n + 1)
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
	var jet := Jet.is_jet(str(m.get("look_src")))
	_full = maxf(float(car.get("engine_force")), weight * (Jet.PULL if jet else PULL))
	car.set("engine_force", _full)
	car.set("max_speed", Jet.TOP if jet else TOP)
	car.set("top_speed", (Jet.TOP if jet else TOP) * 3.5)
	if "_base_force" in car:
		car.set("_base_force", car.get("engine_force"))
		car.set("_base_power", weight * POWER)
	car.set("engine_power", weight * POWER)

func _physics_process(dt: float) -> void:
	if fast and "engine_temp" in car and float(car.get("engine_temp")) > COOL:
		car.set("engine_temp", COOL)
	if car.get("_remote") != true and (fast or _diesel > 0.0):
		_drink()
	# A parked car is left alone: touching it would keep it awake, and the game would go on working out all of its physics.
	var body := car as RigidBody3D
	if not body.sleeping and (body.linear_velocity.length_squared() > 2.0 or car.call("driver") != null):
		if fast:
			_ease()
		if stable > 0.0 or fast:
			_steady(dt, maxf(stable, CALM if fast else 0.0))
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.25
	if body.sleeping and _seen == int(car.get("_mount_version")):
		return
	_seen = int(car.get("_mount_version"))
	var on := 0
	var good := 0
	var grips := 0.0
	var calm := 0.0
	var sure := 0.0
	for m: Node in car.get("mounts"):
		if m is VehicleWheel and m.mounted:
			on += 1
			if is_grip(m.look_src) and not m.has_meta(&"no_tyre"):
				var h := read(m.look_src)
				if not plain(h):
					good += 1
					grips += h.g
					calm += h.b * minf(h.g, 1.0)          # slippery ones are there to slide
					sure += float(h.g > 0.999)
				# The game doesn't believe in wheels under 10 cm and would keep the old height for them.
				var look: Variant = m.get("_look")
				if is_instance_valid(look):
					var b: AABB = m.call("_bounds_in", look, m, [])
					if b.size.y > 0.01 and b.size.y <= 0.1:
						m.radius = b.size.y * 0.5
	var k := sure / float(maxi(on, 1))
	stable = calm / float(maxi(on, 1))
	var g := own_grip * (1.0 + (grips - good) / float(maxi(on, 1)))
	car.set("grip", g)
	_balance()
	# Tall cars would roll over with this much grip, so theirs stops short of that sideways.
	if good > 0:
		_measure()
	car.set("side_grip", clampf(minf(tip * 0.7, 1.5) / g, minf(own_side, own_grip * own_side / g), own_side) if good > 0 else own_side)
	car.set("min_ground_grip", lerpf(own_ground, maxf(own_ground, GRIP_SOFT), k))

# Stable wheels also bring the car's balance point closer to the road.
# The suspension moves all the time, so small differences don't count. Following them would rock the car and never let it rest.
func _balance() -> void:
	var body := car as RigidBody3D
	var now := body.center_of_mass.y
	if absf(now - _low) > 0.0005:
		_own_com = now        # the game's own, or it worked it out again
		_low = -INF
	var ground := 0.0
	for m: Node in car.get("mounts"):
		if m is VehicleWheel and m.mounted:
			ground = minf(ground, (m as Node3D).position.y - float(m.get("radius")))
	var want := lerpf(_own_com, minf(_own_com, ground + 0.12), stable * 0.75) if _kind != "bike" else _own_com
	if absf(want - now) > (0.04 if is_finite(_low) and stable > 0.0 else 0.002):
		body.center_of_mass.y = want
	_low = body.center_of_mass.y

func _measure() -> void:
	var half := 0.0
	var ground := 0.0
	for m: Node in car.get("mounts"):
		if m is VehicleWheel:
			half = maxf(half, absf((m as Node3D).position.x))
			ground = minf(ground, (m as Node3D).position.y - float(m.get("radius")))
	var high: float = (car as RigidBody3D).center_of_mass.y - ground
	tip = half / high if half > 0.2 and high > 0.05 else 9.0

# The fast engine runs on petrol, diesel or any mix of them. The game only lets an engine have one kind, so while this one is in,
# diesel counts as petrol. How much of it was diesel is remembered, and it's diesel again for the next engine.
func _drink() -> void:
	var key := "tank_diesel" if "tank_diesel" in car else ("fuel_diesel" if "fuel_diesel" in car else "")
	if key == "":
		return
	var own_tank := key == "tank_diesel"     # the starter car keeps the two apart, other cars count it as part of the fuel
	var fuel := float(car.get("fuel"))
	if _diesel > 0.0 and fuel < _fuel:
		_diesel *= clampf(fuel / maxf(_fuel, 0.001), 0.0, 1.0)     # burned or drained
	if fast:
		var d := float(car.get(key))
		if d > 0.0:
			_diesel += d
			car.set(key, 0.0)
			if own_tank:
				fuel += d
				car.set("fuel", fuel)
	elif _diesel > 0.0:
		_diesel = minf(_diesel, fuel)
		car.set(key, maxf(float(car.get(key)), 0.0) + _diesel)
		if own_tank:
			fuel -= _diesel
			car.set("fuel", fuel)
		_diesel = 0.0
	_fuel = fuel

# In a turn or a slide the fast engine only pushes as hard as the tyres can take, or the back would swing round.
func _ease() -> void:
	var body := car as RigidBody3D
	if car.get("_remote") == true or body.freeze or _full <= 0.0:
		return
	var v := body.linear_velocity
	var side := absf(v.dot(body.global_basis.x.normalized())) / maxf(v.length(), 4.0)
	var bend := clampf(absf(float(car.get("steer"))) / maxf(float(car.get("max_steer")), 0.01) * 3.0 + side * 6.0, 0.0, 1.0)
	var hold := 0.0
	for m: Node in car.get("mounts"):
		if m is VehicleWheel and m.mounted and m.contact and m.driven:
			hold += maxf(float(car.get("spring")) * float(m.compression), 0.0) * maxf(float(VehicleSurfaces.info(m.surface).grip), float(car.get("min_ground_grip")))
	hold *= float(car.get("grip"))
	var f := lerpf(_full, minf(_full, hold * 0.55), bend) if hold > 0.0 else _full
	car.set("_base_force" if "_base_force" in car else "engine_force", f)

# Keeps the car upright and pointed where it's going. It only works against the road, so jumps and slow handbrake turns still feel right.
func _steady(dt: float, much: float) -> void:
	if car.get("_remote") == true or (car as RigidBody3D).freeze or _kind == "bike":
		return
	var body := car as RigidBody3D
	var up := Vector3.ZERO
	var on := 0
	for m: Node in car.get("mounts"):
		if m is VehicleWheel and m.mounted and m.contact:
			up += m.ground_normal
			on += 1
	if on < 2:
		return
	up = up.normalized()
	var b := body.global_basis.orthonormalized()
	var ahead := -b.z
	var turn := body.angular_velocity
	# Rolling: pull the top back over the wheels, harder the more it leans, and slow the roll itself.
	var lean := up.cross(b.y).dot(ahead)
	if absf(lean) > 0.02 and b.y.dot(up) > 0.2:
		var roll := turn.dot(ahead)
		var push := -(lean * 45.0 + roll * 8.0) * much
		if signf(push) != signf(lean):
			turn += ahead * push * dt
	# Spinning out: when the car slides at an angle, turn the nose back towards where it's going.
	var v := body.linear_velocity
	v -= up * v.dot(up)
	var going := v.dot(ahead)
	var braked: bool = car.get("handbrake_on") == true or car.get("handbrake_input") == true
	_pulled = maxf(_pulled, v.length()) if braked else 0.0     # goes by the speed when it was pulled, so it doesn't let go halfway
	var share := smoothstep(TURNS.x, TURNS.y, _pulled) * 2.0 if braked else 1.0
	if v.length() > (3.0 if braked else 6.0) and going > 0.0 and share > 0.0:
		var slide := ahead.cross(v.normalized()).dot(up)
		var extra := clampf((absf(slide) - 0.04) * 10.0, 0.0, 1.0)
		turn += up * (slide * 26.0 - turn.dot(up) * 6.0) * minf(much * share, 1.2) * extra * dt
	if not turn.is_equal_approx(body.angular_velocity):
		body.angular_velocity = turn

# New numbers for the grip wheels that are on this car. A car without any gets a set, in the size you picked.
# Whoever the car belongs to makes the change, and the game tells everyone. Says how many wheels it was, below zero for new ones.
func tune(how: Dictionary, size := "small") -> int:
	var has := 0
	var bare := 0
	for m: Node in car.get("mounts"):
		if m is VehicleWheel and m.mounted:
			has += int(is_grip(m.look_src))
			bare += int(float(m.radius) > 0.15)
	if has + bare > 0:
		if car.get("_remote") == true:
			_tune.rpc_id(int(car.call("_owner_id")) if car.has_method("_owner_id") else 1, how, size)
		else:
			_tune(how, size)
	return has if has > 0 else -bare

@rpc("any_peer", "call_remote", "reliable")
func _tune(how: Dictionary, size := "small") -> void:
	if car.get("_remote") == true:
		return
	var list: Array = car.get("mounts")
	var none := not list.any(func(m: Node) -> bool: return m is VehicleWheel and m.mounted and is_grip(m.look_src))
	for i in list.size():
		var m: Node = list[i]
		if not (m is VehicleWheel and m.mounted) or (float(m.radius) <= 0.15 if none else not is_grip(m.look_src)):
			continue
		var h := read(m.look_src) if not none else _suited(m, size)
		for k: String in ["n", "g", "b", "s", "w"]:
			if how.get(k) is float and is_finite(how[k]):
				h[k] = clampf(how[k] * (float(h.get("fit", 1.0)) if k == "s" else 1.0), LIMITS[k].x, LIMITS[k].y)
		var look: String = m.look_src.get_slice("#", 0)
		if none:
			look = wheel_data(h.kind).source.get_slice("#", 0)
			if m.position.x > 0.0:
				look = look.replace(":L~", ":R~")
		car.call("_change_mount", i, true, m.part_color, look + "#" + write(h), str(m.get_meta(&"engine_kind", "")), true if none else not m.has_meta(&"no_tyre"), int(m.get_meta(&"fez_state", -1)))
	_t = 0.0

# One more spacer on every wheel, one less, or all of them off. The wheels stay on. Says how many are on every wheel then, below zero if it's full.
func spacer_set(mm: float, what: int) -> int:
	var now := _piles()
	var most: int = now.values().max() if not now.is_empty() else 0
	if what > 0 and most >= Spacer.STACK and now.values().min() >= Spacer.STACK:
		return -1
	if car.get("_remote") == true:
		_spacer_set.rpc_id(int(car.call("_owner_id")) if car.has_method("_owner_id") else 1, mm, what)
	else:
		_spacer_set(mm, what)
	return mini(most + 1, Spacer.STACK) if what > 0 else maxi(most - 1, 0) if what < 0 else 0

# How many are on each wheel.
func _piles() -> Dictionary:
	var out := {}
	for m: Node in car.get("mounts"):
		if str(m.get("part_type")) == Spacer.TYPE:
			out[m.get("wheel")] = int(out.get(m.get("wheel"), 0)) + int(m.mounted)
	return out

@rpc("any_peer", "call_remote", "reliable")
func _spacer_set(mm: float, what: int) -> void:
	if car.get("_remote") == true or not is_finite(mm):
		return
	var list: Array = car.get("mounts")
	var src: String = Spacer.data(mm).source
	for i in list.size():
		var m: Node = list[i]
		if str(m.get("part_type")) != Spacer.TYPE:
			continue
		var under: Variant = m.get("under")
		var over: Variant = m.get("over")
		if what > 0 and not m.mounted and (under == null or under.mounted) and not m.has_meta(&"glovebox_new"):
			if under == null or not under.has_meta(&"glovebox_new"):
				car.call("_change_mount", i, true, Color.WHITE, src)
				m.set_meta(&"glovebox_new", true)
		elif m.mounted and (what == 0 or what < 0 and (over == null or not over.mounted) and not (over != null and over.has_meta(&"glovebox_new"))):
			car.call("_change_mount", i, false, Color.WHITE, src)
			m.set_meta(&"glovebox_new", true)
	for m: Node in list:
		m.remove_meta(&"glovebox_new")

# Which wheel to use on this hub. "Fits the car" only stretches so far, so bikes and buses get their own kind in the right size.
func _suited(m: VehicleWheel, size: String) -> Dictionary:
	var h := PLAIN.duplicate()
	h.kind = size if WHEELS.has(size) else "small"
	if h.kind == "small":
		var r: float = own_size(m).radius
		if _kind == "bike":
			h.kind = "bike"
		elif r > CAR_SIZES.y:
			h.kind = "bus"
		if h.kind == "small":
			h.f = 1.0
		else:
			h.fit = r / float(RADIUS[h.kind])
	return h
