extends "res://glovebox/mods/driver-bot/pilot.gd"
# The driver bot's head for the road, without the robot: it works out pedals and wheel for a farmer.

# How he drives, in place of the bot's panel and settings.
class Calm extends Node3D:
	var speed := 60.0        # km/h
	var wait := 0.0          # he drives past buildings
	var turns := 0
	var halted := false
	var touched := true
	func aim() -> float: return speed
	func eager() -> float: return 0.0
	func calls_in() -> bool: return false

var man: CharacterController
var halt := false            # stands on the brake
var stuck := false
var startled := 0.0         # seconds
var spun := false            # he has lost it: brakes until the car stands

func _ready() -> void:
	minds = false                # he makes way for nobody
	process_physics_priority = -10
	var c := Calm.new()
	box = c
	mod = c
	add_child(c)

func _process(_dt: float) -> void:
	pass

func say(_t: String) -> void:
	pass

func _physics_process(dt: float) -> void:
	intent.jump = false
	if not is_instance_valid(car) or not is_instance_valid(man) or car.freeze or car.get("_remote") == true or not is_same(car.call("driver"), man):
		intent.move = Vector2.ZERO
		going = false
		return
	# Just hit: like anybody he needs a moment before he steers against it. What the car does meanwhile is up to the game's physics.
	if startled > 0.0:
		startled -= dt
		_pedal = 0.0
		intent.move = Vector2(intent.move.x, 0.0)
		return
	if spun:
		going = false
		intent.move = Vector2(0, -1.0 if car.call("forward_speed") > 0.8 else 1.0 if car.call("forward_speed") < -0.8 else 0.0)
		if (car as RigidBody3D).linear_velocity.length() < 3.0:
			_hold()
		return
	if halt or stuck:
		going = false
		_stop()
		return
	if _crashed(dt):
		return
	if _lost != Vector3.INF:
		stuck = true
		return
	if not going and not _begin():
		_stop()
		return
	if _touching():
		_still = 0.0
		_stop()
		return
	_drive(dt)

# A car right against his bumper. The rays the bot looks with start inside it and see nothing.
func _touching() -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(1.5, 0.7, 1.5)
	q.shape = b
	q.transform = car.global_transform * Transform3D(Basis(), Vector3(0, _nose, -_front - 0.65))
	q.collision_mask = Layers.VEHICLES
	q.exclude = _not_these()
	return not car.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

func _not_these() -> Array[RID]:
	var out := super()
	if is_instance_valid(man):
		out.append(man.get_rid())
	# He brakes for cars, not for people. Standing in the road doesn't stop him.
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is CollisionObject3D and not out.has((p as CollisionObject3D).get_rid()):
			out.append((p as CollisionObject3D).get_rid())
	return out
