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
		if car is RigidBody3D and car.get("_remote") != true and not car.freeze and not car.sleeping:
			_unload(car)
			continue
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

const LIGHT := 60.0      # kilos: what counts as cargo
const MANY := 4          # so many of them touching the car before this looks at it
const LET := 6.0         # seconds

# A car packed full of things: they squeeze each other through its floor and walls, and from there they lift the whole car or shoot it
# into the air. What has got under the floor or stuck in the body lets go of the car for a while, and cargo can't throw it upwards.
func _unload(car: RigidBody3D) -> void:
	if not car.contact_monitor:
		return
	var on := car.get_colliding_bodies()
	if on.size() < MANY:
		return
	var cargo := on.filter(func(b: Node) -> bool: return b is RigidBody3D and not b.is_in_group(&"vehicle") and (b as RigidBody3D).mass < LIGHT)
	if cargo.size() < MANY:
		return
	var box: AABB = car.get("_body_box")
	var back := car.global_transform.affine_inverse()
	for b: RigidBody3D in cargo:
		var at := back * b.global_position
		if at.y < box.position.y + 0.35 or b.linear_velocity.distance_to(car.linear_velocity) > 9.0:
			if not b in car.get_collision_exceptions():
				car.add_collision_exception_with(b)
				freed.append([car, b, LET])
	var up := car.linear_velocity.y
	if up > 1.0 and not (car.get("wheels") as Array).any(func(w: Node) -> bool: return w.get("mounted") and w.get("contact")):
		car.linear_velocity.y = 0.0
		car.angular_velocity *= 0.5
		glovebox.once("cargo%d" % car.get_instance_id(), "Held down %s: %d things in it were pushing it up." % [car.name, cargo.size()])
