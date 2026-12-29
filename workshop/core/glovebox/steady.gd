extends Node
# Another player's car is only a picture of theirs, pulled along to where they say it is. If it gets caught on something here
# (a loose part, an item, a wall), it can bounce and spin on this screen while it drives normally on theirs.
# When that happens this puts it back, lets it pass through whatever it was caught on for a while, and writes that down in log.txt.

const TURN := 0.4       # radians away from what the owner says
const LIFT := 0.5       # metres above or below it
const WAIT := 0.07      # seconds before it counts
const PASS := 30.0      # seconds without touching what it was caught on

var glovebox: Node
var off := {}
var freed: Array = []

func _physics_process(dt: float) -> void:
	for f: Array in freed.duplicate():
		f[2] -= dt
		if f[2] <= 0.0 or not is_instance_valid(f[0]) or not is_instance_valid(f[1]):
			if is_instance_valid(f[0]) and is_instance_valid(f[1]):
				(f[0] as PhysicsBody3D).remove_collision_exception_with(f[1])
			freed.erase(f)
	for car in get_tree().get_nodes_in_group(&"vehicle"):
		if not car is RigidBody3D or car.get("_remote") != true or (car as RigidBody3D).freeze:
			continue
		var net := car.get_node_or_null(^"NetEntity")
		if net == null or net.get("_has_net") != true:
			continue
		_check(car, net, dt)

func _check(car: RigidBody3D, net: Node, dt: float) -> void:
	var id := car.get_instance_id()
	var spin: Vector3 = net.get("_net_av")
	var turn := car.global_basis.get_rotation_quaternion().angle_to(net.get("_net_rot"))
	var lift := absf(car.global_position.y - (net.get("_net_pos") as Vector3).y - (net.get("_net_lv") as Vector3).y * 0.1)
	var speed := (net.get("_net_lv") as Vector3).length()
	if turn < TURN + spin.length() * 0.3 and lift < LIFT + speed * 0.04:
		off.erase(id)
		return
	off[id] = float(off.get(id, 0.0)) + dt
	if off[id] < WAIT:
		return
	off.erase(id)
	var on := []
	for b in car.get_colliding_bodies():
		on.append(str(b.name))
		if b is PhysicsBody3D and not (b is StaticBody3D and not b is AnimatableBody3D) and not b in car.get_collision_exceptions():
			car.add_collision_exception_with(b)
			freed.append([car, b, PASS])
	car.global_transform = Transform3D(Basis(net.get("_net_rot")), net.get("_net_pos"))
	car.linear_velocity = net.get("_net_lv")
	car.angular_velocity = spin
	car.reset_physics_interpolation()
	glovebox.once("steady%d%s" % [id, on], "Steadied %s (another player's car): %.0f degrees and %.1f m off, touching %s, at %.0f km/h" % [car.name, rad_to_deg(turn), lift, on, speed * 3.6])
