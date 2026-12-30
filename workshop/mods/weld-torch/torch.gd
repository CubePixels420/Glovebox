extends RigidBody3D
# The propane torch. First click: the thing. Then you see it where it would go. Second click: weld it there.

const DIR := "res://glovebox/mods/weld-torch/"
const REACH := 4.0
const TIP := Vector3(0.1113, 0.2452, 0.0)
const NOZZLE := Vector3(0.883, 0.469, 0.0)
const BURN := 0.7            # seconds a weld takes
const TURN := PI / 12.0
const IN_HAND := Vector3(-12, 78, 0)

static var _model: Node3D
static var _tried := false

var thing: RigidBody3D = null
var turned := Basis()        # how you turned it, as it stands on what's under it
var _turning := false
var spot := {}               # where it would go now
var _burn := -1.0
var _do := {}                # what the flame is working on
var _look: Node3D
var _ghost: Node3D
var _ghost_ok: StandardMaterial3D
var _flame: Node3D
var _light: OmniLight3D
var _snd: AudioStreamPlayer3D
var _spk: GPUParticles3D
var _sign: Label3D

static func model() -> Node3D:
	if not _tried:
		_tried = true
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "torch.glb"), "", st) == OK:
			_model = doc.generate_scene(st) as Node3D
	return _model

func _init() -> void:
	name = "WeldTorch"
	mass = 1.2
	var c := Carryable.new()
	c.name = "Carryable"
	c.mode = Carryable.Mode.FIXED      # always in your hand, never dangling in front of you
	c.screen_point = Vector2(0.72, 0.86)
	c.depth = 0.5
	c.use_rotation = true
	c.rotation_degrees = IN_HAND
	add_child(c)
	for s: Array in [[Vector3(0.075, 0.2, 0.075), Vector3(0, 0.1, 0)], [Vector3(0.13, 0.05, 0.03), Vector3(0.05, 0.225, 0)]]:
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = s[0]
		cs.shape = b
		cs.position = s[1]
		add_child(cs)

func _ready() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	if has_node(^"Model") or not model():
		return
	_look = _model.duplicate() as Node3D
	_look.name = "Model"
	add_child(_look)
	for v: MeshInstance3D in _look.find_children("*", "MeshInstance3D", true, false):
		v.visibility_range_end = 30.0
		v.set_meta(&"tld_no_wear", true)

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: welding torch"

func _mod() -> Node:
	return get_node_or_null(^"/root/Glovebox/weld-torch")

func holder() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			var it := p.get_node_or_null(^"Interactor")
			if it and is_same(it.get("held"), self):
				return p as Node3D
	return null

# ---------- buttons ----------

func _input(event: InputEvent) -> void:
	if not is_inside_tree() or not Core.mouse_should_be_captured() or holder() == null:
		return
	if event is InputEventMouseMotion:
		if _turning:
			get_viewport().set_input_as_handled()
			_turn(Core.mouse_look((event as InputEventMouseMotion).screen_relative), Input.is_action_pressed(&"move_held"))
	elif event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		match b.button_index:
			MOUSE_BUTTON_LEFT:
				get_viewport().set_input_as_handled()
				if b.pressed:
					click(b.shift_pressed or Input.is_key_pressed(KEY_SHIFT))
			MOUSE_BUTTON_RIGHT:
				if not _turning:
					get_viewport().set_input_as_handled()
					if b.pressed:
						right()
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if is_instance_valid(thing):
					get_viewport().set_input_as_handled()
					if b.pressed:
						turned = Basis(Vector3.UP, TURN if b.button_index == MOUSE_BUTTON_WHEEL_UP else -TURN) * turned

# Turning works like with everything else in the game: hold the rotate button and move the mouse, and with the move button
# down as well it rolls. It turns the thing you're about to weld, or the torch itself when you haven't picked a thing yet.
func _turn(look: Vector2, roll: bool) -> void:
	var who := holder()
	if who == null:
		return
	var tip := Basis(Vector3.RIGHT, look.y)
	var by := Basis(Basis(Vector3.RIGHT, float(who.get("pitch"))) * Vector3.FORWARD, look.x) * tip if roll else Basis(Vector3.UP, look.x) * tip
	if is_instance_valid(thing):
		if spot.is_empty():
			return
		var eyes: Basis = who.call("facing_basis_physics")
		var on: Basis = _mod().call("ground", spot.at, spot.normal, who)
		turned = (on.inverse() * eyes * by * eyes.inverse() * on * turned).orthonormalized()
	else:
		var c := get_node(^"Carryable") as Carryable
		var e := (by * Basis.from_euler(c.rotation_degrees * PI / 180.0)).orthonormalized().get_euler()
		c.rotation_degrees = e * 180.0 / PI

var _locked: Node = null
func _hold_look(who: Node, on: bool) -> void:
	_turning = on
	if on and _locked == null:
		_locked = who
		who.set_meta(&"look_hold", true)
	elif not on and _locked != null:
		if is_instance_valid(_locked):
			_locked.remove_meta(&"look_hold")
		_locked = null

func _exit_tree() -> void:
	_hold_look(null, false)

func click(keep: bool) -> void:
	if _burn >= 0.0 or _mod() == null:
		return
	if not is_instance_valid(thing):
		var t := _thing_at()
		if t:
			thing = t
			turned = Basis()
			_make_ghost()
		else:
			_toast("Look at a loose thing first.")
		return
	_spot(keep)
	if spot.is_empty():
		_toast("There's nothing to weld it to.")
		return
	_do = { a = thing, on = spot.on, place = (spot.on as Node3D).global_transform.orthonormalized().affine_inverse() * (spot.xf as Transform3D), at = (spot.on as Node3D).to_local(spot.at) }
	_burn = 0.0
	thing = null
	_no_ghost()

func right() -> void:
	if _burn >= 0.0:
		return
	if is_instance_valid(thing):
		thing = null
		_no_ghost()
		return
	var t := _thing_at(true)
	if t and t.has_meta(&"glovebox_welded"):
		_do = { cut = t, on = t, at = Vector3.ZERO }
		_burn = 0.0
	else:
		_toast("That isn't welded.")

func _toast(s: String) -> void:
	get_node(^"/root/Core").call("toast", s)

# The loose thing you look at.
func _thing_at(welded := false) -> RigidBody3D:
	var who := holder()
	if who == null:
		return null
	var ray: Array = who.call("aim_ray")
	var skip: Array[RID] = [get_rid(), (who as CollisionObject3D).get_rid()]
	for i in 3:
		var q := PhysicsRayQueryParameters3D.create(ray[0], (ray[0] as Vector3) + (ray[1] as Vector3).normalized() * REACH, Layers.WORLD | Layers.VEHICLES | Layers.PROPS | Layers.INTERACT | Layers.VEHICLE_CARGO, skip)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			return null
		var n := hit.collider as Node
		while n and not n is RigidBody3D:
			n = n.get_parent()
		if n and bool(_mod().call("thing_ok", n)) and n != self and (not welded or n.has_meta(&"glovebox_welded")):
			return n as RigidBody3D
		if not n or not n.is_in_group(&"vehicle"):
			return null
		skip.append(hit.rid)     # things in a car lie behind its own shape
	return null

# ---------- where it would go ----------

func _spot(keep: bool) -> void:
	spot = {}
	var who := holder()
	if who == null or not is_instance_valid(thing) or not thing.is_inside_tree():
		return
	var skip: Array[RID] = [get_rid(), thing.get_rid()]
	var s: Dictionary = _mod().call("surface", who, REACH, skip)
	if s.is_empty() or s.on == null:
		return
	var sc := get_tree().current_scene
	if not bool(_mod().call("may", str(sc.get_path_to(thing)), str(sc.get_path_to(s.on)))) :
		return
	spot = { on = s.on, at = s.at, normal = s.normal, xf = thing.global_transform.orthonormalized() if keep else _mod().call("stand", thing, s.at, s.normal, who, turned) }

func _process(dt: float) -> void:
	var who := holder()
	_hold_look(who, who != null and _burn < 0.0 and Core.mouse_should_be_captured() and Input.is_action_pressed(&"rotate_held"))
	if who == null:
		if thing or _burn >= 0.0:
			thing = null
			_burn = -1.0
			_no_ghost()
			_fire(false)
		if _sign:
			_sign.visible = false
		return
	if thing and not is_instance_valid(thing):
		thing = null
		_no_ghost()
	if _burn >= 0.0:
		_burn += dt
		var on: Variant = _do.get("on")
		if not is_instance_valid(on):
			_burn = -1.0
			_fire(false)
			return
		_fire(true, (on as Node3D).to_global(_do.at))
		if _burn >= BURN:
			_burn = -1.0
			_fire(false)
			if _do.has("cut"):
				_mod().call("cut", _do.cut)
			elif is_instance_valid(_do.a):
				_mod().call("weld", _do.a, on, _do.place)
			_do = {}
		return
	if thing:
		_spot(Input.is_key_pressed(KEY_SHIFT))
		if _ghost:
			_ghost.visible = not spot.is_empty()
			if _ghost.visible:
				_ghost.global_transform = spot.xf
		_say_at(spot.get("at", Vector3.INF), "Left click: weld it here\nHold middle mouse: turn it   Shift: leave it where it is")
	else:
		var t := _thing_at()
		_say_at(t.global_position if t else Vector3.INF, "" if t == null else "Left click: weld this to something" + ("\nRight click: cut it loose" if t.has_meta(&"glovebox_welded") else ""))

func _make_ghost() -> void:
	_no_ghost()
	if _ghost_ok == null:
		_ghost_ok = StandardMaterial3D.new()
		_ghost_ok.albedo_color = Color(0.35, 0.8, 1.0, 0.45)
		_ghost_ok.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_ok.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost = Node3D.new()
	_ghost.top_level = true
	_ghost.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_ghost)
	var inv := thing.global_transform.orthonormalized().affine_inverse()
	var n := 0
	for m: MeshInstance3D in thing.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or not m.is_visible_in_tree() or n >= 40:
			continue
		n += 1
		var g := MeshInstance3D.new()
		g.mesh = m.mesh
		g.material_override = _ghost_ok
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.set_meta(&"tld_no_wear", true)
		_ghost.add_child(g)
		g.transform = inv * m.global_transform

func _no_ghost() -> void:
	if _ghost:
		_ghost.queue_free()
		_ghost = null

func _say_at(at: Vector3, text: String) -> void:
	if _sign == null:
		_sign = Label3D.new()
		_sign.top_level = true
		_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sign.no_depth_test = true
		_sign.fixed_size = true
		_sign.pixel_size = 0.0011
		_sign.font_size = 26
		_sign.outline_size = 8
		_sign.modulate = Color(1.0, 0.85, 0.45)
		add_child(_sign)
	_sign.visible = at.is_finite() and text != ""
	if _sign.visible:
		_sign.text = text
		_sign.global_position = at

# ---------- flame ----------

func _fire(on: bool, at := Vector3.ZERO) -> void:
	if on and _flame == null:
		_flame = Node3D.new()
		_flame.position = TIP
		_flame.basis = Basis(Quaternion(Vector3.UP, NOZZLE.normalized()))
		add_child(_flame)
		for f: Array in [[0.013, 0.10, Color(0.25, 0.5, 1.0, 0.5)], [0.006, 0.05, Color(0.75, 0.92, 1.0, 0.95)]]:
			var c := CylinderMesh.new()
			c.top_radius = 0.0005
			c.bottom_radius = f[0]
			c.height = f[1]
			c.radial_segments = 10
			c.rings = 1
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.albedo_color = f[2]
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			c.material = m
			var v := MeshInstance3D.new()
			v.mesh = c
			v.position.y = float(f[1]) * 0.5
			v.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_flame.add_child(v)
		_light = OmniLight3D.new()
		_light.light_color = Color(0.6, 0.8, 1.0)
		_light.omni_range = 4.0
		_light.shadow_enabled = false
		_light.top_level = true
		add_child(_light)
		_spk = _mod().call("make_sparks")
		_spk.top_level = true
		add_child(_spk)
		_snd = AudioStreamPlayer3D.new()
		_snd.unit_size = 3.0
		_snd.stream = _mod().call("sound", "flame.wav", true)
		add_child(_snd)
	if _flame == null:
		return
	_flame.visible = on
	_light.visible = on
	if on:
		_flame.scale = Vector3(1, randf_range(0.85, 1.15), 1)
		_light.light_energy = randf_range(1.2, 2.6)
		_light.global_position = at + (global_position - at).normalized() * 0.15
		_spk.global_position = at
	_spk.emitting = on
	if on and not _snd.playing and _snd.stream:
		_snd.play()
	elif not on and _snd.playing:
		_snd.stop()
