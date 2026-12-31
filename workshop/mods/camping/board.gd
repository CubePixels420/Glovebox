extends Node
# F with a carpet in your hands makes a whole car floor of it, F with empty hands takes it out again. The host does it, so everybody
# has the same.

const Hand := preload("hand.gd")
const Floor := preload("floor.gd")
const Look := preload("look.gd")
const Place := preload("place.gd")
const DIR := "res://glovebox/mods/camping/"
const ASK := "glovebox_floor?"
const GIVE := "glovebox_floor!"
const NO := "glovebox_floor-"
const REACH := 3.6
const NODE := ^"GloveboxFloor"

var _spot: Node3D
var _car: Node3D             # whose floor you look at
var _at := Vector3.ZERO      # where, in the car
var _roll: Node3D            # the carpet in your hands
var _swap := false
var _other: Node             # something lying on the carpet, where you look

# What the hand gets when you look at a floor. E does what it would have done without this.
class Spot extends Node3D:
	var mod: Node
	var vehicle: Node:
		get: return mod.get("_other") if is_instance_valid(mod.get("_other")) else self
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
		return mod.call("look", from, dir, most)
	func can_interact(_by: Node) -> bool:
		return true
	func _behind() -> Node:
		var c: Variant = mod.get("_car")
		return c as Node if is_instance_valid(c) and mod.get("_roll") == null else null
	func get_interact_text() -> String:
		var c := _behind()
		return str(c.call("get_interact_text")) if c and bool(c.call("can_interact", Hand.me(self))) else ""
	func use_press(by: Node) -> void:
		var r: Variant = mod.get("_roll")
		if is_instance_valid(r):
			r.call("use_held")
		elif _behind():
			_behind().call("use_press", by)
	func use_release(by: Node, tap: bool) -> void:
		if _behind():
			_behind().call("use_release", by, tap)
	func wants_drag() -> bool:
		return _behind() != null and bool(_behind().call("wants_drag"))
	func use_drag(by_how: Vector2, by: Node) -> void:
		if _behind():
			_behind().call("use_drag", by_how, by)
	func get_take_off_text(_by: Node = null) -> String:
		return mod.call("words")
	func take_off_press(_by: Node) -> void:
		mod.call("press")
	func held_press(_by: Node) -> bool:
		return mod.call("press")

func _ready() -> void:
	name = "Board"
	_spot = Spot.new()
	_spot.name = "Spot"
	_spot.mod = self
	add_child(_spot)
	var net := _net()
	if net:
		net.connect(&"big_message", _message)

func car_added(car: Node) -> void:
	if car is Node3D and not car.has_node(NODE):
		var f := Floor.new()
		f.car = car
		car.add_child(f)

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	var n := _net()
	return n != null and bool(n.call("is_online"))

func _host() -> bool:
	return not _online() or bool(_net().call("is_server"))

static func _style(n: Variant) -> String:
	if not is_instance_valid(n) or not n is Node or not (n as Node).is_in_group(&"glovebox_carpet") or n.get("laid") != false:
		return ""
	return str(n.get("style"))

# ---------- what you look at ----------

func look(from: Vector3, dir: Vector3, _most: float) -> float:
	_car = null
	_roll = null
	_other = null
	var me := Hand.me(self)
	var it := me.get_node_or_null(^"Interactor") if me else null
	if it == null:
		return INF
	var h: Variant = it.get("held")
	var style := _style(h) if is_instance_valid(h) else ""
	if is_instance_valid(h) and style == "":
		return INF
	if style != "" and (h as Node).get("_place") and h.get("_place").going:
		return INF                   # you're dragging a corner
	# Without a carpet in your hands only cars that have one matter.
	if style == "" and not get_tree().get_nodes_in_group(&"glovebox_floors").any(func(f: Node) -> bool: return (f as Node3D).global_position.distance_squared_to(from) < 400.0):
		return INF
	var skip: Array[RID] = [(me as CollisionObject3D).get_rid()]
	if style != "":
		skip.append((h as CollisionObject3D).get_rid())
	dir = dir.normalized()
	var hit := Hand.ray(_spot, from, from + dir * REACH, Layers.WORLD | Layers.VEHICLE_CARGO, skip)
	if hit.is_empty():
		return INF
	var car := Place.car_of(hit)
	if car == null or not car.has_node(NODE):
		return INF
	var up := car.global_basis.y.normalized()
	if absf((hit.normal as Vector3).dot(up)) < 0.6 or dir.dot(up) > -0.02:
		return INF
	# Things that lie on it come first.
	var q := PhysicsRayQueryParameters3D.create(from, hit.position, Layers.PROPS | Layers.INTERACT, skip)
	q.collide_with_areas = true
	if style == "" and not _spot.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return INF
	var spot := car.global_transform.affine_inverse() * (Hand.moved(car).affine_inverse() * (hit.position as Vector3))
	var f := car.get_node(NODE)
	var i: int = f.call("at", spot)
	if style == "" and (i < 0 or car.has_method("get_take_off_text") and str(car.call("get_take_off_text", me)) != ""):
		return INF
	if style != "" and i >= 0 and f.get("list")[i][1] == style:
		return INF
	if style == "":
		_other = Hand.on_it(_spot, from, dir, hit.position, skip)
	_car = car
	_at = spot
	_roll = h as Node3D if style != "" else null
	_swap = i >= 0
	_spot.global_position = hit.position
	_spot.set_meta(&"attached_to", car)       # or you couldn't reach it from a seat
	return maxf(from.distance_to(hit.position) - 0.02, 0.02)

func words() -> String:
	if not is_instance_valid(_car):
		return ""
	return "Take the carpet out of the car" if _roll == null else "Swap the car's carpet for this one" if _swap else "Make this the car's whole floor"

func press() -> bool:
	if not is_instance_valid(_car):
		return false
	var sc := get_tree().current_scene
	var a := str(sc.get_path_to(_car))
	var b := ""
	if is_instance_valid(_roll):
		b = str(sc.get_path_to(_roll))
	if _host():
		_do(a, _at, b, 1)
	else:
		_net().call("send_big", 1, ASK, [a, _at, b])
	return true

# ---------- the host ----------

func _message(sender: int, kind: String, value: Variant) -> void:
	if kind == ASK and _host() and value is Array and value.size() == 3 and value[0] is String and value[1] is Vector3 and (value[1] as Vector3).is_finite() and value[2] is String:
		_do(value[0], value[1], value[2], sender)
	elif sender == 1 and not _host() and kind == GIVE and value is String:
		_take(NodePath(value))
	elif sender == 1 and not _host() and kind == NO:
		_sorry()

func _sorry() -> void:
	Hand.toast("There's no floor here to put it on.")

func _do(a: String, at: Vector3, b: String, who: int) -> void:
	var sc := get_tree().current_scene
	var car := sc.get_node_or_null(NodePath(a)) as Node3D
	var f := car.get_node_or_null(NODE) if car else null
	var net := _net()
	var p: Node3D = net.call("player_node", who) as Node3D if _online() and who != 1 else Hand.me(self)
	if f == null or p == null or p.global_position.distance_to(car.to_global(at)) > 7.0:
		return
	var roll := sc.get_node_or_null(NodePath(b)) if b != "" else null
	var style := _style(roll)
	if b != "" and style == "":
		return
	var had: int = f.call("at", at)
	if b == "" and had < 0:
		return
	var back: Array = [f.get("list")[had][1]] if had >= 0 else []
	var more: Variant = f.call("put", at, style)
	if more == null:
		if who == 1:
			_sorry()
		else:
			net.call("send_big", who, NO, "")
		return
	back.append_array(more)
	if roll:
		if who == 1:
			var it := p.get_node_or_null(^"Interactor")
			if it and is_same(it.get("held"), roll):
				it.call("drop")
		var ent: Node = net.call("entity_of", roll) if net else null
		if _online() and ent:
			net.call("despawn", int(ent.get("net_id")))
		else:
			roll.queue_free()
	Hand.noise(car, "roll", 1.15, 0.0)
	if _online():
		_heard.rpc(a)
	for k in back.size():
		var way := (-p.global_basis.z * Vector3(1, 0, 1)).normalized()
		var spot := Transform3D(Basis(Vector3.UP, atan2(-way.x, -way.z)), car.to_global(at) + Vector3.UP * (0.35 + 0.2 * k))
		var n := get_parent().call("_put", "carpet_" + str(back[k]), spot) as Node3D
		if n == null or k > 0:
			continue
		if who == 1:
			_take(sc.get_path_to(n))
		else:
			net.call("send_big", who, GIVE, str(sc.get_path_to(n)))

@rpc("authority", "call_remote", "unreliable")
func _heard(a: String) -> void:
	var car := get_tree().current_scene.get_node_or_null(NodePath(a)) as Node3D if get_tree().current_scene else null
	if car:
		Hand.noise(car, "roll", 1.15, 0.0)

# Into your hands. In somebody else's game it can take a moment before it's there.
func _take(path: NodePath) -> void:
	for i in 40:
		var n := get_tree().current_scene.get_node_or_null(path) if get_tree().current_scene else null
		var me := Hand.me(self)
		var it := me.get_node_or_null(^"Interactor") if me else null
		if n is RigidBody3D and it:
			await get_tree().physics_frame
			if is_instance_valid(n) and it.get("held") == null:
				Hand.pick_up(n, me)
			return
		await get_tree().create_timer(0.05).timeout
