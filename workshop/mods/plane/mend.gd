extends Node3D
# Sits in every propeller, on a plane or lying around, and lets the window hammer straighten it. Every blow makes it a bit better.

const Propeller := preload("propeller.gd")

func _enter_tree() -> void:
	add_to_group(&"glovebox_hammer")

func _whose() -> Node3D:
	var n := get_parent()
	while n and not n is VehicleMount and not n is VehiclePart:
		n = n.get_parent()
	return n as Node3D

func _state() -> int:
	var w := _whose()
	if w is VehicleMount:
		return int(w.call("state")) if w.has_method("state") else 0
	return Propeller.state_of(str((w.get("data") as Dictionary).get("source", ""))) if w else 0

# Is it broken, and does the hammer come down on it?
func hammer_seek(from: Vector3, to: Vector3) -> Dictionary:
	if global_position.distance_to(from) > 5.0 or not is_visible_in_tree() or _state() <= 0:
		return {}
	var inv := global_transform.affine_inverse()
	var a := inv * from
	var b := inv * to
	var near := INF
	for q: Array in Propeller.BOXES:
		var box := AABB((q[1] as Vector3) - (q[0] as Vector3) * 0.5, q[0]).grow(0.06)
		var hit: Variant = box.intersects_segment(a, b)
		if hit is Vector3:
			near = minf(near, a.distance_to(hit))
	return { fix = self, at = global_transform * (a + (b - a).normalized() * near), text = "Propeller" } if near < INF else {}

func hammer_mend() -> void:
	var w := _whose()
	var mod := get_node_or_null(^"/root/Glovebox/plane")
	if w and mod:
		mod.call("mend_prop", w, maxi(_state() - 1, 0))
