extends Node
# What's stuck in a car or parked in it is held in place and can't give way. If it ever bumps into the car, for example because the trunk
# lid comes down on it, the car is shot away at the speed of a plane. Normally the game lets the two pass through each other, but that
# doesn't happen for a thing that's stuck to another thing in the trunk, like an amplifier on a box, and it gets lost now and then.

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
		var car := _car(b)
		if car and not car in b.get_collision_exceptions():
			b.add_collision_exception_with(car)
			if not _said:
				_said = true
				var g := get_node_or_null(^"/root/Glovebox")
				if g:
					g.call("say", "Kept %s from pushing %s away." % [b.name, (car as Node).name])

# The car it's in, also when it's stuck to something that's in a car: an amplifier on a box in the trunk.
func _car(b: Node) -> Vehicle:
	var on: Variant = b
	for i in 6:
		var next: Variant = null
		for m: StringName in [&"attached_to", &"parked_in"]:
			if (on as Node).has_meta(m):
				next = (on as Node).get_meta(m)
				break
		if not is_instance_valid(next) or not next is Node:
			break
		if next is Vehicle:
			return next
		on = next
	if not is_same(on, b):       # what it's stuck to lies loose in a car
		for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
			if c is Vehicle and (c.get("_in_cargo") as Dictionary).has((on as Node).get_instance_id()):
				return c
	return null
