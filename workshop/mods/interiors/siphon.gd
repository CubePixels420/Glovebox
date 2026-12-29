extends Node
# A siphon hose in a car pushed the car around: one end rides along with the car, and the rest of it pressed against
# the body from inside. Inside a car it now only touches the copy of the car that loose cargo lies on, which can't be pushed.

const NEAR := 0.25
var _t := 0.0
var _hoses: Node

func _physics_process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.1
	if not is_instance_valid(_hoses) or not _hoses.is_inside_tree():
		_hoses = get_tree().current_scene.get_node_or_null(^"Hoses") if get_tree().current_scene else null
	if _hoses == null or not _hoses.get("_hoses") is Array or (_hoses.get("_hoses") as Array).is_empty():
		return
	var cars := get_tree().get_nodes_in_group(&"vehicle").filter(func(c: Node) -> bool: return c is RigidBody3D and c.get("_body_box") is AABB)
	for h: Variant in _hoses.get("_hoses"):
		if h == null or not h.get("pieces") is Array:
			continue
		for p: Variant in h.get("pieces"):
			if not is_instance_valid(p) or not p is RigidBody3D:
				continue
			var b := p as RigidBody3D
			var inside := false
			for c: RigidBody3D in cars:
				if c.global_position.distance_squared_to(b.global_position) < 200.0 and (c.get("_body_box") as AABB).grow(NEAR).has_point(c.to_local(b.global_position)):
					inside = true
					break
			if b.has_meta(&"carried_by"):
				continue
			if inside and b.collision_mask & Layers.VEHICLES:
				b.set_meta(&"glovebox_mask", b.collision_mask)
				b.collision_mask = b.collision_mask & ~Layers.VEHICLES
			elif not inside and b.has_meta(&"glovebox_mask"):
				b.collision_mask = int(b.get_meta(&"glovebox_mask"))
				b.remove_meta(&"glovebox_mask")
