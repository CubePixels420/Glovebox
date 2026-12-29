extends Node3D
# The holder by the door, and the fire extinguisher that comes with the RV.

const Ext := preload("extinguisher.gd")

var car: RigidBody3D
var vehicle: Node:           # what the player ends up aiming at
	get: return self
var given := false           # this RV has had its extinguisher
var _t := 1.2

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")
	add_to_group(&"saveable")

func _ready() -> void:
	position = car.at(0.62, -0.0055, 0.933)

func save_data() -> Dictionary:
	return { given = given }

func load_data(d: Dictionary) -> void:
	given = bool(d.get("given", false))

func _mine() -> bool:
	var net := get_node_or_null(^"/root/Net")
	return net == null or not net.call("is_online") or net.call("is_server")

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.25
	if not given and _mine():
		given = true
		_give()
	# Let go of near the holder it goes back in.
	for e: Node in get_tree().get_nodes_in_group(Ext.GROUP):
		if not e.hanging() and (e as Node3D).global_position.distance_squared_to(global_position) < 0.07 and not e.has_meta(&"carried_by") and not e.has_meta(&"held_by_other") and e._holder() == null and _owns(e) and empty():
			e.hang(car, global_position)

func _owns(e: Node) -> bool:
	var ent := e.get_node_or_null(^"NetEntity")
	return ent == null or not ent.has_method("is_local_owner") or ent.call("is_local_owner") or not get_node(^"/root/Net").call("is_online")

func empty() -> bool:
	for e: Node in get_tree().get_nodes_in_group(Ext.GROUP):
		if e.hanging() and (e as Node3D).global_position.distance_squared_to(global_position) < 0.02:
			return false
	return true

func _give() -> void:
	var scene := get_tree().current_scene
	if scene == null or not scene.is_ancestor_of(car):
		return
	var xf := Transform3D(car.global_basis.orthonormalized(), global_position)
	var net := get_node_or_null(^"/root/Net")
	var e: Node
	if net and net.call("is_online"):
		e = net.call("spawn", Ext.SCENE, xf, 1, {})
	else:
		e = (load(Ext.SCENE) as PackedScene).instantiate()
		scene.add_child(e, true)
		e.name = str(e.name).validate_node_name()
		(e as Node3D).global_transform = xf
	if e:
		e.add_to_group(&"alapok_spawned")
		# The others need a moment to have it before it can be hung up for them.
		await get_tree().create_timer(0.4).timeout
		if is_instance_valid(e) and is_inside_tree():
			e.hang(car, global_position)

# ---- hanging it back by hand

func _in_hand() -> Node:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		var it := p.get_node_or_null(^"Interactor")
		var h: Variant = it.get("held") if it and p.get("remote") != true else null
		if is_instance_valid(h) and (h as Node).is_in_group(Ext.GROUP):
			return h
	return null

func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	var to := global_position + car.global_basis.y * 0.15 - from
	var along := to.dot(dir)
	if along < 0.0 or along > minf(most + 0.2, 2.2) or (to - dir * along).length() > 0.22 or _in_hand() == null or not empty():
		return INF
	return along

func can_interact(_by: Node) -> bool:
	return true

func get_interact_text() -> String:
	return "Hang up the fire extinguisher"

func use_press(by: Node) -> void:
	held_press(by)

func held_press(by: Node) -> bool:
	var e := _in_hand()
	if e == null:
		return false
	by.get_node(^"Interactor").call("drop")
	e.hang(car, global_position)
	return true

func use_release(_by: Node, _tap: bool) -> void:
	pass
