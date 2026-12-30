extends Node
# What's stuck in a car or parked in it is held in place and can't give way. If it ever bumps into the car, for example because the trunk
# lid comes down on it, the car is shot away at the speed of a plane. Normally the game lets the two pass through each other, but that
# gets lost sometimes (another player had the thing in his hands before, or it was moved between two cars). Here it's put back at once.

const LOOK := 0.5
var _t := 0.0
var _all: Array = []         # [thing, its Attachable]
var _said := false

func _ready() -> void:
	process_physics_priority = -50

func _physics_process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = LOOK
		_all.clear()
		for a: Node in get_tree().get_nodes_in_group(&"tld_attachable"):
			if a.get("sits") == true and a.get_parent() is RigidBody3D:
				_all.append([a.get_parent(), a])
	for q: Array in _all:
		if not is_instance_valid(q[0]) or not is_instance_valid(q[1]):
			continue
		var b: RigidBody3D = q[0]
		if not b.freeze:
			continue
		var car: Variant = null
		if q[1].attached:
			car = q[1].call("_bottom")
		elif b.has_meta(&"parked_in"):
			car = b.get_meta(&"parked_in")
		if is_instance_valid(car) and car is Vehicle and not car in b.get_collision_exceptions():
			b.add_collision_exception_with(car)
			if not _said:
				_said = true
				var g := get_node_or_null(^"/root/Glovebox")
				if g:
					g.call("say", "Kept %s from pushing %s away." % [b.name, (car as Node).name])
