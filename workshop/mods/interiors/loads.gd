extends Node
# The game counts what's in a car by the pieces things are made of, and stops at 32. A bar stool has 24 and a wheel 12, so with a few of
# those it loses some, and a thing that's parked in the car suddenly stands in its way: the car stops dead or shakes. What's parked in a
# car never bumps into it here.

var car: RigidBody3D
var _cargo: Node

func _ready() -> void:
	process_physics_priority = 50        # after the game has done its counting
	for c in car.get_children():
		if c is VehicleCargo:
			_cargo = c

func _physics_process(_dt: float) -> void:
	if not is_instance_valid(_cargo):
		return
	var on: Dictionary = _cargo.get("riding")
	if on.size() < 2:
		return
	for b: Variant in on:
		if is_instance_valid(b) and (b as RigidBody3D).freeze and not car in (b as RigidBody3D).get_collision_exceptions():
			(b as RigidBody3D).add_collision_exception_with(car)

# One shape instead of 24, round everything it had.
static func simpler(b: RigidBody3D) -> void:
	if not is_instance_valid(b) or b.has_meta(&"glovebox_simple"):
		return
	b.set_meta(&"glovebox_simple", true)
	var pts := PackedVector3Array()
	var old: Array[CollisionShape3D] = []
	for c in b.get_children():
		var s := c as CollisionShape3D
		if s == null or s.shape == null:
			continue
		old.append(s)
		var m := s.shape.get_debug_mesh()
		for i in m.get_surface_count() if m else 0:
			for v: Vector3 in m.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				pts.append(s.transform * v)
	if old.size() < 6 or pts.size() < 8:
		return
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	var one := CollisionShape3D.new()
	one.name = "Whole"
	one.shape = hull
	b.add_child(one)
	for s in old:
		s.queue_free()
