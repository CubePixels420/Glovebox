extends Node
# Spawns the spoilers, gives every car a place for one, and lets the game's spray cans paint them.

const Place := preload("place.gd")
const PART := "res://addons/tld_items/car01_part.tscn"
const FAST := 0.45           # how much of the can's colour goes on in a second
const REACH := 2.6

var glovebox: Node
var _can: Node               # the game's spray paint script
var _on: Node                # what's being painted
var _car: Node               # the car that's kept from being painted behind it
var _t := 0.0
var _find := 0.0

func _ready() -> void:
	process_physics_priority = -20
	for i in Place.KINDS.size():
		var k: String = Place.KINDS[i]
		glovebox.add_item("Spoiler, " + k.to_lower().replace("gt", "GT"), func() -> Dictionary: return { scene = PART, data = Place.data(k) },
				["A small one along the edge.", "Kicks up at the back.", "On two legs, with end plates.", "Two wings on top of each other."][i] + " Fits the back of every car. Paint it with a spray paint can.", "Vehicle parts")
		glovebox.items[-1]["picture"] = Place.DIR + k.to_lower().replace(" ", "-") + ".png"
		glovebox.items[-1]["found"] = { chance = 0.35 }

func car_added(car: Node) -> void:
	if str(car.get("vclass")) in ["bike", "trailer"] or car.has_method("tail_dead"):       # the plane has wings enough
		return
	Place.put_on(car)

# ---------- paint ----------

func _physics_process(dt: float) -> void:
	_find -= dt
	if not is_instance_valid(_can):
		if _find > 0.0:
			return
		_find = 2.0
		_can = null
		var scene := get_tree().current_scene
		for n in scene.get_children() if scene else []:
			if n.get_script() and str((n.get_script() as Script).resource_path).ends_with("tld_spray_paint.gd"):
				_can = n
		return
	var can: Node = _can.call("_held")
	var to: Node = _aimed() if can else null
	_guard(to.vehicle if to is VehicleMount else null)
	var fires := to != null and float(_can.get("_valve")) > 0.1 and float(_can.call("left", can)) > 0.0
	if _on != null and (to != _on or not fires):
		if is_instance_valid(_on):
			_tell(true)
		_on = null
	if to and not fires:
		_say.call_deferred()
	if not fires:
		return
	_on = to
	var was: Color = to.part_color
	var now := (Place.BARE if was == Color.WHITE else was).lerp(can.get_meta(&"paint_color"), clampf(FAST * dt * float(_can.get("_valve")) * 2.0, 0.0, 1.0))
	_dye(to, now)
	_t -= dt
	if _t <= 0.0:
		_t = 0.2
		_tell(false)

func _say() -> void:
	if is_instance_valid(_can):
		_can.set("_prompt", (_can.get("Controls") as GDScript).call("hint", "Hold {tld_hand}  Paint: spoiler"))

# The can would paint the trunk under it as well. This tells the game that what's in view is a piece without paint of its own.
func _guard(car: Node) -> void:
	if car == _car:
		return
	if is_instance_valid(_car) and _car.get("_cond") is Dictionary:
		(_car.get("_cond") as Dictionary).erase("GloveboxSpoiler")
	_car = car
	if car and car.get("_cond") is Dictionary:
		(car.get("_cond") as Dictionary)["GloveboxSpoiler"] = []

# The spoiler in front of you: on a car, or lying about.
func _aimed() -> Node:
	var ray: Array = _can.call("_ray")
	var from: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	var best: Node = null
	var near := REACH
	for c: Node3D in get_tree().get_nodes_in_group(&"vehicle"):
		if c.global_position.distance_squared_to(from) > 150.0:
			continue
		var m := c.get_node_or_null(^"GloveboxSpoiler")
		if m == null or not m.mounted:
			continue
		var inv := c.global_transform.affine_inverse()
		var t: float = m.ray_mesh(inv * from, inv.basis * dir)
		if t >= 0.0 and t < near:
			near = t
			best = m
	if best:
		return best
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * REACH, Layers.PROPS | Layers.WORLD | Layers.VEHICLES)
	var held: Variant = _can.call("_held")
	q.exclude = [held.get_rid()] if held is CollisionObject3D else []
	var hit := (_can.get("player") as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
	return hit.collider if not hit.is_empty() and hit.collider is VehiclePart and hit.collider.part_type == Place.TYPE else null

func _dye(n: Node, c: Color) -> void:
	c.a = 1.0
	if c == Color.WHITE:
		c.b = 0.996              # pure white means it was never painted
	n.set("part_color", c)
	if n is VehiclePart:
		(n.get("data") as Dictionary)["color"] = c
		Place.tint(n.get("_model"), c)

func _tell(done: bool) -> void:
	var net := get_node_or_null(^"/root/Net")
	var c: Color = _on.part_color
	if net and bool(net.call("is_online")):
		_painted.rpc(str(get_tree().current_scene.get_path_to(_on)), c, done)
	if done:
		_keep(_on)

@rpc("any_peer", "call_remote", "reliable")
func _painted(path: String, c: Color, done: bool) -> void:
	var n := get_tree().current_scene.get_node_or_null(NodePath(path)) if get_tree().current_scene else null
	if n == null or str(n.get("part_type")) != Place.TYPE:
		return
	_dye(n, c)
	if done:
		_keep(n)

# Whoever the car belongs to writes it down, so people who join later see it too.
func _keep(n: Node) -> void:
	if n is VehicleMount and n.mounted and n.vehicle.get("_remote") != true:
		n.vehicle.call("_change_mount", (n.vehicle.get("mounts") as Array).find(n), true, n.part_color, n.look_src)
