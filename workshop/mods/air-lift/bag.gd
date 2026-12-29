extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# An air bag at one wheel. It goes on the bare hub before anything else, and moves the place where the wheel hangs.
# The game treats it like any other part, so it's saved and every player sees it.

const Turn := preload("turn.gd")
const TYPE := "glovebox_airlift"
const SELF := "res://glovebox/mods/air-lift/bag.gd"
const FREE := 0.16           # how tall a loose one is
const IN := 0.20             # how far in from the wheel's middle the bag stands

var wheel: VehicleWheel
var side := 1.0
var big := 1.0
var own := 0.0               # where the wheel hangs without it
var place := Vector3.ZERO    # and where the hub is, without spacers
var up := 0.0                # how far it's lifted now
var sag := 0.0               # how much lower the car sits because the wheel leans
var gone := Callable()       # tells the lift that this one came off
var _parts := {}

static func data() -> Dictionary:
	return { type = TYPE, title = "Air lift bag", mass = 4.0, source = "maker:%s|make_bag:1" % SELF,
			boxes = [[Vector3(0.2, FREE + 0.03, 0.2), Transform3D(Basis(), Vector3(0, FREE * 0.5, 0))]] }

static func fit(car: Node, w: VehicleWheel) -> VehicleMount:
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = "AirBag_" + str(w.name)
	m.part_type = TYPE
	m.title = "Air lift bag"
	m.part_mass = 4.0
	m.set("wheel", w)
	m.set("side", -1.0 if w.position.x < 0.0 else 1.0)
	m.set("big", clampf(w.radius / 0.3, 0.8, 1.6))
	m.set("own", w.mount.y)
	m.set("place", w.mount)
	m.vehicle = car
	m.add_box(Vector3(0.24, 0.24, 0.24), Vector3(0, 0.08, 0), false)
	car.add_child(m)
	(car.get("mounts") as Array).append(m)
	m.set_mounted(false)
	return m

func fits(type: String, _is_engine := false) -> bool:
	return type == TYPE and is_instance_valid(wheel) and not wheel.mounted

func ray_hit(from: Vector3, dir: Vector3) -> float:
	return INF if is_instance_valid(wheel) and wheel.mounted else super(from, dir)

func ray_mesh(from: Vector3, dir: Vector3) -> float:
	return INF if is_instance_valid(wheel) and wheel.mounted else super(from, dir)

func set_look(src: String) -> void:
	super(src)
	_parts = {}

func set_mounted(on: bool) -> void:
	var was := mounted
	super(on)
	if was and not on:
		lift(0.0)
		if gone.is_valid():
			gone.call(self)
	set_process(on)
	_follow()

# Further down on the car hangs the wheel, so the car stands higher.
func lift(m: float) -> void:
	# In one go, like after loading: the spring starts afresh, or it would throw the car up.
	if absf(m - up) > 0.03 and is_instance_valid(wheel):
		wheel.contact = false
	up = m
	if is_instance_valid(wheel):
		wheel.mount.y = own - m + sag

func sink(m: float) -> void:
	sag = m
	if is_instance_valid(wheel):
		wheel.mount.y = own - up + m

func _process(_dt: float) -> void:
	_follow()

# The bottom rides on the axle, the top is bolted to the car.
func _follow() -> void:
	if not is_instance_valid(wheel):
		return
	var hub := wheel.mount - Vector3(0, sag + float(wheel.distance), 0)
	transform = Transform3D(Basis(), Vector3(place.x - side * IN * big, hub.y, place.z))
	# Where the game looks for a free place when you hold one: out at the hub, so you can reach it on big trucks too.
	base = Transform3D(Basis(), Vector3(place.x + side * 0.12 * big, hub.y, place.z))
	if not mounted or not is_instance_valid(_look):
		return
	if _parts.is_empty():
		for n: String in ["Rubber", "Top", "Arm"]:
			_parts[n] = _look.find_child(n, true, false)
	if _parts.Rubber == null:
		return
	var tall := clampf(own + 0.10 * big - hub.y, 0.07, 1.2) / big
	pose(_parts.Rubber, _parts.Top, tall)
	(_parts.Arm as Node3D).visible = true
	(_parts.Arm as Node3D).transform = Transform3D(Basis.from_scale(Vector3(side * IN, 1, 1)), Vector3.ZERO)

# Stretched out it gets thinner, pressed together it bulges.
static func pose(rubber: Node3D, top: Node3D, tall: float) -> void:
	var k := clampf(remap(tall, 0.08, 0.6, 1.12, 0.80), 0.78, 1.15)
	rubber.transform = Transform3D(Basis.from_scale(Vector3(k, tall - 0.026, k)), Vector3(0, 0.007, 0))
	top.position.y = tall - 0.012

# ---------- the model ----------

static var _made: Array = []
static var _mats := {}

static func make_bag(into: Node3D, _what: String) -> void:
	var k := 1.0
	var on: Node = into
	for i in 3:
		on = on.get_parent() if on else null
		if on and "side" in on and "big" in on:
			k = on.get("big")
	if _made.is_empty():
		_build()
	var by := {}
	for e: Array in _made:
		var m := MeshInstance3D.new()
		m.name = e[0]
		m.mesh = e[1]
		m.material_override = _mat(e[2])
		into.add_child(m)
		if e[3] != "":
			into.remove_child(m)
			(by[e[3]] as Node3D).add_child(m)
		by[e[0]] = m
	(by.Arm as Node3D).visible = false
	pose(by.Rubber, by.Top, FREE)
	into.transform = Transform3D(Basis.from_scale(Vector3.ONE * k), Vector3.ZERO)

static func _mat(n: String) -> Material:
	if not _mats.has(n):
		var m := StandardMaterial3D.new()
		match n:
			"rubber":
				m.albedo_color = Color(0.12, 0.12, 0.125)
				m.roughness = 0.72
			"paint":
				m.albedo_color = Color(0.90, 0.42, 0.06)
				m.roughness = 0.42
			"dark":
				m.albedo_color = Color(0.17, 0.17, 0.18)
				m.metallic = 0.6
				m.roughness = 0.45
			_:
				m.albedo_color = Color(0.62, 0.62, 0.63)
				m.metallic = 0.75
				m.roughness = 0.38
		_mats[n] = m
	return _mats[n]

const ROUND := 28

static func _build() -> void:
	# Three bellows, one unit tall. It's stretched to fit.
	var r := PackedVector2Array()
	for i in 37:
		var t := i / 36.0
		var bulge := absf(sin(t * PI * 3.0))
		r.append(Vector2(0.062 + 0.030 * pow(bulge, 0.62), t))
	var rubber := Turn.start()
	Turn.soft(rubber, r, ROUND)
	var rings := Turn.start()
	for y: float in [1.0 / 3.0, 2.0 / 3.0]:
		Turn.spin(rings, [Vector2(0.060, y - 0.035), Vector2(0.069, y - 0.028), Vector2(0.069, y + 0.028), Vector2(0.060, y + 0.035)], Vector3.ZERO, ROUND)
	var plate := func(up_: bool) -> Array:
		var s := 1.0 if up_ else -1.0
		var st := Turn.start()
		var edge := [Vector2(0.0, -0.007), Vector2(0.078, -0.007), Vector2(0.082, -0.004), Vector2(0.082, 0.004), Vector2(0.078, 0.007), Vector2(0.0, 0.007)]
		Turn.spin(st, edge, Vector3.ZERO, ROUND)
		var b := Turn.start()
		for i in 6:
			var a := TAU * i / 6.0
			var at := Vector3(cos(a) * 0.070, s * 0.007, sin(a) * 0.070)
			var nut := [Vector2(0.0075, 0.0), Vector2(0.0075, 0.005), Vector2(0.0055, 0.0065), Vector2(0.0, 0.0065)]
			if not up_:
				nut = [Vector2(0.0, -0.0065), Vector2(0.0055, -0.0065), Vector2(0.0075, -0.005), Vector2(0.0075, 0.0)]
			Turn.spin(b, nut, at, 6)
		if up_:
			# The air goes in at the top.
			Turn.spin(b, [Vector2(0.011, 0.007), Vector2(0.011, 0.018), Vector2(0.008, 0.020), Vector2(0.008, 0.034), Vector2(0.0, 0.034)], Vector3(0.022, 0, 0), 12)
		return [st.commit(), b.commit()]
	var top: Array = plate.call(true)
	var low: Array = plate.call(false)
	# From the plate to the hub: an arm one unit long, stretched to the wheel.
	var arm := Turn.start()
	var hx := [[0.0, 0.030, 0.012], [0.55, 0.026, 0.018], [1.0, 0.034, 0.030]]
	for i in 2:
		var a: Array = hx[i]
		var b: Array = hx[i + 1]
		for q: Array in [[1, 1, 1, -1, Vector3.UP], [-1, -1, -1, 1, Vector3.DOWN], [-1, 1, 1, 1, Vector3.BACK], [1, -1, -1, -1, Vector3.FORWARD]]:
			var v := [Vector3(a[0], q[0] * a[2], q[1] * a[1]), Vector3(b[0], q[0] * b[2], q[1] * b[1]), Vector3(b[0], q[2] * b[2], q[3] * b[1]), Vector3(a[0], q[2] * a[2], q[3] * a[1])]
			for j: int in [0, 2, 1, 0, 3, 2, 0, 1, 2, 0, 2, 3]:
				arm.set_normal(q[4])
				arm.add_vertex(v[j])
	_made = [["Rubber", rubber.commit(), "rubber", ""], ["Rings", rings.commit(), "steel", "Rubber"],
			["Bottom", low[0], "paint", ""], ["Bolts", low[1], "steel", "Bottom"], ["Top", top[0], "paint", ""], ["Bolts2", top[1], "steel", "Top"], ["Arm", arm.commit(), "dark", ""]]
	# The bottom plate lies on the arm.
