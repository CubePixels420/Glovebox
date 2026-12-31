extends Node3D
# Something small on a trailer you look at and press E.

var text := ""
var press := Callable()
var reach := 0.05
var on := true
var vehicle: Node:           # what the player ends up aiming at
	get: return self

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")

func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	if not on:
		return INF
	var to := global_position - from
	var along := to.dot(dir)
	if along < 0.0 or along > minf(most + 0.2, 2.2) or (to - dir * along).length() > reach:
		return INF
	return along

func can_interact(_by: Node) -> bool:
	return on

func get_interact_text() -> String:
	return text

func use_press(_by: Node) -> void:
	press.call()

func use_release(_by: Node, _tap: bool) -> void:
	pass
