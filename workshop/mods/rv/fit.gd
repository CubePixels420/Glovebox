extends Node3D
# Everything in the RV that opens, slides or turns: drawers, cupboards, windows, curtains, taps, switches. About a hundred
# things, but one node, one place in the save and one message to the other players, so it costs next to nothing.
# Tap to open or close. Hold and move the mouse, or scroll, to put something exactly where you want it.

const Model := preload("model.gd")
const Pull := preload("pull.gd")
const SND := "res://assets/shared/sounds/"
const PARTS := "res://assets/items/pickupable/parts/"
const FRIDGE := "res://assets/items/pickupable/bigger/fridge/fridge_door_"
const CLICK := "res://assets/items/cars/_shared/loff02.ogg"
# What it sounds like: opening, closing, pitch, loudness. All of them are the game's own.
const SOUNDS := {
	"cupboard": [SND + "wood_door_open.ogg", SND + "wood_door_close.ogg", 1.35, -9.0], "drawer": [SND + "wood_door_open.ogg", SND + "wood_door_close.ogg", 1.7, -10.0], "seat": [SND + "wood_door_open.ogg", SND + "wood_door_close.ogg", 0.9, -8.0],
	"bathroom door": [SND + "wood_door_open.ogg", SND + "wood_door_close.ogg", 1.0, -4.0], "fridge": [FRIDGE + "open.ogg", FRIDGE + "close.ogg", 1.0, -3.0], "freezer": [FRIDGE + "open.ogg", FRIDGE + "close.ogg", 1.2, -5.0],
	"oven": [PARTS + "_shared/open_trunk.ogg", SND + "close_trunk.ogg", 1.5, -11.0], "engine cover": [PARTS + "_shared/open_trunk.ogg", SND + "close_trunk.ogg", 1.0, -8.0], "roof hatch": [PARTS + "_shared/open_trunk.ogg", SND + "close_trunk.ogg", 1.3, -9.0],
	"mirror cabinet": [CLICK, PARTS + "car06/car06_sun_roof/glassClose.ogg", 1.2, -8.0], "window": [PARTS + "car06/car06_sun_roof/glassMetalSliding.ogg", PARTS + "car06/car06_sun_roof/glassClose.ogg", 1.0, -6.0], "small window": [PARTS + "car06/car06_sun_roof/glassMetalSliding.ogg", PARTS + "car06/car06_sun_roof/glassClose.ogg", 1.25, -9.0],
	"curtain": [SND + "leathersound.ogg", SND + "leathersound.ogg", 1.15, -8.0], "armrest": [SND + "leathersound.ogg", CLICK, 1.0, -9.0], "toilet lid": ["res://assets/items/pickupable/bigger/coffin/lid_close.ogg", "res://assets/items/pickupable/bigger/coffin/lid_close.ogg", 1.6, -12.0], "toilet seat": [CLICK, CLICK, 0.8, -8.0],
	"power flap": [SND + "open_can.ogg", SND + "close_can.ogg", 1.0, -8.0], "water cap": [SND + "open_can.ogg", SND + "close_can.ogg", 1.0, -8.0], "fuel flap": [SND + "open_can.ogg", SND + "close_can.ogg", 1.0, -8.0], "glovebox": [CLICK, CLICK, 1.0, -5.0], "ashtray": [CLICK, CLICK, 1.4, -8.0] }
const SWITCH := "res://Audio/lightswitch1.ogg"
const SPEED := 3.2
const NEAR := 2.4

# These belong to the car itself.
const CARS := ["DoorL", "DoorR", "Hood", "HouseDoor", "HATCH_L1", "HATCH_L2", "HATCH_R1", "SteeringWheel", "Pedal_Gas", "Pedal_Brake", "Pedal_Clutch", "Handbrake",
	"HeadlampL", "HeadlampR", "RearMirror", "Propshaft", "FuelCap", "IgnitionKey", "GearLever", "LightSwitch", "IndicatorStalk", "EntryStep", "WiperL", "WiperR"]
const WORDS := {
	"KitchenDrawer": "drawer", "KitchenDoor": "cupboard", "UpperDoor": "cupboard", "RearCupDoor": "cupboard", "DinetteDoor": "cupboard", "DinetteSeat": "seat", "SofaSeat": "seat",
	"FridgeDoor": "fridge", "FreezerDoor": "freezer", "FridgeTopDoor": "cupboard", "OvenDoor": "oven", "SinkTap": "tap", "CookerKnob": "stove knob", "BathDoor": "bathroom door",
	"BedDoor": "cupboard", "BedCurtain": "curtain", "CabCurtain": "curtain", "Curtain_": "curtain", "MirrorDoor": "mirror cabinet", "ToiletLid": "toilet lid", "ToiletSeat": "toilet seat",
	"RoofVentLid": "roof hatch", "Visor_": "sun visor", "Glovebox": "glovebox", "Ashtray": "ashtray", "Arm_": "armrest", "Doghouse": "engine cover", "VentWindow": "small window",
	"Window": "window", "W": "window", "HeaterKnob": "heater", "PowerFlap": "power flap", "WaterCap": "water cap", "FuelFlap": "fuel flap" }
const SWITCHES := { "SwitchLiving": "living room light", "SwitchKitchen": "kitchen light", "SwitchBath": "bathroom light", "SwitchBed": "bedroom light", "SwitchPorch": "porch light", "SwitchAwning": "awning",
	"WiperSwitch": "wipers", "DomeLampLens": "cab light", "Lamp_read_dinette_lens": "reading light", "Lamp_read_bed_lens": "reading light", "Lamp_read_bed2_lens": "reading light", "Lamp_read_bunk_lens": "reading light" }
const MORE := { "SwitchAwning": { type = "hinge", axis = [1, 0, 0], open = 0.4189 } }
const FREE := ["SinkTap", "CookerKnob", "HeaterKnob"]
# Lifting a seat works at its edge, the rest of it is for sitting on.
const EDGE := { "DinetteSeatFront": 1.0, "DinetteSeatRear": 1.0, "SofaSeatA": -1.0, "SofaSeatB": -1.0 }
# Cab windows go by their cranks, so that looking at a door gets you the door. The toilet seat is for sitting on.
const NO_AIM := ["WindowL", "WindowR", "ToiletSeat"]
const FROM_INSIDE := ["WindowCrank_", "VentWindow"]
const NOT_WITH := { "BathDoor": "OvenDoor", "OvenDoor": "BathDoor" }

signal changed(what: String, amount: float)

var notes := {}              # what else to say about something: its name -> a function that gives the text

var car: RigidBody3D
var vehicle: Node:           # what the player ends up aiming at
	get: return self
var list: Array[Dictionary] = []
var by_name := {}
var _aimed := -1
var _busy := {}
var _wall: CollisionShape3D
var _pull := Pull.new()
var _leaving := false        # nothing useful in view while seated: offers to get out

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")
	add_to_group(&"saveable")
	add_to_group(&"net_sync")

# What moves, and how. The camper has its own list.
func moves() -> Dictionary:
	return Model.moves

func _ready() -> void:
	var all := moves()
	var names := all.keys()
	for s: String in SWITCHES:
		if not names.has(s):
			names.append(s)
	names.sort()
	for n: String in names:
		if n in CARS:
			continue
		var node := car.find_child(n, true, false) as MeshInstance3D
		if node == null:
			continue
		var m: Dictionary = all.get(n, MORE.get(n, { type = "still", axis = [0, 1, 0], open = 0.0 }))
		var a: Array = m.axis
		var box := node.get_aabb().grow(0.006)
		if EDGE.has(n):
			var keep := 0.11
			if float(EDGE[n]) > 0.0:
				box.position.x = box.end.x - keep
			box.size.x = keep
		var e := { name = n, node = node, rest = node.transform, type = str(m.type), axis = Vector3(a[0], a[1], a[2]).normalized(), open = float(m.open), box = box,
			amount = 0.0, shown = 0.0, until = 0, curtain = n.contains("Curtain"), noaim = n in NO_AIM, inside = FROM_INSIDE.any(func(k: String) -> bool: return n.begins_with(k)), side = -1.0 if n.ends_with("L") else 1.0, full = 1.0, wide = 0.0, switch = SWITCHES.has(n), after = str(m.get("after", "")), title = _title(n), window = "" }
		if float(e.open) == 0.0 and e.type == "spin":
			e.open = PI
		if e.curtain:
			# How wide it is gathered up, and how much wider when it's drawn.
			e.wide = absf((e.rest.basis * node.get_aabb().size).dot(e.axis))
			e.full = 1.0 + absf(e.open) / maxf(e.wide, 0.05)
		if n.begins_with("WindowCrank_"):
			e.window = "Window" + n.right(1)
			e.open = -absf(e.open)
		by_name[n] = list.size()
		list.append(e)
	if not by_name.has("BathDoor"):
		return
	# The bathroom door is one you can't walk through.
	_wall = CollisionShape3D.new()
	_wall.name = "BodyShapeBathDoor"
	var b := BoxShape3D.new()
	b.size = Vector3(0.05, 1.7, 0.58)
	_wall.shape = b
	_wall.position = Vector3(0.44, 1.75 - 0.55, 1.91)
	_wall.set_meta(&"see_through", true)
	car.add_child(_wall)

func _title(n: String) -> String:
	if SWITCHES.has(n):
		return SWITCHES[n]
	for k: String in WORDS:
		if n.begins_with(k):
			return WORDS[k]
	return "lid"

func amount(n: String) -> float:
	return float(list[by_name[n]].shown) if by_name.has(n) else 0.0

func is_on(n: String) -> bool:
	return by_name.has(n) and float(list[by_name[n]].amount) > 0.5

# ---- aiming

func _to_car(e: Dictionary) -> Transform3D:
	var t: Transform3D = (e.node as Node3D).transform
	var p: Node = (e.node as Node3D).get_parent()
	while p != null and p != car:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t

# How far you get while you sit in the back.
func reach() -> float:
	return 1.25

func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	_aimed = -1
	_leaving = false
	if not is_inside_tree():
		return INF
	var me: Node3D = car.call("_local_occupant")
	var near := NEAR
	if me != null and car.call("in_the_back", car.call("seat_of", me)):
		near = reach()
	var inv := car.global_transform.affine_inverse()
	var f := inv * from
	if absf(f.x) > 1.15 + NEAR or f.z > 3.6 + NEAR or f.z < -3.4 - NEAR or f.y > 2.6 + NEAR:
		return INF
	var d := (inv.basis * dir).normalized()
	var best := minf(most + 0.025, near)
	for i in list.size():
		var e: Dictionary = list[i]
		var node: Node3D = e.node
		if e.noaim or not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		if not e.has("inv"):
			e.fwd = _to_car(e)
			e.inv = (e.fwd as Transform3D).affine_inverse()
			e.mid = (e.fwd as Transform3D) * (e.box as AABB).get_center()
			e.far = ((e.fwd as Transform3D).basis * (e.box as AABB).size).length() * 0.5
		var to: Vector3 = (e.mid as Vector3) - f
		var along := to.dot(d)
		if along < -float(e.far) or along - float(e.far) > best or (to - d * along).length_squared() > float(e.far) * float(e.far):
			continue
		if e.inside:
			var door := node.get_parent() as Node3D
			if (door.global_transform.affine_inverse() * from).x * float(e.side) > 0.0:
				continue
		var t: Transform3D = e.inv
		var lf := t * f
		var box: AABB = e.box
		if e.title == "drawer" and float(e.shown) > 0.3:
			# only its front, or you'd never get at what's in it
			var out := (e.rest as Transform3D).basis.inverse() * (e.axis as Vector3)
			var k := out.abs().max_axis_index()
			if out[k] > 0.0:
				box.position[k] = box.end[k] - 0.05
			box.size[k] = 0.05
		if box.has_point(lf):
			continue
		var hit: Variant = box.intersects_ray(lf, t.basis * d)
		if hit is Vector3:
			var at := f.distance_to((e.fwd as Transform3D) * (hit as Vector3))
			if at < best:
				best = at
				_aimed = i
	if _aimed >= 0:
		return best
	if me != null and car.call("exit_looking", me) and (car.call("aim_of", me) as Dictionary).is_empty() and not _thing_ahead(from, dir, minf(most, 2.2) + 0.05):
		_leaving = true
		return 0.5
	return INF

# A cup on the table comes before getting up.
func _thing_ahead(from: Vector3, dir: Vector3, far: float) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * far, Layers.PROPS | Layers.INTERACT, [car.get_rid()])
	q.collide_with_areas = true
	return not car.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func can_interact(_by: Node) -> bool:
	return _aimed >= 0 or _leaving

func _it() -> Dictionary:
	if _aimed < 0:
		return {}
	var e := list[_aimed]
	return list[by_name[e.window]] if e.window != "" and by_name.has(e.window) else e

func get_interact_text() -> String:
	if _leaving:
		return "Get out" if not car.call("in_the_back", car.call("seat_of", car.call("_local_occupant"))) else "Stand up"
	var e := _it()
	if e.is_empty():
		return ""
	if e.curtain:
		return "Open the curtain" if e.amount > 0.5 else "Close the curtain"
	if e.title == "awning":
		return "Roll the awning in" if e.amount > 0.5 else "Roll the awning out"
	if e.switch:
		return "Turn %s the %s" % ["off" if e.amount > 0.5 else "on", e.title]
	if _free(e.name):
		return "Turn the " + e.title
	if e.title == "seat":
		return "Put the seat down" if e.amount > 0.5 else "Lift the seat"
	return "%s the %s" % ["Close" if e.amount > 0.5 else "Open", e.title]

func get_aim_value() -> String:
	var e := _it()
	if not e.is_empty() and notes.has(e.name):
		return str((notes[e.name] as Callable).call())
	if not e.is_empty() and e.curtain:
		return ""
	return "" if e.is_empty() or e.switch or e.amount < 0.02 or e.amount > 0.98 else "%d%%" % roundi(float(e.amount) * 100.0)

static func _free(n: String) -> bool:
	for k: String in FREE:
		if n.begins_with(k):
			return true
	return false

func wants_drag() -> bool:
	return not _leaving

func takes_wheel() -> bool:
	return true

var _held := -1

func use_press(by: Node) -> void:
	_held = -1
	if _leaving:
		_leaving = false
		car.call("request_seat", by, -1)
		return
	_held = by_name[_it().name] if _aimed >= 0 else -1
	_pull.begin()
	_claim(_held)

func use_drag(delta: Vector2, by: Node) -> void:
	if _held < 0 or list[_held].switch:
		return
	var e := list[_held]
	if _free(e.name):
		_move(_held, float(e.amount) + delta.y)
		return
	var view: Basis = by.call("look_basis")
	var eye: Vector3 = by.call("eye_position")
	var on: Transform3D = ((e.node as Node3D).get_parent() as Node3D).global_transform
	var grip := _grip(e)
	_move(_held, _pull.move(get_instance_id() + _held, delta, float(e.amount), func(a: float) -> Vector3: return on * (_pose(e, a) * grip), view, eye, 0.0 if e.type == "slide" else absf(e.open)))

# The end of it that your hand has: away from the hinge.
func _grip(e: Dictionary) -> Vector3:
	var b: AABB = (e.node as MeshInstance3D).get_aabb()
	if not e.curtain:
		return b.get_center() * 2.0 if e.type != "slide" else b.get_center()
	var way: Vector3 = (e.rest as Transform3D).basis.inverse() * (e.axis as Vector3)
	return b.get_center() + way * float(e.wide) * 0.5

func use_release(_by: Node, tap: bool) -> void:
	if tap and _held >= 0:
		flip(_held)
	_held = -1

func hand_target(_by: Node) -> Array:
	if _held < 0 and _aimed < 0:
		return [self, Vector3.ZERO]
	var e := list[_held if _held >= 0 else _aimed]
	return [e.node, (e.box as AABB).get_center()]

func flip(i: int) -> void:
	_move(i, 0.0 if float(list[i].amount) > 0.5 else 1.0)

func _play(path: String, at: Vector3, pitch: float, db: float) -> void:
	if not ResourceLoader.exists(path) or not is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load(path)
	p.max_distance = 22.0
	p.unit_size = 4.0
	p.pitch_scale = pitch * randf_range(0.95, 1.05)
	p.volume_db = db
	p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	add_child(p)
	p.position = at
	p.finished.connect(p.queue_free)
	p.play()

# Everybody hears it: it goes by what moved, not by who moved it.
func _heard(e: Dictionary, was: float) -> void:
	var now := float(e.shown)
	var at := _to_car(e) * (e.box as AABB).get_center()
	if e.switch:
		if (was < 0.5) != (now < 0.5):
			_play(SWITCH, at, 1.0, -6.0)
		return
	if _free(e.name):
		if was <= 0.001 or now <= 0.001:
			_play(CLICK, at, 1.5, -10.0)
		return
	var k: Array = SOUNDS.get(e.title, [CLICK, CLICK, 1.0, -6.0])
	if was <= 0.001 and now > 0.001 or e.curtain and was >= 0.999 and now < 0.999:
		_play(k[0], at, k[2], k[3])
	elif was > 0.001 and now <= 0.001 and not e.curtain:
		_play(k[1], at, k[2], k[3])

func _move(i: int, to: float) -> void:
	var e := list[i]
	_claim(i)
	e.amount = clampf(to, 0.0, 1.0)
	_busy[i] = true
	if e.after != "" and by_name.has(e.after) and float(e.amount) > 0.0 and float(list[by_name[e.after]].amount) < 1.0:
		_move(by_name[e.after], 1.0)
	for k: Dictionary in list:
		if k.after == e.name and float(e.amount) < 0.95 and float(k.amount) > 0.0:
			_move(by_name[k.name], 0.0)
	if NOT_WITH.has(e.name) and float(e.amount) > 0.3 and is_on(NOT_WITH[e.name]):
		_move(by_name[NOT_WITH[e.name]], 0.0)

func _claim(i: int) -> void:
	if i >= 0:
		list[i].until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func _unhandled_input(event: InputEvent) -> void:
	if _aimed < 0 or not event is InputEventMouseButton:
		return
	var s := InputSetup.scroll(event)
	if s == 0 or not Core.mouse_should_be_captured() or not _looked_at():
		return
	var e := _it()
	if e.switch:
		return
	_move(by_name[e.name], float(e.amount) - float(s) * 0.12)
	get_viewport().set_input_as_handled()

func _looked_at() -> bool:
	for p in get_tree().get_nodes_in_group(&"player"):
		for c in p.get_children():
			if "target" in c and c.has_signal(&"target_changed") and is_same(c.get("target"), self):
				return true
	return false

# ---- moving

func _pose(e: Dictionary, t: float) -> Transform3D:
	var r: Transform3D = e.rest
	if e.curtain:
		# It hangs from its outer end and gets wider towards the middle of the window.
		var a := (e.axis as Vector3).abs()
		return Transform3D(Basis.from_scale(Vector3.ONE + a * (float(e.full) - 1.0) * t) * r.basis, r.origin)
	match str(e.type):
		"slide":
			return Transform3D(r.basis, r.origin + (e.axis as Vector3) * float(e.open) * t)
		"still":
			return r
	return Transform3D(Basis(e.axis, float(e.open) * t) * r.basis, r.origin)

# Shut while somebody stands in it, it lets him through instead of squashing him.
func _in_the_door() -> bool:
	for p: Node3D in get_tree().get_nodes_in_group(&"player"):
		var at := car.to_local(p.global_position)
		if absf(at.x - 0.44) < 0.36 and absf(at.z - 1.91) < 0.6 and at.y > 0.0 and at.y < 2.0:
			return true
	return false

var _door_t := 0.0

func _process(dt: float) -> void:
	_door_t -= dt
	if _door_t <= 0.0 and _wall:
		_door_t = 0.15
		if amount("BathDoor") <= 0.25:
			_wall.disabled = _in_the_door()
	if _busy.is_empty():
		return
	for i: int in _busy.keys():
		var e := list[i]
		var was := float(e.shown)
		e.shown = move_toward(e.shown, e.amount, dt * SPEED * (1.0 if _held != i else 6.0))
		_heard(e, was)
		_show(i)
		if e.shown == e.amount:
			_busy.erase(i)

func _show(i: int) -> void:
	var e := list[i]
	if is_instance_valid(e.node):
		if e.curtain:
			_cloth(e)
		(e.node as Node3D).transform = _pose(e, e.shown)
	e.erase("inv")
	if e.name.begins_with("Window"):
		var c := "WindowCrank_" + str(e.name).right(1)
		if by_name.has(c):
			list[by_name[c]].shown = e.shown
			(list[by_name[c]].node as Node3D).transform = _pose(list[by_name[c]], e.shown)
	if e.name == "BathDoor" and _wall:
		_wall.disabled = e.shown > 0.25 or _in_the_door()
	changed.emit(e.name, e.shown)

static var _drawn := {}      # curtain -> its shape without the tie

# Gathered up it's tied to the side. As soon as it's pulled it hangs straight, and its pattern stays the right size.
func _cloth(e: Dictionary) -> void:
	var m := e.node as MeshInstance3D
	if not e.has("tied"):
		e.tied = m.mesh
	if float(e.shown) < 0.02:
		m.mesh = e.tied
		return
	if not _drawn.has(e.name):
		_drawn[e.name] = _untie(e.tied, (e.rest as Transform3D).basis.inverse() * (e.axis as Vector3), e.wide, e.full)
	m.mesh = _drawn[e.name]

static func _untie(from: Mesh, way: Vector3, wide: float, full: float) -> Mesh:
	var out := ArrayMesh.new()
	for s in from.get_surface_count():
		var mat := from.surface_get_material(s)
		if mat == null or not mat.resource_name.begins_with("curtain"):
			continue
		var a := from.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		# How wide it is at each height.
		var rows := {}
		for p in v:
			var k := roundi(p.y / 0.06)
			rows[k] = maxf(rows.get(k, 0.0), p.dot(way))
		var i0 := 0
		var i1 := 0
		for i in v.size():
			if absf(v[i].y - v[0].y) < 0.02:
				if v[i].dot(way) < v[i0].dot(way):
					i0 = i
				if v[i].dot(way) > v[i1].dot(way):
					i1 = i
		var per := (uv[i1] - uv[i0]) / maxf(v[i1].dot(way) - v[i0].dot(way), 0.01)
		for i in v.size():
			var x := v[i].dot(way)
			var y := roundi(v[i].y / 0.06)
			var w := float(rows[y])
			for n: int in [y - 1, y + 1]:
				w = maxf(w, float(rows.get(n, 0.0)))
			var to := x * wide / maxf(w, 0.02)
			v[i] += way * (to - x)
			uv[i] += per * (to * full - x)
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_TEX_UV] = uv
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.surface_set_material(out.get_surface_count() - 1, mat)
	return out if out.get_surface_count() > 0 else from

# Doors carry their windows along, so where those are has to be looked up again.
func doors_moved() -> void:
	for e in list:
		if (e.node as Node).get_parent() is VehicleMount:
			e.erase("inv")

# ---- saving and playing together

func save_data() -> Dictionary:
	var d := {}
	for e in list:
		if float(e.amount) > 0.001:
			d[e.name] = snappedf(e.amount, 0.001)
	return { open = d }

func load_data(d: Dictionary) -> void:
	var o: Dictionary = d.get("open", {})
	for i in list.size():
		list[i].amount = clampf(float(o.get(list[i].name, 0.0)), 0.0, 1.0)
		list[i].shown = list[i].amount
		_show(i)

func get_net_state() -> Array:
	var b := PackedByteArray()
	b.resize(list.size())
	for i in list.size():
		b[i] = roundi(float(list[i].amount) * 200.0)
	return [b]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.is_empty() or not state[0] is PackedByteArray or (state[0] as PackedByteArray).size() != list.size():
		return
	var now := Time.get_ticks_msec()
	for i in list.size():
		var v := float(state[0][i]) / 200.0
		if absf(v - float(list[i].amount)) > 0.003 and now >= int(list[i].until):
			list[i].amount = clampf(v, 0.0, 1.0)
			_busy[i] = true
