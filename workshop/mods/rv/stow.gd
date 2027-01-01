extends Node
# Putting things into the RV's cupboards, drawers, under its seats and into its hatches. What's in there rides along the
# way the game's own cargo does: it's held still, it's saved, and the other players see it. A drawer takes it along.

const VM := preload("res://addons/alapok_vehicle/vehicle_mount.gd")
const GAP := 0.01

# [what opens it (one is enough), from, to (in the RV's own metres), the side you reach in from, what it's called]
const ROOMS := [
	[["KitchenDrawer1"], Vector3(-1.02, 0.373, 0.47), Vector3(-0.50, 0.60, 0.89), "up", "drawer"],
	[["KitchenDrawer2"], Vector3(-1.02, 0.652, 0.47), Vector3(-0.50, 0.835, 0.89), "up", "drawer"],
	[["KitchenDrawer3"], Vector3(-1.02, 0.881, 0.47), Vector3(-0.50, 1.06, 0.89), "up", "drawer"],
	[["KitchenDrawerPots"], Vector3(-1.02, 0.373, 1.72), Vector3(-0.50, 0.55, 2.25), "up", "drawer"],
	[["KitchenDoorA"], Vector3(-1.07, 0.625, 0.94), Vector3(-0.54, 1.05, 1.30), "right", "cupboard"],
	[["KitchenDoorA"], Vector3(-1.07, 0.357, 0.94), Vector3(-0.54, 0.605, 1.30), "right", "cupboard"],
	[["KitchenDoorB"], Vector3(-1.07, 0.625, 1.31), Vector3(-0.54, 0.98, 1.67), "right", "cupboard"],
	[["KitchenDoorB"], Vector3(-1.07, 0.357, 1.31), Vector3(-0.54, 0.605, 1.67), "right", "cupboard"],
	[["OvenDoor"], Vector3(-0.94, 0.794, 1.76), Vector3(-0.54, 0.945, 2.20), "right", "oven"],
	[["OvenDoor"], Vector3(-0.94, 0.617, 1.76), Vector3(-0.54, 0.78, 2.20), "right", "oven"],
	[["FridgeDoor"], Vector3(0.63, 0.418, 0.84), Vector3(0.975, 0.66, 1.28), "left", "fridge"],
	[["FridgeDoor"], Vector3(0.63, 0.676, 0.84), Vector3(0.975, 0.865, 1.28), "left", "fridge"],
	[["FridgeDoor"], Vector3(0.63, 0.88, 0.84), Vector3(0.975, 1.24, 1.28), "left", "fridge"],
	[["FreezerDoor"], Vector3(0.63, 1.29, 0.84), Vector3(0.975, 1.48, 1.28), "left", "freezer"],
	[["FreezerDoor"], Vector3(0.63, 1.496, 0.84), Vector3(0.975, 1.69, 1.28), "left", "freezer"],
	[["FridgeTopDoor"], Vector3(0.535, 1.785, 0.79), Vector3(1.065, 2.185, 1.33), "left", "cupboard"],
	[["DinetteSeatFront", "DinetteDoorFront"], Vector3(-1.04, 0.268, -1.08), Vector3(-0.45, 0.532, -0.66), "up", "seat box"],
	[["DinetteSeatRear", "DinetteDoorRear"], Vector3(-1.04, 0.268, -0.035), Vector3(-0.45, 0.532, 0.385), "up", "seat box"],
	[["SofaSeatA"], Vector3(0.515, 0.268, -0.55), Vector3(0.87, 0.512, -0.11), "up", "seat box"],
	[["SofaSeatB"], Vector3(0.515, 0.268, -1.05), Vector3(0.87, 0.512, -0.585), "up", "seat box"],
	[["BedDoorL"], Vector3(-0.39, 0.325, 2.38), Vector3(-0.045, 0.625, 2.96), "front", "cupboard"],
	[["BedDoorR"], Vector3(-0.012, 0.325, 2.38), Vector3(0.333, 0.625, 2.96), "front", "cupboard"],
	[["MirrorDoor"], Vector3(0.685, 1.367, 1.425), Vector3(1.015, 1.79, 1.515), "back", "mirror cabinet"],
	[["Glovebox"], Vector3(0.32, 0.565, -2.41), Vector3(0.76, 0.715, -2.285), "back", "glovebox"],
	[["Hatchl1"], Vector3(-1.10, 0.055, -0.04), Vector3(-0.50, 0.26, 0.39), "left", "hatch"],
	[["Hatchl2"], Vector3(-1.10, 0.055, 2.32), Vector3(-0.30, 0.43, 3.05), "left", "hatch"],
	[["Hatchr1"], Vector3(0.30, 0.055, 2.32), Vector3(1.10, 0.43, 3.05), "right", "hatch"],
	[["RearCupDoor1"], Vector3(-1.075, 1.815, 3.17), Vector3(-0.57, 2.195, 3.43), "front", "cupboard"],
	[["RearCupDoor2"], Vector3(-0.53, 1.815, 3.17), Vector3(-0.02, 2.195, 3.43), "front", "cupboard"],
	[["RearCupDoor3"], Vector3(0.02, 1.815, 3.17), Vector3(0.53, 2.195, 3.43), "front", "cupboard"],
	[["RearCupDoor4"], Vector3(0.57, 1.815, 3.17), Vector3(1.075, 2.195, 3.43), "front", "cupboard"],
	[["UpperDoorL1"], Vector3(-1.075, 1.79, 1.815), Vector3(-0.80, 2.185, 2.265), "right", "cupboard"],
	[["UpperDoorL2"], Vector3(-1.075, 1.79, 1.335), Vector3(-0.80, 2.185, 1.785), "right", "cupboard"],
	[["UpperDoorL3"], Vector3(-1.075, 1.79, 0.855), Vector3(-0.80, 2.185, 1.305), "right", "cupboard"],
	[["UpperDoorL4"], Vector3(-1.075, 1.79, 0.365), Vector3(-0.80, 2.185, 0.82), "right", "cupboard"],
	[["UpperDoorL5"], Vector3(-1.075, 1.79, -0.12), Vector3(-0.80, 2.185, 0.33), "right", "cupboard"],
	[["UpperDoorL6"], Vector3(-1.075, 1.79, -0.605), Vector3(-0.80, 2.185, -0.155), "right", "cupboard"],
	[["UpperDoorL7"], Vector3(-1.075, 1.79, -1.085), Vector3(-0.80, 2.185, -0.635), "right", "cupboard"],
	[["UpperDoorR1"], Vector3(0.80, 1.79, -0.565), Vector3(1.075, 2.185, -0.075), "left", "cupboard"],
	[["UpperDoorR2"], Vector3(0.80, 1.79, -1.085), Vector3(1.075, 2.185, -0.595), "left", "cupboard"],
]
const WAY := { "up": Vector3.UP, "right": Vector3.RIGHT, "left": Vector3.LEFT, "front": Vector3.FORWARD, "back": Vector3.BACK }

var car: RigidBody3D
var fit: Node
var cargo: Node              # the game's own cargo keeper on this car
var rooms: Array[Dictionary] = []
var _t := 0.0

func plan() -> Array:
	return ROOMS

func _ready() -> void:
	for r: Array in plan():
		var a: Vector3 = r[1]
		var b: Vector3 = r[2]
		var e := { lids = r[0], box = AABB(a, b - a), way = WAY[r[3]], title = r[4], shift = Vector3.ZERO }
		var h := Hand.new()
		h.name = "StowHand%d" % rooms.size()
		h.stow = self
		h.room = e
		h.collision_layer = 0
		h.collision_mask = 0
		h.monitoring = false
		var cs := CollisionShape3D.new()
		var s := BoxShape3D.new()
		var w := (e.way as Vector3).abs()
		s.size = (e.box as AABB).size * (Vector3.ONE - w) + w * 0.03
		cs.shape = s
		h.add_child(cs)
		car.add_child(h)
		e.hand = h
		e.mouth = (e.box as AABB).get_center() + (e.way as Vector3) * ((e.box as AABB).size * w).length() * 0.5
		# The game only finds it in front of the car's solid wood, and the fridge stands in a whole block of that.
		e.mouth += (e.way as Vector3) * ({ "fridge": 0.09, "freezer": 0.09, "glovebox": 0.045 }.get(e.title, 0.012) as float if r.size() < 6 else float(r[5]))
		h.position = e.mouth
		rooms.append(e)

func _physics_process(dt: float) -> void:
	if cargo == null:
		for c in car.get_children():
			if c.has_method("is_riding") and c.has_method("park"):
				cargo = c
		return
	for r in rooms:
		if r.title == "drawer":
			_slide(r)
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.12
	for r in rooms:
		var on := is_open(r)
		var h: Area3D = r.hand
		h.collision_layer = Layers.INTERACT if on else 0
		if on:
			h.position = (r.mouth as Vector3) + (r.shift as Vector3)
	# The game lets cargo go when it isn't resting on anything. In here it always is.
	var apart: Variant = cargo.get("_apart")
	if apart is Dictionary and not (apart as Dictionary).is_empty():
		for b: Variant in (apart as Dictionary).keys():
			if is_instance_valid(b) and room_of(b) != null:
				(apart as Dictionary).erase(b)

func is_open(r: Dictionary) -> bool:
	for n: String in r.lids:
		if fit.by_name.has(n):
			if fit.amount(n) > 0.45:
				return true
		else:
			var o := car.get_node_or_null(NodePath(n))
			if o == null or o.get("mounted") == false or float(o.get("amount")) > 0.45:
				return true
	return false

# A drawer takes along what's in it.
func _slide(r: Dictionary) -> void:
	var n: String = r.lids[0]
	if not fit.by_name.has(n):
		return
	var e: Dictionary = fit.list[fit.by_name[n]]
	var to: Vector3 = (e.axis as Vector3) * float(e.open) * float(e.shown)
	var by := to - (r.shift as Vector3)
	if by.length_squared() < 1e-8:
		return
	var riding: Dictionary = cargo.get("riding")
	for b: Node3D in inside(r):
		if not riding.has(b):
			continue   # somebody else put it in, their game moves it
		riding[b] = (riding[b] as Transform3D).translated(by)
		b.set_meta(&"parked_rel", riding[b])
	r.shift = to

static func size_of(b: Node3D) -> AABB:
	if not b.has_meta(&"glovebox_size"):
		var box: AABB = VM._bounds_in(b, b, [])
		if box.size.length() < 0.001:
			box = AABB(Vector3.ONE * -0.04, Vector3.ONE * 0.08)
		b.set_meta(&"glovebox_size", box)
	return b.get_meta(&"glovebox_size")

func inside(r: Dictionary) -> Array:
	var out := []
	var riding: Dictionary = cargo.get("riding")
	var look := AABB((r.box as AABB).position + (r.shift as Vector3), (r.box as AABB).size).grow(0.03)
	for k: Variant in riding:
		if is_instance_valid(k) and not (k as Node).has_meta(&"carried_by") and look.has_point((riding[k] as Transform3D) * size_of(k).get_center()):
			out.append(k)
	# What other players put in is theirs, this machine only sees where it is.
	var inv := car.global_transform.affine_inverse()
	var q := PhysicsShapeQueryParameters3D.new()
	var s := BoxShape3D.new()
	s.size = (r.box as AABB).size
	q.shape = s
	q.transform = car.global_transform * Transform3D(Basis(), (r.box as AABB).get_center() + (r.shift as Vector3))
	q.collision_mask = Layers.PROPS
	for h in car.get_world_3d().direct_space_state.intersect_shape(q, 32):
		var b := h.collider as RigidBody3D
		if b and not b in out and b.has_meta(&"parked_in") and is_same(b.get_meta(&"parked_in"), car) and not b.has_meta(&"carried_by") and look.has_point(inv * (b.global_transform * size_of(b).get_center())):
			out.append(b)
	return out

func room_of(b: Node3D) -> Variant:
	var riding: Dictionary = cargo.get("riding")
	if not riding.has(b):
		return null
	var at: Vector3 = (riding[b] as Transform3D) * size_of(b).get_center()
	for r in rooms:
		if AABB((r.box as AABB).position + (r.shift as Vector3), (r.box as AABB).size).grow(0.03).has_point(at):
			return r
	return null

# Where it would go: every way to turn it, beside, behind and on top of what's already there. Empty when it doesn't fit.
func place_for(b: Node3D, r: Dictionary) -> Dictionary:
	if not b is RigidBody3D or b.is_in_group(&"vehicle") or b.is_in_group(&"player"):
		return {}
	var room := AABB((r.box as AABB).position + (r.shift as Vector3), (r.box as AABB).size)
	var box := size_of(b)
	var there: Array[AABB] = []
	var inv := car.global_transform.affine_inverse()
	for o: Node3D in inside(r):
		if o != b:
			there.append(((inv * o.global_transform) * size_of(o)).grow(GAP * 0.5))
	var fits := false
	var best := {}
	var score := INF
	var out: Vector3 = r.way if (r.way as Vector3).y == 0.0 else Vector3(-signf(room.get_center().x), 0, 0)
	for turn: Array in [[0, 1, 2], [2, 1, 0], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1]]:   # which side of the item points along x, y, z
		var d := Vector3(box.size[turn[0]], box.size[turn[1]], box.size[turn[2]])
		if d.x > room.size.x or d.y > room.size.y or d.z > room.size.z:
			continue
		fits = true
		var xs := [room.position.x, room.end.x - d.x]
		var ys := [room.position.y]
		var zs := [room.position.z, room.end.z - d.z]
		for t in there.slice(0, 14):
			xs.append(t.end.x)
			xs.append(t.position.x - d.x)
			ys.append(t.end.y)
			zs.append(t.end.z)
			zs.append(t.position.z - d.z)
		for y: float in ys:
			if y + d.y > room.end.y + 0.002:
				continue
			for x: float in xs:
				if x < room.position.x - 0.001 or x + d.x > room.end.x + 0.001:
					continue
				for z: float in zs:
					if z < room.position.z - 0.001 or z + d.z > room.end.z + 0.001:
						continue
					# Low first, then upright as it is, then near the front.
					var s := (y - room.position.y) * 10.0 + d.y * 0.5 - Vector3(x, 0, z).dot(out) * 0.3 + (0.0 if turn[1] == 1 else 0.4)
					if s >= score:
						continue
					var me := AABB(Vector3(x, y, z), d).grow(-0.002)
					if there.any(func(t: AABB) -> bool: return t.intersects(me)):
						continue
					if y > room.position.y + 0.001 and not there.any(func(t: AABB) -> bool: return absf(t.end.y - y) < 0.002 and AABB(Vector3(t.position.x, 0, t.position.z), Vector3(t.size.x, 1, t.size.z)).has_point(Vector3(x + d.x * 0.5, 0.5, z + d.z * 0.5))):
						continue
					score = s
					best = { turn = turn, at = Vector3(x, y, z), d = d }
	if best.is_empty():
		return { why = "The %s is full" % r.title if fits else "It's too big for the " + str(r.title) }
	var turned := Basis()
	for i in 3:
		var v := Vector3.ZERO
		v[i] = 1.0
		turned[int(best.turn[i])] = v
	if turned.determinant() < 0.0:
		turned[int(best.turn[2])] = -turned[int(best.turn[2])]
	var mid: Vector3 = best.at + best.d * 0.5 + Vector3(0, 0.002, 0)
	return { xf = Transform3D(turned, mid - turned * box.get_center()) }

func put(b: RigidBody3D, r: Dictionary) -> bool:
	var p := place_for(b, r)
	if not p.has("xf"):
		return false
	b.global_transform = car.global_transform * (p.xf as Transform3D)
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	cargo.call("park", b)
	b.reset_physics_interpolation()
	return true

# Let go of something at an open cupboard and it goes in too.
func dropped(b: RigidBody3D) -> bool:
	if cargo == null or not is_instance_valid(b):
		return false
	var at := car.global_transform.affine_inverse() * (b.global_transform * size_of(b).get_center())
	for r in rooms:
		if is_open(r) and AABB((r.box as AABB).position + (r.shift as Vector3), (r.box as AABB).size).grow(0.1).has_point(at) and put(b, r):
			return true
	return false

class Hand extends Area3D:
	var stow: Node
	var room: Dictionary
	var _text := ""
	var _of := 0
	var _until := 0

	static func _keeper(by: Node) -> Node:
		if by:
			for c in by.get_children():
				if "held" in c and c.has_method("pick_up"):
					return c
		return null

	static func _held(by: Node) -> RigidBody3D:
		var k := _keeper(by)
		var h: Variant = k.get("held") if k else null
		return h if is_instance_valid(h) and h is RigidBody3D else null

	func can_interact(by: Node) -> bool:
		var h := _held(by)
		if h:
			if h.get_instance_id() != _of or Time.get_ticks_msec() > _until:
				_of = h.get_instance_id()
				_until = Time.get_ticks_msec() + 400
				var p: Dictionary = stow.call("place_for", h, room)
				_text = "Put it in the " + str(room.title) if p.has("xf") else str(p.get("why", ""))
			return _text != ""
		_of = 0
		var list: Array = stow.call("inside", room)
		if list.is_empty():
			return false
		_text = "Take out: " + _name(_nearest(list))
		return true

	func get_interact_text() -> String:
		return _text

	func use_press(by: Node) -> void:
		var k := _keeper(by)
		if k == null:
			return
		var h := _held(by)
		if h:
			if (stow.call("place_for", h, room) as Dictionary).has("xf"):
				k.call("drop")
				stow.call("put", h, room)
			_of = 0
			return
		var list: Array = stow.call("inside", room)
		if not list.is_empty():
			var b := _nearest(list) as RigidBody3D
			var size: AABB = stow.call("size_of", b)
			# Out in front of it first, so that it doesn't get stuck behind the wood.
			k.call("pick_up", b)
			var way := (stow.car as Node3D).global_basis * (room.way as Vector3)
			b.global_position = global_position + way * (size.size.length() * 0.5 + 0.05) - b.global_basis * size.get_center()
			b.reset_physics_interpolation()

	func use_release(_by: Node, _tap: bool) -> void:
		pass

	# The one the player is looking at.
	func _nearest(list: Array) -> Node3D:
		var cam := get_viewport().get_camera_3d()
		var best: Node3D = list[0]
		var most := -INF
		if cam:
			for b: Node3D in list:
				var d := (-cam.global_basis.z).dot((b.global_transform * (stow.call("size_of", b) as AABB).get_center() - cam.global_position).normalized())
				if d > most:
					most = d
					best = b
		return best

	static func _name(b: Node) -> String:
		var names := "res://addons/tld_items/tld_item_names.gd"
		return str((load(names) as GDScript).call("of", b)).to_lower() if ResourceLoader.exists(names) else str(b.name)
