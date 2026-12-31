extends RigidBody3D
# The pair in your hands. A click cuffs whoever you look at.

const Look := preload("look.gd")

func _enter_tree() -> void:
	if has_node(^"Carryable"):
		return
	mass = 0.35
	process_priority = 1000          # after the game has put it in your hand
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	angular_damp = 2.0
	# The save only makes a thing again when it has this.
	var st := SaveTransform.new()
	add_child(st)
	st.owner = self
	var c := Carryable.new()
	c.name = "Carryable"
	c.mode = Carryable.Mode.FIXED
	c.screen_point = Vector2(0.68, 0.70)
	c.depth = 0.48
	c.use_rotation = true
	c.rotation_degrees = Vector3(-8, 28, 82)
	add_child(c)
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.21, 0.085, 0.016)
	cs.shape = b
	add_child(cs)
	add_child(Look.loose())

func get_interact_text() -> String:
	return "Pick up: handcuffs"

func net_spawned(_d: Dictionary) -> void:
	pass

func is_cuffs() -> bool:
	return true

# One ring in his right hand, the other hangs from it. The left hand is free.
func _process(_dt: float) -> void:
	var m := _mod()
	if m == null or not bool(m.call("holds", self)):
		return
	var who: Node3D = m.call("me")
	if who.has_method("carry_basis"):
		var b: Basis = who.call("carry_basis")
		var top := to_global(Vector3(0.066, 0, 0))
		_hand(who, top + b.x * 0.030 + b.z * 0.060 - b.y * 0.022, (-b.z * 0.86 + b.y * 0.42 - b.x * 0.1).normalized(), (-b.x * 0.93 + b.y * 0.3).normalized())

func _hand(who: Node3D, wrist: Vector3, fingers: Vector3, palm: Vector3) -> void:
	var grab := get_tree().current_scene.get_node_or_null(^"Grab")
	var si := who.find_children("*", "CharacterStandIn", true, false)
	var hands: Array = si[0].get("hands") if not si.is_empty() else []
	var had: Variant = who.get_meta(&"hold_hands") if who.has_meta(&"hold_hands") else null
	var pts: Array = (had as Array).duplicate() if had is Array and had.size() == 2 else [null, null]
	var at := to_local(wrist)
	(who.get("hand_anchor") as Array)[1] = self
	(who.get("hand_local") as Array)[1] = at
	pts[1] = [self, at]
	if hands.size() > 1 and is_instance_valid(hands[1]):
		(hands[1] as Node3D).global_position = wrist
	who.set_meta(&"right_busy", true)
	who.set_meta(&"hold_hands", pts)
	var grip := grab.get_node_or_null(^"Grip") if grab else null
	if grip:
		grip.set("hands", 1)
		grip.set("poses", { r = [fingers, palm, [1.2, 1.35, 1.0], [1.05, 1.25, 0.95], 0.5] })
		grip.set("poses_frame", Engine.get_process_frames())

func _mod() -> Node:
	return get_node_or_null(^"/root/Glovebox/handcuffs")

func _input(e: InputEvent) -> void:
	if not (e.is_action(&"tld_hand") or e.is_action(&"throw")) or not Core.mouse_should_be_captured():
		return
	var m := _mod()
	if m == null or not bool(m.call("holds", self)):
		return
	get_viewport().set_input_as_handled()
	if e.is_pressed() and not e.is_echo():
		m.call("click")
