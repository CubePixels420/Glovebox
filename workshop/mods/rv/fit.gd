extends Node3D
# Everything in the RV that opens, slides or turns: drawers, cupboards, windows, curtains, taps, switches. About a hundred
# things, but one node, one place in the save and one message to the other players, so it costs next to nothing.
# Tap to open or close. Hold and move the mouse, or scroll, to put something exactly where you want it.

const Model := preload("model.gd")
const SOUND := "res://assets/items/cars/_shared/loff02.ogg"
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
const SWITCHES := { "SwitchLiving": "living room light", "SwitchKitchen": "kitchen light", "SwitchBath": "bathroom light", "SwitchBed": "bedroom light", "SwitchPorch": "porch light",
	"WiperSwitch": "wipers", "DomeLampLens": "cab light", "Lamp_read_dinette_lens": "reading light", "Lamp_read_bed_lens": "reading light", "Lamp_read_bed2_lens": "reading light", "Lamp_read_bunk_lens": "reading light" }
const FREE := ["SinkTap", "CookerKnob", "HeaterKnob"]
# Lifting a seat works at its edge, the rest of it is for sitting on.
const EDGE := { "DinetteSeatFront": 1.0, "DinetteSeatRear": 1.0, "SofaSeatA": -1.0, "SofaSeatB": -1.0 }
const NOT_WITH := { "BathDoor": "OvenDoor", "OvenDoor": "BathDoor" }

signal changed(what: String, amount: float)

var car: RigidBody3D
var vehicle: Node:           # what the player ends up aiming at
	get: return self
var list: Array[Dictionary] = []
var by_name := {}
var _aimed := -1
var _busy := {}
var _wall: CollisionShape3D
var _sound: AudioStreamPlayer3D

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")
	add_to_group(&"saveable")
	add_to_group(&"net_sync")

func _ready() -> void:
	var names := Model.moves.keys()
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
		var m: Dictionary = Model.moves.get(n, { type = "still", axis = [0, 1, 0], open = 0.0 })
		var a: Array = m.axis
		var box := node.get_aabb().grow(0.006)
		if EDGE.has(n):
			var keep := 0.11
			if float(EDGE[n]) > 0.0:
				box.position.x = box.end.x - keep
			box.size.x = keep
		var e := { name = n, node = node, rest = node.transform, type = str(m.type), axis = Vector3(a[0], a[1], a[2]).normalized(), open = float(m.open), box = box,
			amount = 0.0, shown = 0.0, until = 0, switch = SWITCHES.has(n), after = str(m.get("after", "")), title = _title(n), window = "" }
		if float(e.open) == 0.0 and e.type == "spin":
			e.open = PI
		if n.begins_with("WindowCrank_"):
			e.window = "Window" + n.right(1)
			e.open = -absf(e.open)
		by_name[n] = list.size()
		list.append(e)
	_sound = AudioStreamPlayer3D.new()
	_sound.stream = load(SOUND) if ResourceLoader.exists(SOUND) else null
	_sound.max_distance = 18.0
	_sound.volume_db = -6.0
	add_child(_sound)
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

func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	_aimed = -1
	if not is_inside_tree():
		return INF
	var inv := car.global_transform.affine_inverse()
	var f := inv * from
	if absf(f.x) > 1.15 + NEAR or f.z > 3.6 + NEAR or f.z < -3.4 - NEAR or f.y > 2.6 + NEAR:
		return INF
	var d := (inv.basis * dir).normalized()
	var best := minf(most + 0.025, NEAR)
	for i in list.size():
		var e: Dictionary = list[i]
		var node: Node3D = e.node
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		if not e.has("inv"):
			e.inv = _to_car(e).affine_inverse()
			e.mid = (e.inv as Transform3D).affine_inverse() * (e.box as AABB).get_center()
			e.far = (e.box as AABB).size.length() * 0.5
		var to: Vector3 = (e.mid as Vector3) - f
		var along := to.dot(d)
		if along < -float(e.far) or along - float(e.far) > best or (to - d * along).length_squared() > float(e.far) * float(e.far):
			continue
		var t: Transform3D = e.inv
		var lf := t * f
		if (e.box as AABB).has_point(lf):
			continue
		var hit: Variant = (e.box as AABB).intersects_ray(lf, t.basis * d)
		if hit is Vector3:
			var at := lf.distance_to(hit)
			if at < best:
				best = at
				_aimed = i
	return best if _aimed >= 0 else INF

func can_interact(_by: Node) -> bool:
	return _aimed >= 0

func _it() -> Dictionary:
	if _aimed < 0:
		return {}
	var e := list[_aimed]
	return list[by_name[e.window]] if e.window != "" and by_name.has(e.window) else e

func get_interact_text() -> String:
	var e := _it()
	if e.is_empty():
		return ""
	if e.switch:
		return "Turn %s the %s" % ["off" if e.amount > 0.5 else "on", e.title]
	if _free(e.name):
		return "Turn the " + e.title
	if e.title == "seat":
		return "Put the seat down" if e.amount > 0.5 else "Lift the seat"
	return "%s the %s" % ["Close" if e.amount > 0.5 else "Open", e.title]

func get_aim_value() -> String:
	var e := _it()
	return "" if e.is_empty() or e.switch or e.amount < 0.02 or e.amount > 0.98 else "%d%%" % roundi(float(e.amount) * 100.0)

static func _free(n: String) -> bool:
	for k: String in FREE:
		if n.begins_with(k):
			return true
	return false

func wants_drag() -> bool:
	return true

func takes_wheel() -> bool:
	return true

var _held := -1

func use_press(_by: Node) -> void:
	_held = by_name[_it().name] if _aimed >= 0 else -1
	_claim(_held)

func use_drag(delta: Vector2, _by: Node) -> void:
	if _held < 0 or list[_held].switch:
		return
	var e := list[_held]
	var step := delta.y
	var cam := get_viewport().get_camera_3d()
	if cam and not _free(e.name):
		# Which way its middle goes on the screen when it opens a little more.
		var t: Transform3D = (e.node as Node3D).get_parent().global_transform
		var mid: Vector3 = (e.node.get_aabb() as AABB).get_center()
		var a := t * (_pose(e, e.amount) * mid)
		var b := t * (_pose(e, e.amount + 0.02) * mid)
		var w := (b - a) / 0.02
		var s := Vector2(w.dot(cam.global_basis.x), -w.dot(cam.global_basis.y))
		if s.length() > 0.12:
			step = delta.dot(s) / s.length_squared() * maxf(cam.global_position.distance_to(a), 0.3)
	_move(_held, float(e.amount) + step)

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
	if _sound.stream:
		_sound.global_position = (list[i].node as Node3D).global_position
		_sound.pitch_scale = 1.7 if list[i].switch else randf_range(0.85, 1.1)
		_sound.play()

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
	match str(e.type):
		"slide":
			return Transform3D(r.basis, r.origin + (e.axis as Vector3) * float(e.open) * t)
		"still":
			return r
	return Transform3D(Basis(e.axis, float(e.open) * t) * r.basis, r.origin)

func _process(dt: float) -> void:
	if _busy.is_empty():
		return
	for i: int in _busy.keys():
		var e := list[i]
		e.shown = move_toward(e.shown, e.amount, dt * SPEED * (1.0 if _held != i else 6.0))
		_show(i)
		if e.shown == e.amount:
			_busy.erase(i)

func _show(i: int) -> void:
	var e := list[i]
	if is_instance_valid(e.node):
		(e.node as Node3D).transform = _pose(e, e.shown)
	e.erase("inv")
	if e.name.begins_with("Window"):
		var c := "WindowCrank_" + str(e.name).right(1)
		if by_name.has(c):
			list[by_name[c]].shown = e.shown
			(list[by_name[c]].node as Node3D).transform = _pose(list[by_name[c]], e.shown)
	if e.name == "BathDoor" and _wall:
		_wall.disabled = e.shown > 0.25
	changed.emit(e.name, e.shown)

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
