extends RefCounted
# Walls inside cars: the partition of a police car or a van. Nothing you shoot gets through one.
# Whatever is such a wall is in the group "glovebox_shield" and has `stops_shot(from, to)`, which gives back how much of the way
# a bullet gets (0 to 1), or INF when it misses, and `shield_car()`, the car it's in. All in the place where the car is for the game.

const GROUP := &"glovebox_shield"

# The first one a line runs into: { t (metres), at, car, solid }. Empty when there's none.
static func first(tree: SceneTree, from: Vector3, to: Vector3) -> Dictionary:
	var out := {}
	var most := from.distance_to(to)
	for n: Node in tree.get_nodes_in_group(GROUP):
		var car := n.call("shield_car") as Node3D
		if car == null or not car.is_inside_tree() or Geometry3D.get_closest_point_to_segment(car.global_position, from, to).distance_to(car.global_position) > 7.0:
			continue
		var f: float = n.call("stops_shot", from, to)
		if f < 1.0 and f * most < float(out.get("t", INF)):
			out = { t = f * most, at = from.lerp(to, f), car = car, solid = not n.has_method("is_net") or not bool(n.call("is_net", from.lerp(to, f))) }
	return out
