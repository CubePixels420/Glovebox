extends RigidBody3D
# What the grenade, the rocket and the launcher have in common: their look, and whose hands they're in.

const DIR := "res://glovebox/mods/explosives/"
static var _models := {}

static func model(what: String) -> Node3D:
	if not _models.has(what):
		_models[what] = null
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + what + ".glb"), "", st) == OK:
			_models[what] = doc.generate_scene(st)
	return (_models[what] as Node3D).duplicate() as Node3D if _models[what] else null

func shape(s: Shape3D, at := Vector3.ZERO, turn := Vector3.ZERO) -> void:
	var c := CollisionShape3D.new()
	c.shape = s
	c.position = at
	c.rotation = turn
	add_child(c)

func looks(what: String, far := 60.0) -> Node3D:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	var had := get_node_or_null(^"Model") as Node3D
	if had:
		return had
	var m := model(what)
	if m == null:
		return null
	m.name = "Model"
	add_child(m)
	for v: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		v.visibility_range_end = far
		v.set_meta(&"tld_no_wear", true)
	return m

func _enter_tree() -> void:
	add_to_group(&"glovebox_explosive")

func mod() -> Node:
	return get_node_or_null(^"/root/Glovebox/explosives")

# The player of this game, when it's in his hands.
func holder() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			var it := p.get_node_or_null(^"Interactor")
			if it and is_same(it.get("held"), self):
				return p as Node3D
	return null

static func car_of(who: Node) -> Node3D:
	var s: Variant = who.get("seat") if who else null
	var v: Variant = s.get("vehicle") if is_instance_valid(s) else null
	return v as Node3D if is_instance_valid(v) else null

static func bodies(car: Node3D) -> Array:
	var out := []
	for b: Variant in [car, car.get("ghost"), car.get("cargo")] if car else []:
		if is_instance_valid(b) and b is PhysicsBody3D:
			out.append(b)
	return out

# Puts the player's hands on it. For each hand: [wrist, where the fingers point, where the palm looks, curl of the first finger, of the
# others, thumb]. While he drives the left one stays on the wheel.
func hands_on(who: Node3D, poses: Dictionary) -> void:
	var grab := get_tree().current_scene.get_node_or_null(^"Grab")
	var car := car_of(who)
	if grab != null and grab.has_method("left_busy") and bool(grab.call("left_busy")) or car != null and car.has_method("driver") and is_same(car.call("driver"), who):
		poses.erase("l")
	var si := who.find_children("*", "CharacterStandIn", true, false)
	var hands: Array = si[0].get("hands") if not si.is_empty() else []
	var anchors: Array = who.get("hand_anchor")
	var locals: Array = who.get("hand_local")
	var was: Variant = who.get_meta(&"hold_hands") if who.has_meta(&"hold_hands") else null
	var pts: Array = (was as Array).duplicate() if was is Array and was.size() == 2 else [null, null]
	for i in 2:
		var s := "r" if i == 1 else "l"
		if not poses.has(s):
			continue
		var p: Vector3 = poses[s][0]
		anchors[i] = self
		locals[i] = to_local(p)
		pts[i] = [self, locals[i]]
		if i < hands.size() and is_instance_valid(hands[i]):
			(hands[i] as Node3D).global_position = p
		poses[s] = (poses[s] as Array).slice(1)
	who.set_meta(&"right_busy", true)
	who.set_meta(&"hold_hands", pts)
	var gp := grab.get_node_or_null(^"Grip") if grab else null
	if gp:
		gp.set("hands", poses.size())
		gp.set("poses", poses)
		gp.set("poses_frame", Engine.get_process_frames())

static var _hinted := {}
func hint(id: String, text: String) -> void:
	if not _hinted.has(id):
		_hinted[id] = true
		Core.toast(text)

func net_spawned(_d: Dictionary) -> void:
	pass
