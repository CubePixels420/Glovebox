extends "res://addons/tld_items/tld_lens_flare.gd"
# The game looks for something in front of the sun from a metre and a half away on. In the RV the wall is closer than that, so the glare
# came right through it. Glass still lets it in.

func _visibility() -> float:
	var v := super()
	var cam := get_viewport().get_camera_3d()
	if v <= 0.0 or cam == null or sun == null:
		return v
	var dir := sun.global_basis.z.normalized()
	var from := cam.global_position
	var end := from + dir * 1.6
	for i in 6:
		var hit := cam.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, end, Layers.VEHICLES))
		if hit.is_empty():
			return v
		var c := hit.collider as CollisionObject3D
		if c and c.has_method("windows_open"):
			var s := c.shape_owner_get_owner(c.shape_find_owner(int(hit.shape))) as Node
			if s and not s.has_meta(&"see_through"):
				return 0.0
		from = (hit.position as Vector3) + dir * 0.03
		if from.distance_to(cam.global_position) > 1.6:
			return v
	return v
