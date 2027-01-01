extends "res://addons/tld_items/tld_car.gd"
# The RV. Under the skin it's one of the game's own cars, so driving, saving, lights, radio, fuel, taking parts off and
# playing together all work the way they do everywhere else. Only what's different about an RV is in here.

const Body := preload("body.gd")
const Fit := preload("fit.gd")
const Dash := preload("dash.gd")
const Toilet := preload("toilet.gd")
const Kit := preload("kit.gd")
const Beds := preload("beds.gd")
const Stow := preload("stow.gd")
const Loft := preload("loft.gd")
const Canopy := preload("canopy.gd")
const Wear := preload("wear.gd")
const AHEAD_OF := "res://addons/tld_items/tld_car_ahead.gd"      # the game gets the bodies of cars ready before it needs them
const DONOR := "res://assets/items/cars/full/car07_full/car07_full.tscn"
const KILOS := 2700.0
const INSIDE := AABB(Vector3(-1.12, 0.05, -2.5), Vector3(2.24, 2.4, 6.0))

var fit: Node3D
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
	# The game builds a car from this file, so for a moment the file is the RV.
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
				o.open_angle = 1.047
			"Fldoor":
				o.open_angle = -1.134
			"Frdoor":
				o.open_angle = 1.134
	for p: Array in works.get("_pedals"):
		match str(p[4]):
			"gas": p[3] = 9.0
			"brake": p[3] = -13.0
			"handbrake":
				p[2] = [1, 0, 0]
				p[3] = -24.0
				p[5] = false
	Canopy.add_switch(self)
	fit = Fit.new()
	fit.name = "Fit"
	fit.car = self
	add_child(fit)
	var dash := Dash.new()
	dash.name = "Dash"
	dash.car = self
	dash.fit = fit
	add_child(dash)
	var wc := Toilet.new()
	wc.name = "Toilet"
	wc.car = self
	wc.fit = fit
	add_child(wc)
	var kit := Kit.new()
	kit.name = "Kit"
	kit.car = self
	add_child(kit)
	var beds := Beds.new()
	beds.name = "Beds"
	beds.car = self
	beds.first = BED
	add_child(beds)
	var canopy := Canopy.new()
	canopy.name = "Canopy"
	canopy.car = self
	canopy.fit = fit
	add_child(canopy)
	var stow := Stow.new()
	stow.name = "Stow"
	stow.car = self
	stow.fit = fit
	add_child(stow)
	var loft := Loft.new()
	loft.name = "Loft"
	loft.car = self
	add_child(loft)
	# The ladder at the back goes up to the roof.
	var climb := Ladder.new()
	climb.name = "RoofLadder"
	var c := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.42, 2.5, 0.6)
	c.shape = b
	climb.add_child(c)
	climb.position = at(0.87, -3.78, 1.85)
	add_child(climb)
	var inside: Array[AABB] = [INSIDE]
	cargo_zones = inside
	_own_wear()

# ---------- dirt, rust and paint ----------

func _apply_wear() -> void:
	var saved := _cond_saved.duplicate()
	super()
	_own_wear()
	for piece: String in saved:
		set_condition(piece, saved[piece])
	Paintwork.show_all(self)

# The RV's own panels, walls and furniture come after what the game has found, so older saves still fit.
func _own_wear() -> void:
	if not is_instance_valid(fit):
		return
	for piece: String in _cond:
		if (_cond[piece] as Array).any(Wear.ours):
			return
	for mi: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.has_meta(&"tld_no_wear"):
			continue
		var piece := _cond_piece(mi)
		if get_node_or_null(NodePath(piece)) is VehicleWheel:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if not Wear.takes(m):
				continue
			if not _cond.has(piece):
				_cond[piece] = []
			(_cond[piece] as Array).append([mi, i, Wear.tip_of(m), Wear.START, m.resource_name in Wear.PAINT])
			mi.set_surface_override_material(i, Wear.made(m as BaseMaterial3D, Wear.START))

func _slot_mat(s: Array, level: int, piece := "") -> Material:
	if not Wear.ours(s):
		return super(s, level, piece)
	var m := Wear.made((s[0] as MeshInstance3D).mesh.surface_get_material(int(s[1])) as BaseMaterial3D, level)
	if bool(s[4]) and Paintwork.shows(str(s[2]), level):
		Paintwork.set_albedo(m, Paintwork.colour(self, piece, str(s[2]), Paintwork.albedo(m)))
	return m

# Everything in here comes clean: the wire brush, the sponge and the spray each take off one step at a time.
func _targets(piece: String, tool: String) -> PackedInt32Array:
	var slots: Array = _cond.get(piece, [])
	if not slots.any(Wear.ours):
		return super(piece, tool)
	var worst := -1
	for s: Array in slots:
		worst = maxi(worst, int(s[3]))
	var out := PackedInt32Array()
	for s: Array in slots:
		out.append(int(s[3]) - 1 if int(s[3]) == worst and worst > 0 and (tool == "brush" or worst < 3) else -1)
	return out

# The game lays a second copy of the whole mesh over it for every surface while you rub. With this many that would be slow.
func preview(piece: String, tool: String, f: float) -> void:
	var slots: Array = _cond.get(piece, [])
	var own := slots.filter(Wear.ours)
	if own.is_empty():
		super(piece, tool, f)
		return
	var to := _targets(piece, tool) if tool != "" and f > 0.001 else PackedInt32Array()
	for i in slots.size():
		var s: Array = slots[i]
		if not Wear.ours(s) or not is_instance_valid(s[0]):
			continue
		var m := (s[0] as MeshInstance3D).get_surface_override_material(int(s[1])) as ShaderMaterial
		if m:
			m.set_shader_parameter(&"wear", lerpf(float(s[3]), float(to[i]), clampf(f, 0.0, 1.0)) if i < to.size() and to[i] >= 0 else float(s[3]))

# Everything between the windscreen and the back wall.
func cabin() -> AABB:
	var a := at(-1.12, 2.75, 0.55)
	var b := at(1.12, -3.46, 2.95)
	return AABB(a, Vector3.ZERO).expand(b).abs()

# How open it is, from 0 to 1: windows, roof hatch and doors.
func windows_open() -> float:
	var sum := 0.0
	for e: Dictionary in fit.list if is_instance_valid(fit) else []:
		var n := str(e.name)
		if n.contains("sash") or n.contains("slider") or n.contains("VentWindow") or n == "WindowL" or n == "WindowR":
			sum += float(e.amount) * 0.55
		elif n == "RoofVentLid":
			sum += float(e.amount) * 0.35
	for o: VehicleOpening in openings:
		if str(o.name) in ["Fldoor", "Frdoor", "Housedoor"]:
			sum += clampf(o.amount * 1.5, 0.0, 1.0)
	return clampf(sum, 0.0, 1.0)

# A motorhome weighs twice what this engine is used to.
func _engine() -> void:
	super()
	engine_force *= 1.3
	engine_power *= 1.7
	_base_force = engine_force
	_base_power = engine_power

func _look_box(_body: Node3D) -> AABB:
	return AABB(at(-1.15, 3.3, 0.45), Vector3(2.3, 2.57, 6.9))

func _find_openings(body: Node3D) -> Array:
	var out: Array = await super(body)      # the game makes a car a bit at a time
	var hd := body.get_node(^"Slots/HouseDoorSlot/HouseEntry")
	out.append([hd, 2.65, "housedoor", Vector3.UP])
	for h: Array in [["L1", 1.745], ["L2", 1.745], ["R1", -1.745]]:
		var n := body.get_node(NodePath("Slots/Hatch%sSlot/Hatch%s" % [h[0], h[0]]))
		n.set_meta(&"tld_title", "Storage hatch")
		out.append([n, h[1], "hatch" + str(h[0]).to_lower(), Vector3.FORWARD])
	return out

# What you bump into and stand on: [from, to] in the drawing's own measures, and "s" for what you can look and reach through.
const WALLS := [
	[-1.1, 1.1, -3.46, 1.15, 0.70, 0.805], [-0.90, 0.90, 1.15, 2.60, 0.62, 0.72],
	[-0.95, -0.66, 2.0, 2.76, 0.60, 0.88], [0.66, 0.95, 2.0, 2.76, 0.60, 0.88],
	# left wall
	[-1.16, -1.09, -3.5, 1.15, 0.99, 1.52], [-1.16, -1.09, -3.5, 1.15, 2.27, 2.95], [-1.16, -1.09, -3.5, -3.2, 1.5, 2.3], [-1.16, -1.09, -2.62, -1.62, 1.5, 2.3],
	[-1.16, -1.09, -1.12, -0.35, 1.5, 2.3], [-1.16, -1.09, 0.95, 1.15, 1.5, 2.3], [-1.16, -1.09, -3.2, -2.62, 1.5, 2.3, "s"], [-1.16, -1.09, -1.62, -1.12, 1.5, 2.3, "s"], [-1.16, -1.09, -0.35, 0.95, 1.5, 2.3, "s"],
	[-1.16, -1.09, -2.46, -0.62, 0.55, 1.0],
	# right wall, with the hole for the door
	[1.09, 1.16, -3.5, -0.90, 0.99, 1.55], [1.09, 1.16, -3.5, -0.90, 2.25, 2.95], [1.09, 1.16, -3.5, -3.2, 1.5, 2.3], [1.09, 1.16, -2.62, -0.90, 1.5, 2.3],
	[1.09, 1.16, -3.2, -2.62, 1.5, 2.3, "s"], [1.09, 1.16, -2.46, -0.90, 0.55, 1.0], [1.09, 1.16, 0.07, 1.15, 0.55, 1.52], [1.09, 1.16, 0.07, 0.20, 1.5, 2.95],
	[1.09, 1.16, 0.95, 1.15, 1.5, 2.95], [1.09, 1.16, 0.20, 0.95, 2.26, 2.95], [1.09, 1.16, 0.20, 0.95, 1.5, 2.3, "s"], [1.09, 1.16, -0.90, 0.07, 2.74, 2.95],
	# back wall
	[-1.15, 1.15, -3.51, -3.43, 0.55, 1.6], [-1.15, 1.15, -3.51, -3.43, 2.25, 2.95], [-1.15, -0.62, -3.51, -3.43, 1.6, 2.25], [0.62, 1.15, -3.51, -3.43, 1.6, 2.25], [-0.62, 0.62, -3.51, -3.43, 1.6, 2.25, "s"],
	# roof, the bunk over the cab and its nose
	[-1.15, 1.15, -3.5, 2.42, 2.79, 3.0], [-1.12, 1.12, 1.15, 2.40, 2.02, 2.16], [-1.15, 1.15, 2.40, 2.52, 2.05, 2.42], [-1.15, 1.15, 2.38, 2.48, 2.40, 2.95, "s"],
	[-1.16, -1.09, 1.15, 2.45, 2.03, 2.95], [1.09, 1.16, 1.15, 2.45, 2.03, 2.95],
	# between house and cab, and the cab itself
	[-1.12, -0.76, 1.10, 1.17, 0.6, 2.03], [0.76, 1.12, 1.10, 1.17, 0.6, 2.03], [-0.99, -0.86, 1.15, 1.30, 0.5, 2.0], [0.86, 0.99, 1.15, 1.30, 0.5, 2.0],
	[-0.86, 0.86, 2.27, 2.52, 1.02, 1.36], [-0.88, 0.88, 2.52, 2.58, 0.75, 1.36, "s"], [-0.98, -0.76, 2.60, 3.10, 0.80, 1.22], [0.76, 0.98, 2.60, 3.10, 0.80, 1.22],
	[-0.95, 0.95, 3.09, 3.15, 0.50, 1.18], [-0.99, -0.90, 1.15, 2.36, 0.42, 0.54], [0.90, 0.99, 1.15, 2.36, 0.42, 0.54], [-0.27, 0.27, 1.75, 2.45, 0.72, 1.0, "s"],
	[-0.45, 0.45, -3.5, 2.3, 0.42, 0.56],
	# furniture
	[-1.09, -0.44, 0.62, 1.12, 0.8, 1.08], [-1.09, -0.44, 1.0, 1.12, 1.0, 1.74], [-1.09, -0.44, -0.42, 0.08, 0.8, 1.08], [-1.09, -0.44, -0.42, -0.31, 1.0, 1.74], [-1.09, -0.44, 0.07, 0.63, 1.43, 1.475],
	[0.49, 1.09, 0.09, 1.10, 0.8, 1.06], [0.91, 1.09, 0.09, 1.10, 1.0, 1.68], [0.52, 1.09, 0.065, 0.085, 0.8, 2.32],
	[-1.09, -0.55, -2.27, -0.45, 0.8, 1.69], [-1.09, -0.79, -2.27, 1.09, 2.34, 2.79], [0.82, 1.09, 0.07, 1.09, 2.34, 2.79],
	[0.53, 1.09, -1.36, -0.89, 0.8, 2.79],
	# The bathroom door is wider for your feet than for your eyes, or you'd get wedged in it.
	[0.41, 0.47, -2.34, -2.27, 0.8, 2.79], [0.41, 0.47, -1.47, -1.38, 0.8, 2.79], [0.41, 0.47, -2.20, -1.62, 2.74, 2.79], [0.41, 1.09, -1.42, -1.37, 0.8, 2.79], [0.41, 1.09, -2.34, -2.29, 0.8, 2.79],
	[0.44, 1.09, -2.3, -1.41, 0.8, 0.955], [0.80, 1.09, -2.29, -1.74, 0.95, 1.37], [0.78, 1.09, -1.73, -1.42, 1.4, 1.76],
	[-1.09, 1.09, -3.44, -2.37, 0.8, 1.40], [-1.09, -0.50, -2.32, -2.28, 0.8, 2.79], [-1.09, 1.09, -3.44, -3.18, 2.35, 2.79], [-1.08, 0.18, 1.15, 1.18, 2.15, 2.40, "s"],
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
	var lo := at(0, 2.52, 1.38)
	var hi := at(0, 1.98, 2.03)
	var d := hi - lo
	_shape(i, Vector3(1.75, d.length(), 0.05), Transform3D(Basis(Vector3.RIGHT, atan2(d.z, d.y)), (lo + hi) * 0.5), true)
	# The step under the house door.
	_shape(i + 1, Vector3(0.52, 0.05, 0.36), Transform3D(Basis(), at(1.28, -0.29, 0.47)), true)
	get_node("BodyShape%d" % (i + 1)).set_meta(&"step", 0.6)
	get_node(^"BodyShape0").set_meta(&"step", 0.6)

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
	brake_force = KILOS * 8.5
	var each := KILOS / 4.0
	suspension_length = 0.30
	suspension_rest = 0.20
	spring = each * 9.8 / (suspension_length - suspension_rest)
	damping = 0.62 * 2.0 * sqrt(spring * each) * 0.5
	third_person_distance = 9.0
	third_person_height = 2.0
	steer_speed = 1.7

# The game guesses from the wheel's outline which way it turns, and with this one it guesses wrong: it wobbled.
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

func _add_battery() -> void:
	super()
	var b := get_node_or_null(^"Battery") as VehicleMount
	if b == null:
		return
	var P := preload("res://addons/tld_items/car01_parts.gd")
	var box: AABB = P.box_of(b)
	b.basis = Basis()
	b.position = at(0.42, 2.86, 0.80) - box.get_center()
	b.base = b.transform
	b.update_shapes()

# Where people sit, besides the driver: next to the driver, at the table, on the sofa and on the toilet.
const THRONE := 8
const SITS := [[0.5, 1.60, 1.20, 0.0], [-0.92, 0.84, 1.27, 0.0, "back"], [-0.60, 0.84, 1.27, 0.0, "back"], [-0.92, -0.14, 1.27, 0.0], [-0.60, -0.14, 1.27, 0.0], [0.72, 0.33, 1.28, 1.0], [0.72, 0.81, 1.28, 1.0], [0.875, -1.94, 1.47, 0.0]]

# Where the eyes are of somebody lying down, his head on the left side of the RV: two in the back, one over the cab.
const BED := 9
const LIES := [[-0.70, -3.10, 1.66], [-0.70, -2.69, 1.66], [-0.68, 1.70, 2.375]]

func _add_seats(_sits: Array[Vector3], steer_node: Node3D) -> void:
	var all: Array[Vector3] = [at(-0.5, 1.60, 1.20)]
	var side := {}
	for s: Array in SITS:
		var p := at(s[0], s[1], s[2])
		all.append(p)
		if s.size() > 4:
			_backward_sits.append(p)
		if s[3] != 0.0:
			side[p] = PI * 0.5
	super(all, steer_node)
	for i in 9:
		var sp := get_node_or_null("SitPoint%d" % i) as Node3D
		var st := get_node_or_null("Seat%d" % i) as Node3D
		if sp and st and side.has(sp.position):
			sp.rotation.y = side[sp.position]
			st.rotation.y = side[sp.position]
			st.position = sp.position + Vector3(0, 0.66, 0)
	var wc := get_node_or_null("Seat%d" % THRONE)
	if wc:
		wc.set("title", "Toilet")
	for i in LIES.size():
		var p: Array = LIES[i]
		var bed := VehicleSeat.new()
		bed.index = BED + i
		bed.name = "Seat%d" % bed.index
		bed.title = "Bed"
		bed.position = at(p[0], p[1], p[2])
		bed.basis = Basis(Vector3.BACK, Vector3.LEFT, Vector3.DOWN)
		bed.exits = PackedVector3Array([Vector3(1.7, 0.0, bed.position.z)])
		bed.head_min = Vector3(-0.1, -0.1, -0.12)
		bed.head_max = Vector3(0.1, 0.05, 0.0)
		bed.enter_look = Vector2(0.0, -0.95)
		bed.cushion_offset = Vector3(0.0, -0.72, 0.21)
		bed.cushion_size = Vector3(1.7, 0.1, 0.40 if i < 2 else 0.9)  # as the RV measures it
		bed.has_backrest = false
		add_child(bed)

func get_interact_text() -> String:
	if _last_aim.get("kind", "") == "seat" and int(_last_aim.index) >= BED:
		return "Lie down" if is_free(int(_last_aim.index)) else "Somebody is lying here"
	return super()

func in_the_back(seat: int) -> bool:
	return seat >= 2

# While you sit, E is for getting up. Other seats would only be in the way of that; next to the driver you can still slide over.
func aim_of(by: Node3D) -> Dictionary:
	var a := super(by)
	var mine := seat_of(by)
	if mine >= 0 and a.get("kind", "") == "seat" and (in_the_back(mine) or in_the_back(int(a.index))):
		return {}
	# The rail of the bunk would be in the way of the bed behind it.
	if mine < 0 and a.is_empty() and by.has_method("aim_ray"):
		var ray: Array = by.call("aim_ray")
		var inv := global_transform.affine_inverse()
		var from: Vector3 = inv * (ray[0] as Vector3)
		if INSIDE.has_point(from) and VehicleMount.ray_box(from, inv.basis * (ray[1] as Vector3).normalized(), Transform3D(Basis(), at(0.0, 1.70, 2.27)), Vector3(2.0, 0.32, 1.0)) < 2.2:
			return { kind = "seat", index = BED + 2 }
	return a

# From the table, the sofa and the toilet you get up whichever way you look. In the cab, looking to the back works as well.
func exit_looking(ch: Node3D) -> bool:
	if in_the_back(seat_of(ch)) or super(ch):
		return true
	return ch.has_method("look_basis") and (global_basis.inverse() * -(ch.call("look_basis") as Basis).z).z > 0.2

# You get up into the RV, not out through its wall. In the cab, looking back does that too.
func exit_position(seat: int) -> Vector3:
	if seat < 0 or seat >= seats.size() or global_basis.y.normalized().y < 0.5:
		return super(seat)
	var p := seats[seat].position
	if seat >= BED:
		return global_transform * at(0.0, -2.0 if p.z > 0.0 else 0.80, 0.86)
	var cab := p.z < at(0, 1.15, 0).z
	if cab:
		var ch: Node = _leaving.get(seat)
		if not (is_instance_valid(ch) and ch.has_method("look_basis")):
			return super(seat)
		var look := global_basis.inverse() * -(ch.call("look_basis") as Basis).z
		var over := look.x * signf(p.x)
		if look.z < 0.35 and over > -0.45:
			return super(seat)
		return global_transform * at(0.0, 0.85, 0.86)
	return global_transform * Vector3(0.0, at(0, 0, 0.86).y, p.z)

func keeps_rider(where: Vector3) -> bool:
	var l := global_transform.affine_inverse() * where
	return INSIDE.has_point(l) or AABB(at(-1.1, 2.3, 2.95), Vector3(2.2, 0.5, 5.7)).has_point(l) or AABB(at(-0.9, 2.5, 0.6), Vector3(1.8, 1.4, 1.4)).has_point(l)

func through_doorway(lfrom: Vector3, ldir: Vector3, t: float) -> bool:
	return true if _look_box(null).grow(-0.1).has_point(lfrom) else super(lfrom, ldir, t)
