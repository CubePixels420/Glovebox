extends RigidBody3D
# Folding chairs and tables. They're carried folded. E sets them up and folds them again, and in your hands E or a click sets them up
# where you look.

const Look := preload("look.gd")
const Hand := preload("hand.gd")
const Share := preload("share.gd")
const TIME := 0.34

const LAWN := {
	mass = 3.5, held = [Vector2(0.64, 0.66), 1.15, Vector3(4, 62, 4)],
	# piece: [open: place and turn, folded: place and turn]. They turn around X, the table halves around Z.
	parts = {
		LLegF = [Vector3(0, 0, -0.26), 37.7, Vector3(0, 0, -0.018), 0.0],
		LLegB = [Vector3(0, 0, 0.30), -40.0, Vector3(0, 0, 0.018), 0.0],
		LSeat = [Vector3(0, 0.385, 0.20), 2.0, Vector3(0, 0.44, -0.018), -90.0],
		LSeatC = [Vector3(0, 0.385, 0.20), 2.0, Vector3(0, 0.44, -0.018), -90.0],
		LBack = [Vector3(0, 0.392, 0.20), 18.0, Vector3(0, 0.44, 0.012), 0.0],
		LBackC = [Vector3(0, 0.392, 0.20), 18.0, Vector3(0, 0.44, 0.012), 0.0],
		LArm = [Vector3(0, 0.624, 0.235), 0.0, Vector3(0, 0.80, 0.0), -90.0],
	},
	# boxes: middle, size, turn around X
	folded = [[Vector3(0, 0.505, 0), Vector3(0.61, 1.01, 0.07), 0.0]],
	open = [[Vector3(0, 0.385, -0.03), Vector3(0.53, 0.035, 0.47), 2.0], [Vector3(0, 0.663, 0.288), Vector3(0.53, 0.57, 0.035), 18.0],
			[Vector3(-0.29, 0.31, 0.02), Vector3(0.03, 0.62, 0.60), 0.0], [Vector3(0.29, 0.31, 0.02), Vector3(0.03, 0.62, 0.60), 0.0]],
	grip = [[Vector3(0, 0.83, 0.345), Vector3(0.55, 0.26, 0.06), 18.0],
			[Vector3(-0.29, 0.31, 0.02), Vector3(0.055, 0.645, 0.63), 0.0], [Vector3(0.29, 0.31, 0.02), Vector3(0.055, 0.645, 0.63), 0.0]],
	seat = [Vector3(0, 0.40, 0.02), Vector3(0, 0.55, 0.03), Vector3(0.49, 0.32, 0.50)],
	room = Vector3(0.60, 0.80, 0.70), behind = 0.06,
}
const WOOD := {
	mass = 5.0, held = [Vector2(0.64, 0.66), 1.15, Vector3(4, 62, 4)],
	parts = {
		WBack = [Vector3(0, 0, -0.20), 25.5, Vector3(0, 0.073, -0.020), 0.0],
		WLegs = [Vector3(0, 0, 0.22), -42.2, Vector3(0, 0, 0.012), 0.0],
		WSeat = [Vector3(0, 0.447, -0.185), 2.5, Vector3(0, 0.58, 0.0), -90.0],
	},
	folded = [[Vector3(0, 0.50, 0), Vector3(0.45, 1.0, 0.065), 0.0]],
	open = [[Vector3(0, 0.445, -0.005), Vector3(0.36, 0.035, 0.37), 2.5], [Vector3(0, 0.65, 0.11), Vector3(0.44, 0.40, 0.035), 25.5],
			[Vector3(-0.20, 0.225, 0.0), Vector3(0.035, 0.45, 0.44), 0.0], [Vector3(0.20, 0.225, 0.0), Vector3(0.035, 0.45, 0.44), 0.0]],
	grip = [[Vector3(0, 0.77, 0.167), Vector3(0.47, 0.17, 0.06), 25.5],
			[Vector3(-0.20, 0.215, 0.0), Vector3(0.06, 0.43, 0.47), 0.0], [Vector3(0.20, 0.215, 0.0), Vector3(0.06, 0.43, 0.47), 0.0]],
	seat = [Vector3(0, 0.455, 0.0), Vector3(0, 0.575, 0.01), Vector3(0.42, 0.25, 0.40)],
	room = Vector3(0.46, 0.80, 0.48),
}
const SLAT := {
	mass = 8.0, held = [Vector2(0.64, 0.68), 1.25, Vector3(4, 64, 4)],
	parts = {
		TLegA = [Vector3(0, 0, -0.25), 36.5, Vector3.ZERO, 0.0],
		TLegB = [Vector3(0, 0, 0.25), -36.5, Vector3.ZERO, 0.0],
		TTop = [Vector3(0, 0.664, 0.28), 0.0, Vector3(0, 0.12, 0.051), 90.0],
	},
	folded = [[Vector3(0, 0.40, 0.023), Vector3(0.80, 0.80, 0.09), 0.0]],
	open = [[Vector3(0, 0.657, 0), Vector3(0.80, 0.046, 0.56), 0.0],
			[Vector3(-0.27, 0.315, 0), Vector3(0.05, 0.63, 0.50), 0.0], [Vector3(0.27, 0.315, 0), Vector3(0.05, 0.63, 0.50), 0.0]],
	grip = [[Vector3(0, 0.655, 0), Vector3(0.82, 0.054, 0.58), 0.0], [Vector3(0, 0.30, 0), Vector3(0.64, 0.60, 0.53), 0.0]],
	room = Vector3(0.80, 0.68, 0.56),
}
const CAMP := {
	mass = 7.0, held = [Vector2(0.66, 0.70), 1.15, Vector3(4, -24, 4)], across = true,
	parts = {
		CTopL = [Vector3(0, 0.63, 0), 0.0, Vector3(-0.032, 0.645, 0), 90.0],
		CTopR = [Vector3(0, 0.63, 0), 0.0, Vector3(0.032, 0.645, 0), -90.0],
	},
	folded = [[Vector3(0, 0.33, 0), Vector3(0.11, 0.66, 0.60), 0.0]],
	open = [[Vector3(0, 0.6305, 0), Vector3(1.29, 0.039, 0.60), 0.0],
			[Vector3(-0.60, 0.305, 0), Vector3(0.035, 0.61, 0.53), 0.0], [Vector3(0.60, 0.305, 0), Vector3(0.035, 0.61, 0.53), 0.0]],
	grip = [[Vector3(0, 0.629, 0), Vector3(1.31, 0.046, 0.62), 0.0],
			[Vector3(-0.60, 0.305, 0), Vector3(0.06, 0.61, 0.56), 0.0], [Vector3(0.60, 0.305, 0), Vector3(0.06, 0.61, 0.56), 0.0]],
	room = Vector3(1.28, 0.65, 0.60),
}

# [name in the menu, how it's built, colour of the webbing]
const KINDS := {
	chair_green = ["Lawn chair, green", LAWN, Color(0.07, 0.40, 0.16)],
	chair_blue = ["Lawn chair, blue", LAWN, Color(0.06, 0.22, 0.62)],
	chair_orange = ["Lawn chair, orange", LAWN, Color(0.90, 0.30, 0.04)],
	chair_wood = ["Wooden folding chair", WOOD, Color.WHITE],
	table_wood = ["Wooden folding table", SLAT, Color.WHITE],
	table_camp = ["Camping table", CAMP, Color.WHITE],
}

var kind := "chair_green"
var how: Dictionary
var opened := false
var share: Node
var _t := 0.0                # 0: folded, 1: set up
var _at := Vector3.ZERO      # where it was set up, in the world
var _turn := 0.0
var _parts: Array = []       # [node, open, folded] and the same for the legs under the table halves
var _shut: Array[CollisionShape3D] = []
var _out: Array[CollisionShape3D] = []
var _handle: Hand.Handle
var _grips: Array[CollisionShape3D] = []
var _seats: Node
var _from := Transform3D()
var _moves := false          # on its way to where it's set up

func _enter_tree() -> void:
	# A scene made in code only keeps the script, so what it is comes from its name.
	if share == null:
		var k := scene_file_path.get_file().get_basename()
		kind = k if KINDS.has(k) else "chair_green"
		how = KINDS[kind][1]
		mass = how.mass
		_make()

func is_chair() -> bool:
	return kind.begins_with("chair")

func _make() -> void:
	share = Share.new()
	add_child(share)
	# The save only makes something again that has these two, and only when they say whose they are.
	share.owner = self
	var st := SaveTransform.new()
	add_child(st)
	st.owner = self
	var a: Node = (load("res://addons/tld_items/tld_attachable.gd") as GDScript).new()
	a.name = "Attachable"
	a.set("rigid", true)
	a.set("sits", true)
	add_child(a)
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = how.held[0]
	c.depth = how.held[1]
	c.use_rotation = true
	c.rotation_degrees = how.held[2]
	add_child(c)
	set_meta(&"hold_center", how.folded[0][0])
	_shut = _boxes(self, how.folded, 0.0)
	_out = _boxes(self, how.open, 0.0)
	for s in _out:
		s.disabled = true

static func _boxes(to: Node, from: Array, more: float) -> Array[CollisionShape3D]:
	var all: Array[CollisionShape3D] = []
	for q: Array in from:
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = (q[1] as Vector3) + Vector3.ONE * more
		cs.shape = b
		cs.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(q[2])), q[0])
		to.add_child(cs)
		all.append(cs)
	return all

func _ready() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	angular_damp = 1.0
	add_to_group(&"glovebox_furniture")
	if has_node(^"Model"):
		return
	var m := Node3D.new()
	m.name = "Model"
	add_child(m)
	for n: String in how.parts:
		var q: Array = how.parts[n]
		var p := Look.add(m, n, KINDS[kind][2] if n.ends_with("C") else Color.WHITE)
		_parts.append([p, q])
		if how.has("across"):
			var side := -1.0 if n.ends_with("L") else 1.0
			_parts.append([Look.add(p, "CLeg"), [Vector3(side * 0.60, -0.015, 0), 0.0, Vector3(side * 0.60, -0.015, 0), -90.0 * side]])
	_handle = Hand.Handle.new()
	_handle.name = "Handle"
	_handle.thing = self
	_grips = _boxes(_handle, how.folded, 0.03)
	for s in _boxes(_handle, how.grip, 0.0):
		s.disabled = true
		_grips.append(s)
	add_child(_handle)
	add_child(Hand.Held.new())
	if how.has("seat"):
		_seats = Node3D.new()
		_seats.set_script(load(Look.DIR + "seat.gd"))
		_seats.name = "Seats"
		add_child(_seats)
		_seats.call("begin", self, how.seat)
	_pose()

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return take_text()

# ---------- what E, F and a click do ----------

func can_use(_by: Node) -> bool:
	return _still() and not _busy()

func _still() -> bool:
	return _t == (1.0 if opened else 0.0)

func _busy() -> bool:            # somebody sits on it
	return _seats != null and bool(_seats.call("busy"))

func use_text() -> String:
	return "Fold it up" if opened else "Set it up"

func take_text() -> String:
	return "Pick up"

func used(by: Node) -> void:
	if opened:
		_clear()
		fold()
		return
	var up := global_basis.y.y > 0.8
	if freeze and has_meta(&"parked_in"):        # rides along in a car: it can only unfold where it stands
		if up:
			take([true, FloatingOrigin.to_world_of(self, global_position), global_rotation.y], false)
			share.call("tell")
		else:
			Hand.toast("Pick it up to set it up here.")
		return
	var mid := to_global(how.folded[0][0])
	var skip: Array[RID] = [get_rid()]
	var hit := Hand.ray(self, mid + Vector3.UP * 0.25, mid + Vector3.DOWN * 1.6, Layers.WORLD | Layers.PROPS | Layers.VEHICLES, skip)
	if hit.is_empty():
		return
	var turn := global_rotation.y
	if not up:
		turn = _facing(by as Node3D, hit.position)
	put(hit.position, turn)

func let_go(_by: Node) -> void:
	pass

func taken(by: Node) -> void:
	if _busy():
		return
	if opened:
		_clear()
		fold(true)
	Hand.pick_up(self, by)

# With it in your hands: E or a click.
func use_held() -> bool:
	if opened or not Hand.holds(self):
		return false
	var a := Hand.aim(self, Layers.WORLD | Layers.PROPS | Layers.VEHICLES)
	if a.is_empty():
		Hand.toast("Look at the ground to set it up.")
	else:
		put(a[0], _facing(Hand.me(self), a[0]))
	return true

func _input(event: InputEvent) -> void:
	if opened or not event.is_action_pressed(&"throw", false) or not Core.mouse_should_be_captured() or not Hand.holds(self):
		return
	get_viewport().set_input_as_handled()
	use_held()

# The front towards the player.
static func _facing(p: Node3D, at: Vector3) -> float:
	var to := (p.global_position - at) * Vector3(1, 0, 1)
	return atan2(-to.x, -to.z) if to.length() > 0.05 else p.global_rotation.y

func put(at: Vector3, turn: float) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = (how.room as Vector3) - Vector3(0.04, 0.12, 0.04)
	q.shape = b
	q.transform = Transform3D(Basis(Vector3.UP, turn), at + Vector3.UP * (how.room.y * 0.5 + 0.03) + Vector3(0, 0, how.get("behind", 0.0)).rotated(Vector3.UP, turn))
	q.collision_mask = Layers.WORLD | Layers.PROPS | Layers.VEHICLES
	q.exclude = [get_rid()]
	for h: Dictionary in get_world_3d().direct_space_state.intersect_shape(q, 32):
		var b2 := h.collider as RigidBody3D
		if b2 and b2.mass < 4.0 and not b2.is_in_group(&"glovebox_furniture"):
			continue                 # a cup or a box just gets pushed aside
		Hand.toast("There's no room to set it up here.")
		return false
	var it := Hand.hands(self)
	if it and is_same(it.get("held"), self):
		it.call("drop")
	var a := get_node_or_null(^"Attachable")
	if a and a.get("attached") == true:
		a.call("detach")
	take([true, FloatingOrigin.to_world_of(self, at + Vector3.UP * 0.004), turn], false)
	share.call("tell")
	return true

func fold(at_once := false) -> void:
	take([false, _at, _turn], at_once)
	share.call("tell")

# What's stuck to the table with G lets go before the table folds.
func _clear() -> void:
	for a: Node in get_tree().get_nodes_in_group(&"tld_attachable"):
		if a.get("attached") == true and is_same(a.get("_target"), self):
			a.call("detach")
	for b in get_colliding_bodies_on_top():
		b.sleeping = false

func get_colliding_bodies_on_top() -> Array[RigidBody3D]:
	var all: Array[RigidBody3D] = []
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = how.room + Vector3(0, 0.3, 0)
	q.shape = b
	q.transform = global_transform * Transform3D(Basis(), Vector3(0, how.room.y * 0.5 + 0.15, 0))
	q.collision_mask = Layers.PROPS
	q.exclude = [get_rid()]
	for h: Dictionary in get_world_3d().direct_space_state.intersect_shape(q, 24):
		if h.collider is RigidBody3D and not (h.collider as RigidBody3D).freeze:
			all.append(h.collider)
	return all

# ---------- the state everybody has ----------

func state() -> Array:
	return [opened, _at, _turn]

func take(s: Array, at_once: bool) -> void:
	if s[0] == opened:
		if at_once and not _still():
			_finish()
		return
	opened = s[0]
	_at = s[1]
	_turn = s[2]
	if _seats and not opened:
		_seats.call("all_up")
	if at_once or not is_inside_tree():
		_finish()
		return
	Hand.noise(self, "fold", (1.0 if opened else 0.92) * (1.0 if is_chair() else 0.8), 0.0)
	_moves = opened and not has_meta(&"parked_in")
	_from = global_transform
	if _moves:
		freeze_mode = FREEZE_MODE_KINEMATIC
		freeze = true
		_solid(false)            # carried through a car like this it would shoot it away
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO

func _solid(yes: bool) -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT if yes else 0
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES if yes else 0

func _finish() -> void:
	if _moves:
		freeze = false
		_solid(true)
	_t = 1.0 if opened else 0.0
	_moves = false
	_swap()
	_pose()

func _swap() -> void:
	for s in _shut:
		s.disabled = opened
	for s in _out:
		s.disabled = not opened
	for i in _grips.size():
		_grips[i].disabled = (i == 0) == opened
	set_meta(&"hold_center", Vector3(0, 0.4, 0) if opened else how.folded[0][0])
	if not freeze:
		sleeping = false

func _physics_process(dt: float) -> void:
	var c := Hand.carried(self) or not visible
	if _handle:
		_handle.on(not c)
	if _seats:
		_seats.call("on", opened and _t == 1.0 and not c)
	if c:
		if Hand.holds(self):
			if opened and _still() and not _busy():        # picked up some other way
				fold(true)
			Hand.hint("chair" if is_chair() else "table", "{interact} or a click sets it up where you look.")
	var want := 1.0 if opened else 0.0
	if _t == want:
		return
	_t = move_toward(_t, want, dt / TIME)
	if _moves:
		var to := Transform3D(Basis(Vector3.UP, _turn), FloatingOrigin.to_local_of(self, _at))
		global_transform = _from.interpolate_with(to, smoothstep(0.0, 1.0, _t)) if _t < 1.0 else to
	_pose()
	if _t == want:
		if _moves:
			_moves = false
			freeze = false
			_solid(true)
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
		_swap()

func on_origin_shift(offset: Vector3) -> void:
	_from.origin -= offset

func _pose() -> void:
	var k := smoothstep(0.0, 1.0, _t)
	var axis := Vector3.BACK if how.has("across") else Vector3.RIGHT
	for e: Array in _parts:
		var q: Array = e[1]
		(e[0] as Node3D).transform = Transform3D(Basis(axis, deg_to_rad(lerpf(q[3], q[1], k))), (q[2] as Vector3).lerp(q[0], k))
