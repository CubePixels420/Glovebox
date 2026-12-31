extends Node3D
# The game's hand only reaches the ground right at your feet. A carpet lies there flat, so this feels it from further off, unless
# there's something on it or in front of it.

const Hand := preload("hand.gd")
const REACH := 3.6
var carpet: Node3D
var vehicle: Node:          # what you get
	get: return carpet.get("_under")

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")

func aim_t(from: Vector3, dir: Vector3, _most: float) -> float:
	if carpet.get("laid") != true or carpet.global_position.distance_squared_to(from) > 40.0 or not is_instance_valid(carpet.get("_under")) or not bool(carpet.call("can_use", null)):
		return INF
	var p := Hand.me(self)
	var it := p.get_node_or_null(^"Interactor") if p else null
	if it == null or it.get("held") != null or p.get("seat") != null:
		return INF
	var skip: Array[RID] = [(p as CollisionObject3D).get_rid()]
	var hit := Hand.ray(carpet, from, from + dir.normalized() * REACH, Layers.WORLD | Layers.PROPS | Layers.INTERACT | Layers.VEHICLES, skip)
	return from.distance_to(hit.position) if not hit.is_empty() and (hit.collider == vehicle or bool(carpet.call("has_on", hit.position)) and hit.collider is StaticBody3D) else INF
