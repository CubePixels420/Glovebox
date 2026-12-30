extends Node
# The wall behind the front seats of a van stops bullets while it's on. Its window, if it has one, doesn't.

var slot: Node3D
var car: Node3D

func _enter_tree() -> void:
	add_to_group(&"glovebox_shield")

func shield_car() -> Node3D:
	return car

func stops_shot(from: Vector3, to: Vector3) -> float:
	if not is_instance_valid(slot) or slot.get("mounted") != true:
		return INF
	var best := INF
	for c in slot.get_children():
		var m := c as MeshInstance3D
		if m == null or m.mesh == null or not str(m.name).begins_with("separator") or not m.is_visible_in_tree():
			continue
		var sc := m.global_basis.get_scale()
		if absf(sc.x) < 1e-6 or absf(sc.y) < 1e-6 or absf(sc.z) < 1e-6:
			continue
		var tm := VehicleMount._tri_mesh(m.mesh, sc)
		if tm == null:
			continue
		var x := Transform3D(m.global_basis * Basis.from_scale(Vector3.ONE / sc), m.global_position)
		var inv := x.affine_inverse()
		var hit := tm.intersect_segment(inv * from, inv * to)
		if not hit.is_empty():
			best = minf(best, from.distance_to(x * (hit.position as Vector3)) / maxf(from.distance_to(to), 0.001))
	return best
