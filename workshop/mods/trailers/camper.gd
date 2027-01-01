extends "car.gd"
# The small camper. You sleep in it, sit at its table and walk around in it, also while somebody drives.

const Beds := preload("res://glovebox/mods/rv/beds.gd")
const Opens := preload("opens.gd")
const Stow := preload("cupboards.gd")
const Level := preload("level.gd")
const Wear := preload("res://glovebox/mods/rv/wear.gd")
const INSIDE := AABB(Vector3(-0.91, 0.45, -0.98), Vector3(1.82, 1.95, 3.42))
# [middle of the seat, which way] and where the eyes are of somebody lying down
const SITS := [[Vector3(-0.66, 1.02, -0.63), -1.0], [Vector3(-0.66, 1.02, -0.19), -1.0], [Vector3(0.66, 1.02, -0.63), 1.0], [Vector3(0.66, 1.02, -0.19), 1.0]]
const LIES := [Vector3(-0.62, 1.22, 2.02), Vector3(-0.62, 1.97, 2.02)]
const BED := 5
const MATTRESS := [AABB(Vector3(-0.90, 0.87, 1.60), Vector3(1.80, 0.20, 0.84)), AABB(Vector3(-0.90, 1.58, 1.58), Vector3(1.80, 0.34, 0.86))]
const W := 0.93

func _init() -> void:
	super()
	what = "C"

func _after() -> void:
	super()
	var zones: Array[AABB] = [INSIDE]
	cargo_zones = zones
	var beds := Beds.new()
	beds.name = "Beds"
	beds.car = self
	beds.first = BED
	add_child(beds)
	var fit := Opens.new()
	fit.name = "CamperFit"
	fit.car = self
	add_child(fit)
	var stow := Stow.new()
	stow.name = "Stow"
	stow.car = self
	stow.fit = fit
	add_child(stow)
	var level := Level.new()
	level.name = "Level"
	level.car = self
	add_child(level)
	_spare = Holder.put_on(self, null, Vector3(0, 0.98, 2.655), true)
	_spare.set_mounted(true)
	_own_wear()

func in_the_back(seat: int) -> bool:
	return seat > 0

# While you sit, E is for getting up.
func aim_of(by: Node3D) -> Dictionary:
	var a := super(by)
	if seat_of(by) >= 0:
		return {} if a.get("kind", "") == "seat" else a
	if not a.is_empty() or not by.has_method("aim_ray"):
		return a
	# The boards and rails around the beds would be in the way.
	var ray: Array = by.call("aim_ray")
	var inv := global_transform.affine_inverse()
	var from: Vector3 = inv * (ray[0] as Vector3)
	var to := inv.basis * (ray[1] as Vector3).normalized()
	var best := 2.3
	if INSIDE.grow(0.1).has_point(from):
		for i in MATTRESS.size():
			var m: AABB = MATTRESS[i]
			var t := VehicleMount.ray_box(from, to, Transform3D(Basis(), m.get_center()), m.size)
			if t < best:
				best = t
				a = { kind = "seat", index = BED + i }
	return a

func _walls() -> Array:
	var o: Array = []
	var a := func(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, see := false) -> void:
		o.append([Vector3(x1 - x0, y1 - y0, z1 - z0), Vector3(x0 + x1, y0 + y1, z0 + z1) * 0.5, see])
	a.call(-W, W, 0.41, 0.50, -0.84, 2.40)
	# left
	a.call(-W - 0.02, -W + 0.02, 0.50, 1.42, -0.98, 2.44)
	a.call(-W - 0.02, -W + 0.02, 2.02, 2.42, -0.70, 2.20)
	a.call(-W - 0.02, -W + 0.02, 1.42, 2.02, -0.98, -0.72)
	a.call(-W - 0.02, -W + 0.02, 1.42, 2.02, -0.06, 0.38)
	a.call(-W - 0.02, -W + 0.02, 1.42, 1.60, 0.38, 1.02)
	a.call(-W - 0.02, -W + 0.02, 1.42, 2.02, 1.02, 2.44)
	a.call(-W - 0.02, -W + 0.02, 1.42, 2.02, -0.72, -0.06, true)
	a.call(-W - 0.02, -W + 0.02, 1.60, 2.02, 0.38, 1.02, true)
	# right, with the hole for the door
	a.call(W - 0.02, W + 0.02, 0.50, 1.42, -0.98, 0.10)
	a.call(W - 0.02, W + 0.02, 1.42, 2.02, -0.98, -0.72)
	a.call(W - 0.02, W + 0.02, 1.42, 2.02, -0.06, 0.10)
	a.call(W - 0.02, W + 0.02, 1.42, 2.02, -0.72, -0.06, true)
	a.call(W - 0.02, W + 0.02, 2.02, 2.42, -0.70, 0.10)
	a.call(W - 0.02, W + 0.02, 2.29, 2.42, 0.10, 0.72)
	a.call(W - 0.02, W + 0.02, 0.50, 2.42, 0.72, 1.72)
	a.call(W - 0.02, W + 0.02, 0.50, 1.12, 1.72, 2.44)
	a.call(W - 0.02, W + 0.02, 1.12, 1.50, 1.72, 2.22, true)
	a.call(W - 0.02, W + 0.02, 1.50, 2.42, 1.72, 2.44)
	# front, back and roof
	a.call(-W, W, 0.46, 1.36, -1.03, -0.93)
	a.call(-W, -0.62, 1.36, 1.86, -1.02, -0.90)
	a.call(0.62, W, 1.36, 1.86, -1.02, -0.90)
	a.call(-0.62, 0.62, 1.36, 1.86, -1.00, -0.92, true)
	a.call(-W, W, 1.86, 2.20, -0.90, -0.74)
	a.call(-W, W, 0.46, 2.20, 2.44, 2.54)
	a.call(-W, W, 2.35, 2.45, -0.60, 0.92)
	a.call(-W, W, 2.35, 2.45, 1.32, 2.15)
	a.call(-W, -0.20, 2.35, 2.45, 0.92, 1.32)
	a.call(0.20, W, 2.35, 2.45, 0.92, 1.32)
	# furniture: benches, table, kitchen, fridge, beds
	for s: float in [-1.0, 1.0]:
		a.call(minf(s * 0.47, s * 0.91), maxf(s * 0.47, s * 0.91), 0.50, 0.96, -0.86, 0.04)
		a.call(minf(s * 0.47, s * 0.91), maxf(s * 0.47, s * 0.91), 0.96, 1.39, 0.02, 0.05)
	a.call(-0.31, 0.31, 1.17, 1.205, -0.88, -0.06)
	a.call(-0.91, -0.42, 0.50, 1.385, 0.13, 1.51)
	a.call(-0.91, -0.62, 2.07, 2.35, 0.14, 1.50)
	a.call(0.43, 0.91, 0.50, 2.35, 0.785, 1.46)
	a.call(-0.91, 0.91, 0.50, 0.96, 1.60, 2.45)
	a.call(-0.91, 0.91, 1.59, 1.71, 1.60, 2.45)
	# the drawbar and the gas
	a.call(-0.05, 0.05, 0.38, 0.47, -1.60, -0.98)
	a.call(-0.28, 0.28, 0.45, 0.95, -1.30, -1.05)
	return o

# The first seat of a vehicle is the driver's. Nobody drives a camper, so that one is out of reach.
func _add_seats(_sits: Array[Vector3], _steer: Node3D) -> void:
	var none := VehicleSeat.new()
	none.name = "Seat0"
	none.index = 0
	none.position = Vector3(0, -60, 0)
	none.cushion_size = Vector3.ONE * 0.01
	add_child(none)
	for i in SITS.size():
		var p: Vector3 = SITS[i][0]
		var s := VehicleSeat.new()
		s.index = 1 + i
		s.name = "Seat%d" % s.index
		s.title = "Seat %d" % s.index
		s.rotation.y = float(SITS[i][1]) * PI * 0.5
		s.position = p + Vector3(0, 0.62, 0)
		s.exits = PackedVector3Array([Vector3(0.0, 0.52, 0.30), Vector3(1.6, 0.05, 0.4)])
		s.head_min = Vector3(-0.3, -0.3, -0.3)
		s.head_max = Vector3(0.3, 0.06, 0.3)
		s.enter_look = Vector2(0.0, -0.2)
		s.cushion_offset = Vector3(0, -0.62, -0.05)
		s.cushion_size = Vector3(0.42, 0.2, 0.44)
		add_child(s)
		var m := Marker3D.new()
		m.name = "SitPoint%d" % s.index
		m.position = p
		m.rotation.y = s.rotation.y
		add_child(m)
	for i in LIES.size():
		var b := VehicleSeat.new()
		b.index = BED + i
		b.name = "Seat%d" % b.index
		b.title = "Bed"
		b.position = LIES[i]
		b.basis = Basis(Vector3.BACK, Vector3.LEFT, Vector3.DOWN)
		b.exits = PackedVector3Array([Vector3(0.0, 0.52, 1.20)])
		b.head_min = Vector3(-0.1, -0.1, -0.12)
		b.head_max = Vector3(0.1, 0.05, 0.0)
		b.enter_look = Vector2(0.0, -0.95)
		b.cushion_offset = Vector3(0.0, -0.60, 0.21)
		b.cushion_size = Vector3(0.72, 1.6, 0.16)
		b.has_backrest = false
		add_child(b)

func get_interact_text() -> String:
	if _last_aim.get("kind", "") == "seat" and int(_last_aim.index) >= BED:
		return "Lie down" if is_free(int(_last_aim.index)) else "Somebody is lying here"
	return super()

func exit_looking(_ch: Node3D) -> bool:
	return true

func exit_position(seat: int) -> Vector3:
	if seat < 1 or seat >= seats.size() or global_basis.y.normalized().y < 0.5:
		return super(seat)
	return global_transform * (Vector3(0.05, 0.53, 1.18) if seat >= BED else Vector3(0.05, 0.53, 0.42))

func keeps_rider(where: Vector3) -> bool:
	return INSIDE.has_point(global_transform.affine_inverse() * where)

func through_doorway(lfrom: Vector3, ldir: Vector3, t: float) -> bool:
	return true if INSIDE.has_point(lfrom) else super(lfrom, ldir, t)

# ---------- dirt, rust and paint, like on the RV ----------

func _apply_wear() -> void:
	var saved := _cond_saved.duplicate()
	super()
	_own_wear()
	for piece: String in saved:
		set_condition(piece, saved[piece])
	Paintwork.show_all(self)

func _own_wear() -> void:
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

func preview(piece: String, tool: String, f: float) -> void:
	var slots: Array = _cond.get(piece, [])
	if not slots.any(Wear.ours):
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
