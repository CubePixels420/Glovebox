extends RefCounted
# Whether the hands can sit on a gun that's carried loosely.

const REACH := 1.45       # metres from the shoulders; past that it's held like any other thing
const NEAR := 0.8         # a gun you pick up comes this close, so the arms don't have to stretch

static var _last := 0     # the gun that was brought close; after that the distance is yours

static func can(gun: Node, b: RigidBody3D) -> bool:
	var who := gun.get("player") as Node3D
	var cam := gun.get_viewport().get_camera_3d()
	if who == null or not is_instance_valid(who) or cam == null:
		return false
	var it: Node = gun.call("_interactor")
	if _last != b.get_instance_id() and "_hold_distance" in it:
		_last = b.get_instance_id()
		it.set("_hold_distance", minf(float(it.get("_hold_distance")), NEAR))
	# Turned right round, the wrists would have to break.
	return b.global_basis.z.normalized().dot(cam.global_basis.z) > -0.2 and b.global_position.distance_to(who.call("eye_position") - Vector3.UP * 0.2) < REACH
