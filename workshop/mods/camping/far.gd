extends Node3D
# The game's hand only reaches the ground right at your feet. A carpet lies there flat, so this feels it from further off, unless
# there's something on it or in front of it.

const Hand := preload("hand.gd")
const REACH := 3.6
var carpet: Node3D
var vehicle: Node:          # what you get
	get: return _other if is_instance_valid(_other) else carpet.get("_under")
var _other: Node            # something lying on it, where you look

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")

func aim_t(from: Vector3, dir: Vector3, _most: float) -> float:
	_other = null
	var t := _feel(from, dir)
	if t < INF:
		var p := Hand.me(self)
		_other = Hand.on_it(carpet, from, dir, from + dir.normalized() * t, [(p as CollisionObject3D).get_rid()] as Array[RID])
	return t

func _feel(from: Vector3, dir: Vector3) -> float:
	if carpet.get("laid") != true or carpet.global_position.distance_squared_to(from) > 40.0 or not is_instance_valid(carpet.get("_under")) or not bool(carpet.call("can_use", null)):
		return INF
	var p := Hand.me(self)
	var it := p.get_node_or_null(^"Interactor") if p else null
	if it == null or it.get("held") != null:
		return INF
	var car: Node3D = carpet.call("car")
	var seat := p.get("seat") as Node
	if seat and (car == null or not car.is_ancestor_of(seat)):
		return INF
	var skip: Array[RID] = [(p as CollisionObject3D).get_rid()]
	var mask := Layers.WORLD | Layers.PROPS | Layers.INTERACT
	if car:
		# The car around it isn't in the way, only what you can see of it is.
		var to := from + dir.normalized() * REACH
		var hit := Hand.ray(carpet, from, to, mask, skip)
		if hit.is_empty() or hit.collider != carpet.get("_under"):
			return INF
		var far := from.distance_to(hit.position)
		var in_way := Hand.ray(carpet, from, to, Layers.VEHICLE_CARGO, skip)
		return far if in_way.is_empty() or from.distance_to(in_way.position) > far - 0.15 else INF
	var hit := Hand.ray(carpet, from, from + dir.normalized() * REACH, mask | Layers.VEHICLES, skip)
	return from.distance_to(hit.position) if not hit.is_empty() and (hit.collider == carpet.get("_under") or bool(carpet.call("has_on", hit.position)) and hit.collider is StaticBody3D) else INF
