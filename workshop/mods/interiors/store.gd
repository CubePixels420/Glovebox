extends Node
# What's inside a glovebox. Put something in and it rides along in the car the way the game's own cargo does:
# it's held still, it doesn't push against the car, it's saved, and other players see it there.

const VM := preload("res://addons/alapok_vehicle/vehicle_mount.gd")
const GAP := 0.012

var car: Node3D
var lid: Node3D            # the opening or the removable lid
var is_open: Callable
var cargo: Node            # the game's own cargo keeper on this car
var room := AABB()         # the space behind the lid, in the car's frame
var hand: Area3D
var _t := 0.0

static func fit(on_car: Node3D, on_lid: Node3D, box: AABB, open: Callable) -> void:
	var keeper: Node = null
	for c in on_car.get_children():
		if c.has_method("is_riding") and c.has_method("park"):
			keeper = c
	if keeper == null:
		return
	var s: Node = new()
	s.name = "GloveboxStore"
	s.car = on_car
	s.lid = on_lid
	s.is_open = open
	s.cargo = keeper
	var deep := clampf(box.size.z + 0.16, 0.2, 0.3)
	s.room = AABB(Vector3(box.position.x, box.position.y, box.end.z - 0.015 - deep), Vector3(box.size.x, box.size.y * 1.15, deep))
	on_car.add_child(s)

func _ready() -> void:
	hand = Hand.new()
	hand.name = "GloveboxInside"
	hand.store = self
	hand.collision_mask = 0
	hand.collision_layer = 0
	hand.monitoring = false
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(room.size.x, room.size.y, 0.05)
	cs.shape = b
	hand.add_child(cs)
	car.add_child(hand)
	hand.position = Vector3(room.get_center().x, room.get_center().y, room.end.z)

func ready_to_use() -> bool:
	return is_instance_valid(lid) and bool(lid.get("mounted")) and bool(is_open.call())

func _physics_process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.15
	hand.collision_layer = Layers.INTERACT if ready_to_use() else 0
	# The game lets cargo go when it isn't resting on anything. In here it always is.
	var apart: Variant = cargo.get("_apart")
	if apart is Dictionary and not (apart as Dictionary).is_empty():
		for b: Node3D in inside():
			(apart as Dictionary).erase(b)

# Everything riding in the box right now, whoever put it there.
func inside() -> Array:
	var out := []
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = room.size
	q.shape = b
	q.transform = car.global_transform * Transform3D(Basis(), room.get_center())
	q.collision_mask = Layers.PROPS
	var look := room.grow(0.03)
	var inv := car.global_transform.affine_inverse()
	for r in car.get_world_3d().direct_space_state.intersect_shape(q, 24):
		var it := r.collider as RigidBody3D
		if it and it.has_meta(&"parked_in") and it.get_meta(&"parked_in") == car and not it.has_meta(&"carried_by") and look.has_point(inv * (it.global_transform * _middle(it))):
			out.append(it)
	# The physics above only knows about something put in just now a moment later.
	var riding: Dictionary = cargo.get("riding")
	for k: Variant in riding:
		if is_instance_valid(k) and not k in out and look.has_point((riding[k] as Transform3D) * _middle(k)):
			out.append(k)
	return out

static func size_of(b: Node3D) -> AABB:
	if not b.has_meta(&"glovebox_size"):
		var box: AABB = VM._bounds_in(b, b, [])
		if box.size.length() < 0.001:
			box = AABB(Vector3.ONE * -0.04, Vector3.ONE * 0.08)
		b.set_meta(&"glovebox_size", box)
	return b.get_meta(&"glovebox_size")

static func _middle(b: Variant) -> Vector3:
	return size_of(b).get_center()

# Where it would go: turned so that it takes the least width, beside what's already there. Empty when it doesn't fit.
func place_for(b: Node3D) -> Dictionary:
	if not b is RigidBody3D or b.is_in_group(&"vehicle") or b.is_in_group(&"player"):
		return {}
	var box := size_of(b)
	var s := box.size
	var best := []
	for turn: Array in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]:   # which side of the item points along x, y, z
		var d := Vector3(s[turn[0]], s[turn[1]], s[turn[2]])
		if d.x <= room.size.x and d.y <= room.size.y and d.z <= room.size.z and (best.is_empty() or d.x < (best[1] as Vector3).x - 0.001):
			best = [turn, d]
	if best.is_empty():
		return { why = "It's too big for the glovebox" }
	var need: Vector3 = best[1]
	var taken := []
	for o: Node3D in inside():
		if o != b:
			var x := (car.global_transform.affine_inverse() * o.global_transform) * size_of(o)
			taken.append([x.position.x - GAP * 0.5, x.end.x + GAP * 0.5])
	taken.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	var x0 := room.position.x
	for r: Array in taken:
		if x0 + need.x <= float(r[0]) + 0.001:
			break
		x0 = maxf(x0, r[1])
	if x0 + need.x > room.end.x + 0.001:
		return { why = "The glovebox is full" }
	var turned := Basis()
	for i in 3:
		var v := Vector3.ZERO
		v[i] = 1.0
		turned[int(best[0][i])] = v
	if turned.determinant() < 0.0:
		turned[int(best[0][2])] = -turned[int(best[0][2])]
	var mid := Vector3(x0 + need.x * 0.5, room.position.y + need.y * 0.5 + 0.004, room.end.z - need.z * 0.5 - 0.005)
	return { xf = Transform3D(turned, mid - turned * box.get_center()) }

func put(b: RigidBody3D) -> bool:
	var p := place_for(b)
	if not p.has("xf"):
		return false
	b.global_transform = car.global_transform * (p.xf as Transform3D)
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	cargo.call("park", b)
	b.reset_physics_interpolation()
	return true

# Let go of something at the open box and it goes in too.
func dropped(b: RigidBody3D) -> bool:
	if not ready_to_use() or not is_instance_valid(b):
		return false
	var at := car.global_transform.affine_inverse() * (b.global_transform * _middle(b))
	return room.grow(0.12).has_point(at) and put(b)

class Hand extends Area3D:
	var store: Node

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

	var _text := ""

	func can_interact(by: Node) -> bool:
		var h := _held(by)
		if h:
			var p: Dictionary = store.call("place_for", h)
			_text = "Put it in the glovebox" if p.has("xf") else str(p.get("why", ""))
			return _text != ""
		var list: Array = store.call("inside")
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
			if (store.call("place_for", h) as Dictionary).has("xf"):
				k.call("drop")
				store.call("put", h)
			return
		var list: Array = store.call("inside")
		if not list.is_empty():
			var b := _nearest(list) as RigidBody3D
			k.call("pick_up", b)

	func use_release(_by: Node, _tap: bool) -> void:
		pass

	# The one the player is looking at.
	func _nearest(list: Array) -> Node3D:
		var cam := get_viewport().get_camera_3d()
		var best: Node3D = list[0]
		var most := -INF
		if cam:
			for b: Node3D in list:
				var d := (-cam.global_basis.z).dot((b.global_position - cam.global_position).normalized())
				if d > most:
					most = d
					best = b
		return best

	static func _name(b: Node) -> String:
		var names := "res://addons/tld_items/tld_item_names.gd"
		return str((load(names) as GDScript).call("of", b)).to_lower() if ResourceLoader.exists(names) else str(b.name)
