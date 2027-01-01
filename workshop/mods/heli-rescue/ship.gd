extends "res://glovebox/mods/heli/heli.gd"
# The rescue helicopter: what makes it different from the first one. The winch is in winch.gd.

const Winch := preload("winch.gd")
const Looks := preload("looks.gd")
const MINE := "res://glovebox/mods/heli-rescue/"
const SLIDE := "res://addons/tld_items/tld_slide_opening.gd"      # the game's own sliding door
const ON_CABLE := 5          # the seat that hangs on the winch
const BENCH := [4, 3, 2]
const SPLIT := -1.68         # between the front doors and the sliding ones

var winch: Node3D

func home() -> String:
	return MINE

func hips() -> Array:
	return [Vector3(-0.45, 1.21, -2.0), Vector3(0.45, 1.21, -2.0), Vector3(-0.58, 1.21, 0.54), Vector3(0.0, 1.21, 0.54), Vector3(0.58, 1.21, 0.54)]

func aisle() -> AABB:
	return AABB(Vector3(-0.48, 0.85, -1.25), Vector3(0.96, 0, 1.0))

func sizes() -> Dictionary:
	return super().merged({ hub = Vector3(0, 3.72, 0), reach = 5.7, sweep = 5.2, rpm = 350.0, tail = Vector3(0.03, 1.90, 6.60), tail_reach = 0.6, tail_rpm = 3600.0, pipe = Vector3(0, 2.515, 2.42),
		engine = Vector3(-0.27, 2.55, 1.205), cooler = Vector3(-0.095, 2.345, -1.33), radio = Vector3(0.145, 1.36, -2.74), com = Vector3(0, 1.25, -0.30), hatch = 95.0, cap = 1.0, kilos = 2000.0, tank = 190.0, carries = 3000.0, far = 14.5,
		room = [AABB(Vector3(-0.90, 0.78, -3.05), Vector3(1.80, 1.40, 4.0))], around = AABB(Vector3(-1.05, 0.0, -4.42), Vector3(2.10, 3.4, 6.4)), look = AABB(Vector3(-1.02, 0.70, -3.50), Vector3(2.04, 1.55, 4.47)),
		hull = [AABB(Vector3(-1.0, 0.5, -4.42), Vector3(2.0, 2.9, 7.0)), AABB(Vector3(-0.35, 1.05, 2.58), Vector3(0.7, 3.2, 4.75))], engine_hit = AABB(Vector3(-0.74, 2.24, -1.65), Vector3(1.48, 0.95, 4.0)), tail_hit = AABB(Vector3(-0.35, 1.0, 5.4), Vector3(0.7, 3.2, 1.95)),
		over = 3.5, smoke = Vector3(0, 2.9, 1.4), blast = Vector3(0, 1.1, -0.6), shade = 0.22,
		glow = { bars = [AABB(Vector3(-0.90, 0.60, -1.60), Vector3(0.024, 0.026, 2.30)), AABB(Vector3(0.876, 0.60, -1.60), Vector3(0.024, 0.026, 2.30))], lamps = [Vector3(0, 0.44, -2.2), Vector3(0, 0.44, -0.9), Vector3(0, 0.46, 0.5)] } }, true)

func shapes() -> Array:
	var out := [
		# the wheels and their legs
		[-0.18, 0.18, -2.84, -2.64, 0.0, 0.36], [-0.07, 0.07, -2.81, -2.67, 0.36, 0.60],
		[-1.09, -0.91, 1.08, 1.36, 0.0, 0.50], [0.91, 1.09, 1.08, 1.36, 0.0, 0.50], [-0.87, -0.70, 1.13, 1.31, 0.24, 0.80], [0.70, 0.87, 1.13, 1.31, 0.24, 0.80],
		# belly, nose, walls
		[-0.78, 0.78, -3.10, 1.0, 0.52, 0.72], [-0.92, 0.92, -2.90, 1.0, 0.72, 0.85], [-0.66, 0.66, -3.60, -3.10, 0.55, 0.90], [-0.60, 0.60, -3.95, -3.44, 0.60, 1.26], [-0.32, 0.32, -4.38, -3.95, 0.66, 1.08],
		[-0.90, 0.90, -2.15, 1.0, 2.19, 2.30], [-0.92, 0.92, 0.95, 1.05, 0.85, 2.18], [-0.86, 0.86, 1.05, 1.65, 0.70, 2.16], [-0.66, 0.66, 1.65, 2.35, 0.86, 2.08], [-0.48, 0.48, 2.35, 3.20, 1.03, 2.0], [-0.33, 0.33, 3.20, 4.40, 1.24, 1.97], [-0.22, 0.22, 4.40, 5.60, 1.38, 1.96],
		[-0.50, 0.50, -3.35, -2.74, 0.95, 1.46],
		# the engines' housing, open in front for the radiator and on the left for the engine
		[-0.58, -0.34, -1.64, -1.16, 2.24, 2.58], [0.34, 0.58, -1.64, -1.16, 2.24, 2.58], [-0.50, 0.50, -1.50, -1.16, 2.60, 2.70], [-0.66, 0.66, -1.16, 0.70, 2.24, 2.82], [0.15, 0.71, 0.70, 1.70, 2.24, 2.85], [-0.69, 0.15, 0.70, 1.70, 2.84, 2.87], [-0.60, 0.60, 1.70, 2.20, 2.15, 2.76],
		[-0.36, 0.36, 2.20, 3.10, 2.0, 2.34], [-0.43, 0.43, -0.90, 1.20, 2.82, 3.40], [-0.91, -0.49, 0.20, 1.22, 2.84, 3.23], [0.49, 0.91, 0.20, 1.22, 2.84, 3.23], [0.64, 1.42, -1.15, -0.81, 2.44, 2.72],
		# the ring at the tail with the fan in it, the fin, the small wings
		[-0.17, 0.17, 5.45, 5.97, 1.28, 2.60], [-0.15, 0.15, 5.97, 7.20, 1.06, 1.27], [-0.14, 0.14, 5.75, 7.24, 2.53, 2.76], [-0.09, 0.09, 7.23, 7.36, 1.27, 2.53], [-0.05, 0.05, 5.97, 7.23, 1.27, 2.53, "s"], [-0.09, 0.09, 6.0, 7.2, 2.76, 3.45], [-0.05, 0.05, 6.3, 7.18, 3.45, 4.22],
		[-1.28, 1.28, 5.28, 5.84, 1.77, 1.83], [-1.33, -1.26, 5.35, 6.1, 1.08, 2.36], [1.26, 1.33, 5.35, 6.1, 1.08, 2.36]]
	for s: float in [-1.0, 1.0]:
		for q: Array in [[0.90, 0.99, -0.29, 0.97, 0.85, 1.46], [0.90, 0.99, -0.29, 0.97, 1.46, 2.16, "s"], [0.92, 1.0, -1.70, -1.66, 0.85, 2.15], [0.72, 0.84, -3.35, -2.62, 0.85, 1.44, "s"], [0.84, 0.92, -2.90, -2.62, 0.85, 1.48, "s"]]:
			var a: Array = q.duplicate()
			a[0] = minf(s * float(q[0]), s * float(q[1]))
			a[1] = maxf(s * float(q[0]), s * float(q[1]))
			out.append(a)
	return out

func odd_shapes() -> Array:
	# the windshield
	return [[Vector3(1.45, 0.05, 1.38), Transform3D(Basis(Vector3.RIGHT, -0.585), Vector3(0, 1.765, -2.90)), true]]

const ORANGE := Color(0.85, 0.16, 0.05)
const PALE := Color(0.84, 0.83, 0.79)
const SOOT := Color(0.045, 0.047, 0.05)
const BRIGHT := Color(0.86, 0.60, 0.06)

# [body, bands and letters, nose and window frames, what's painted on the gear]
func colours(seed_: int) -> Array:
	match absi(hash([seed_, "rescue colour"])) % 10:
		0:
			return [PALE, ORANGE, SOOT, Color(0.60, 0.60, 0.58)]
		1:
			return [BRIGHT, PALE, SOOT, PALE]
	return [ORANGE, PALE, SOOT, PALE]

# The wheels have to be there when the game gives everything its wear.
func _apply_wear() -> void:
	Looks.wheels(get_node_or_null(^"Body"))
	super()

# The truck's battery would hang under the belly. Here it stands on the floor between the seats in front.
func _move_battery() -> void:
	var b := get_node_or_null(^"Battery") as VehicleMount
	if b == null:
		return
	var box := AABB()
	var inv := b.global_transform.affine_inverse()
	for m: MeshInstance3D in b.find_children("*", "MeshInstance3D", true, false):
		if m.mesh:
			var k := inv * m.global_transform * m.get_aabb()
			box = k if box.size == Vector3.ZERO else box.merge(k)
	b.position += Vector3(0, 0.858, -1.72) - b.transform * Vector3(box.get_center().x, box.position.y, box.get_center().z)
	b.base = b.transform
	b.update_shapes()

# ---------- doors ----------

# The game makes doors that swing. The ones in the middle run on rails: out a little and then back along the side.
func _add_opening(d: Array) -> void:
	super(d)
	if d.size() < 3 or not str(d[2]).to_lower() in ["rldoor", "rrdoor"] or not ResourceLoader.exists(SLIDE):
		return
	# By its name: the game hangs the door's shape on after it, so it isn't the last one.
	var o := get_node_or_null(NodePath(str(d[2]).capitalize().replace(" ", ""))) as VehicleOpening
	var slides := load(SLIDE) as GDScript
	if o == null or slides == null or not slides.can_instantiate():
		return
	var was := {}
	for p: Dictionary in o.get_property_list():
		if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			was[p.name] = o.get(p.name)
	o.set_script(slides)
	for k: String in was:
		o.set(k, was[k])
	var out := signf(o.base.origin.x)
	o.set("open_xf", Transform3D(o.base.basis, o.base.origin + Vector3(out * 0.088, 0, 1.33)))
	o.set("mid_xf", Transform3D(o.base.basis, o.base.origin + Vector3(out * 0.088, 0, 0.035)))
	o.set("mid_t", 0.10)
	o.swing_speed = 1.1
	o.handle = Vector3(out * 0.03, 1.366, 0.08)        # you pull it by the handle in front
	o.pose()

func through_doorway(lfrom: Vector3, ldir: Vector3, t: float) -> bool:
	if _look_box(null).grow(-0.05).has_point(lfrom):
		return true
	var side := signf(lfrom.x)
	if absf(ldir.x) < 0.05 or side == 0.0:
		return false
	var k := (side * 0.96 - lfrom.x) / ldir.x
	if k < 0.0 or k > t + 0.1:
		return false
	var at := lfrom + ldir * k
	if at.y < 0.80 or at.y > 2.16 or at.z < -2.60 or at.z > -0.28:
		return false
	return door_open(side < 0.0, at.z < SPLIT)

# The three behind get out on whichever side is open, first on their own.
func own_door(seat: int) -> int:
	if seat == ON_CABLE:
		return -1
	if seat < 2:
		return openings.find(get_node_or_null(^"Fldoor" if seat == 0 else ^"Frdoor"))
	var left := seat == 2
	for l: bool in [left, not left]:
		if door_open(l, false):
			return openings.find(get_node_or_null(^"Rldoor" if l else ^"Rrdoor"))
	return openings.find(get_node_or_null(^"Rldoor" if left else ^"Rrdoor"))

# ---------- the seat on the cable ----------

func _add_seats(sits: Array[Vector3], steer_node: Node3D) -> void:
	super(sits, steer_node)
	var s := VehicleSeat.new()
	s.name = "Seat%d" % ON_CABLE
	s.index = ON_CABLE
	s.title = "Rescue seat"
	s.head_min = Vector3(-0.35, -0.3, -0.10)
	s.head_max = Vector3(0.35, 0.10, 0.35)
	s.enter_look = Vector2(0.0, -0.12)
	s.cushion_offset = Vector3(0, -0.78, -0.06)
	s.cushion_size = Vector3(0.30, 0.1, 0.3)
	s.has_backrest = false
	s.position = Winch.PULLEY + Vector3(0, -0.2, 0) + Winch.HIPS + EYES
	add_child(s)
	s.home_x = 0.0           # you can get off to every side
	var p := Marker3D.new()
	p.name = "SitPoint%d" % ON_CABLE
	add_child(p)
	p.position = s.position - EYES

func legs_setup() -> Dictionary:
	var d := super()
	(d.sits as Array).append("SitPoint%d" % ON_CABLE)
	return d

func fittings() -> void:
	_move_battery()
	var k := Looks.new()
	k.name = "RescueLooks"
	k.ship = self
	add_child(k)
	winch = Winch.new()
	winch.name = "RescueWinch"
	winch.set("heli", self)
	add_child(winch)
	# A stronger searchlight: it has to find somebody from high up.
	var l := get_node_or_null(^"HeliLights")
	var spot: Variant = l.get("_spot") if l else null
	if spot is SpotLight3D:
		(spot as SpotLight3D).light_energy = 48.0
		(spot as SpotLight3D).spot_range = 260.0
		(spot as SpotLight3D).spot_angle = 12.5

# Getting off up at the door means climbing in, when there's room and the door is open.
func request_seat(character: Node3D, seat: int) -> void:
	if seat < 0 and winch and character != null and seat_of(character) == ON_CABLE and winch.call("is_up") and height > 1.2:
		if door_open(false, false):
			for i: int in BENCH:
				if is_free(i):
					super(character, i)
					return
		else:
			var core := get_node_or_null(^"/root/Core")
			if core:
				core.call("toast", tr("Open the sliding door first, then you can climb in."))
			return
	super(character, seat)

# From outside you see whoever hangs on the cable, and not the helicopter far above.
func _apply_seats(now: Array) -> void:
	super(now)
	var me := _local_occupant()
	third_person_round_sitter = me != null and seat_of(me) == ON_CABLE

func exit_position(seat: int) -> Vector3:
	if seat != ON_CABLE or winch == null:
		return super(seat)
	return winch.call("way_off")

func inside() -> bool:
	var me := _local_occupant()
	return super() and me != null and seat_of(me) != ON_CABLE

func on_origin_shift(offset: Vector3) -> void:
	super(offset)
	if winch:
		winch.call("shifted", offset)
