extends "item.gd"
# A tube on your shoulder. The rocket sticks out in front as long as it's in there.

const Fx := preload("fx.gd")
const MUZZLE := Vector3(0, 0, -0.553)
const HIP := Vector3(0.165, -0.115, -0.13)       # where it is from your eyes
const AIM := Vector3(0.0, -0.0965, -0.20)        # with the sights in front of them
const R_GRIP := Vector3(0, -0.085, -0.188)
const L_GRIP := Vector3(0, -0.062, -0.372)
const WRAP := [1.3, 1.4, 1.0]
const TRIGGER := [0.35, 0.95, 0.7]
const LOAD := 1.5                                # seconds
const REACH := 3.0

# Keeps whether there's one in it with the save.
class Memory extends Node:
	func _enter_tree() -> void:
		add_to_group(&"saveable")
	func save_data() -> Dictionary:
		return { loaded = get_parent().get("full") }
	func load_data(d: Dictionary) -> void:
		get_parent().call("take_state", d.get("loaded", false) == true)

var full := true
var fuse := -1.0         # a blast close by sets off the rocket in it
var _aim := 0.0
var _kick := 0.0
var _right := false
var _load_t := -1.0
var _wait := 0.0
var _round: Node3D

func _init() -> void:
	name = "Launcher"
	mass = 6.0
	process_priority = 1000          # after the game has put it somewhere and before the arms reach for it
	var c := Carryable.new()
	c.name = "Carryable"
	c.mode = Carryable.Mode.FIXED
	c.screen_point = Vector2(0.72, 0.80)
	c.depth = 0.4
	add_child(c)
	var a := CylinderShape3D.new()
	a.radius = 0.034
	a.height = 1.14
	shape(a, Vector3(0, 0, 0.02), Vector3(PI * 0.5, 0, 0))
	var b := BoxShape3D.new()
	b.size = Vector3(0.03, 0.11, 0.24)
	shape(b, Vector3(0, -0.075, -0.28))

func _ready() -> void:
	looks("launcher")
	if not has_node(^"Memory"):
		var m := Memory.new()
		m.name = "Memory"
		add_child(m)
	_show()

func setup(d: Dictionary) -> void:
	full = d.get("loaded", true) == true

func net_spawned(d: Dictionary) -> void:
	take_state(d.get("loaded", full) == true)

func get_interact_text() -> String:
	return "Pick up: rocket launcher" + ("" if full else " (empty)")

func take_state(yes: bool) -> void:
	var was := full
	full = yes
	fuse = -1.0
	if yes and not was and is_inside_tree():
		_load_t = 0.0
		Fx.play(self, "load.ogg", global_position, 6.0, 0.0, 0.85)
	_show()

func lit(secs: float) -> void:
	if full and (fuse < 0.0 or secs < fuse):
		fuse = secs

func _physics_process(dt: float) -> void:
	if fuse < 0.0 or mod() == null:
		return
	fuse -= dt
	if fuse <= 0.0 and full and mod().call("mine", self):
		fuse = -1.0
		var at := global_transform * (MUZZLE + Vector3(0, 0.05, 0.1))
		mod().call("loaded", self, false, null)
		mod().call("blast", 1, at, null)

func _show() -> void:
	if not is_inside_tree():
		return
	if _round == null and has_node(^"Model"):
		_round = model("rocket")
		if _round == null:
			return
		_round.name = "Round"
		get_node(^"Model").add_child(_round)
		for v: MeshInstance3D in _round.find_children("*", "MeshInstance3D", true, false):
			v.visibility_range_end = 60.0
			v.set_meta(&"tld_no_wear", true)
	if _round:
		_round.visible = full
		var k := smoothstep(0.35, 0.95, _load_t / LOAD) if _load_t >= 0.0 else 1.0
		_round.position = MUZZLE + Vector3(0, -0.05 * (1.0 - minf(k * 2.5, 1.0)), -0.004 - 0.33 * (1.0 - k))

func _input(event: InputEvent) -> void:
	if not is_inside_tree() or not Core.mouse_should_be_captured() or mod() == null or holder() == null:
		return
	if event.is_action(&"tld_hand"):
		get_viewport().set_input_as_handled()
		if event.is_pressed() and not event.is_echo():
			fire(holder())
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"tld_tab_hold", false) or event.is_action_pressed(&"rotate_held", false):
		get_viewport().set_input_as_handled()       # see _firm
	elif InputMap.has_action(&"tld_reload") and event.is_action_pressed(&"tld_reload", false):
		get_viewport().set_input_as_handled()
		load_one(holder())

func fire(who: Node3D) -> void:
	if _wait > 0.0 or _load_t >= 0.0:
		return
	_wait = 0.5
	if not full:
		Fx.play(self, "load.ogg", global_position, 4.0, -10.0, 2.2)
		hint("empty", "Empty. Look at a rocket and press R")
		return
	var ray: Array = who.call("aim_ray")
	var eye: Vector3 = ray[0]
	var dir := (ray[1] as Vector3).normalized()
	var car := car_of(who)
	var skip := [get_rid(), (who as CollisionObject3D).get_rid()]
	for b: PhysicsBody3D in bodies(car):
		skip.append(b.get_rid())
	# It leaves the tube beside your head and still goes where you look.
	var q := PhysicsRayQueryParameters3D.create(eye, eye + dir * 400.0, Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CHARACTERS)
	var out: Array[RID] = []
	out.assign(skip)
	q.exclude = out
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var to: Vector3 = hit.position if not hit.is_empty() else eye + dir * 400.0
	var from := global_transform * (MUZZLE + Vector3(0, 0, -0.2))
	if eye.distance_to(to) > 3.0:
		dir = (to - from).normalized()
	var it := who.get_node(^"Interactor")
	var v: Vector3 = it.call("_frame_velocity", global_position) if it.has_method("_frame_velocity") else Vector3.ZERO
	mod().call("loaded", self, false, null)
	mod().call("fire", from, dir, v, eye, skip)
	_kick = 1.0
	if "pitch" in who:
		who.set("pitch", minf(float(who.get("pitch")) + 0.035, 1.5))

func load_one(who: Node3D) -> void:
	if full or _load_t >= 0.0:
		return
	var r := _seen_rocket(who)
	if r == null:
		var hud := get_tree().current_scene.get_node_or_null(^"Hud")
		var slots: Array = hud.get("slots") if hud and hud.get("slots") is Array else []
		for i in slots.size():
			if is_instance_valid(slots[i]) and slots[i].has_method("is_rocket"):
				r = slots[i]
				slots[i] = null
				break
	if r == null:
		hint("none", "No rocket here. Look at one, or have one in your inventory")
		return
	mod().call("loaded", self, true, r)

func _seen_rocket(who: Node3D) -> Node:
	var ray: Array = who.call("aim_ray")
	var dir := (ray[1] as Vector3).normalized()
	var best: Node = null
	var near := 0.22
	for n in get_tree().get_nodes_in_group(&"glovebox_rockets"):
		var p := n as Node3D
		if not p.visible or p.has_meta(&"carried_by"):
			continue
		var along := (p.global_position - (ray[0] as Vector3)).dot(dir)
		if along < 0.1 or along > REACH:
			continue
		var off := p.global_position.distance_to((ray[0] as Vector3) + dir * along)
		if off < near:
			near = off
			best = p
	return best

func _process(dt: float) -> void:
	_wait = maxf(_wait - dt, 0.0)
	_kick = move_toward(_kick, 0.0, dt * 2.4)
	if _load_t >= 0.0:
		_load_t += dt
		if _load_t >= LOAD:
			_load_t = -1.0
		_show()
	var who := holder()
	if who == null:
		_right = false
		_aim = 0.0
		return
	if not _firm(who):
		return
	hint("launcher", "Left click fires, R loads, hold the right button to aim")
	# Asked for, not waited for: something else may have taken the click itself.
	_right = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and Core.mouse_should_be_captured()
	_aim = move_toward(_aim, 1.0 if _right and _load_t < 0.0 else 0.0, dt * 5.0)
	var cam := get_viewport().get_camera_3d()
	if cam == null or not who.has_method("carry_basis"):
		return
	var eye := Transform3D(who.call("carry_basis"), who.call("eye_position"))
	# The camera sways a little in a car, and what counts is what you see through the sights.
	if eye.origin.distance_to(cam.global_position) < 0.6:
		eye = cam.global_transform.orthonormalized()
	var k := smoothstep(0.0, 1.0, _aim)
	var low := sin(PI * clampf(_load_t / LOAD, 0.0, 1.0)) if _load_t >= 0.0 else 0.0
	var rel := Transform3D(Basis.from_euler(Vector3(0.10 * _kick * _kick - 0.30 * low, 0.16 * low, lerpf(-0.05, 0.0, k))),
			HIP.lerp(AIM, k) + Vector3(-0.03 * low, -0.05 * low, 0.07 * _kick * _kick))
	global_transform = eye * rel
	set_meta(&"carried_rel", Transform3D(who.call("carry_basis"), who.call("eye_position")).affine_inverse() * global_transform)
	_hands(who)

# It's always on your shoulder. Tab and the middle mouse button make the game carry a thing loosely, like a box: then the physics pull
# at it while this puts it back on your shoulder, so it jumps about, and the right mouse button moves the thing instead of your view.
func _firm(who: Node3D) -> bool:
	var it := who.get_node(^"Interactor") as Interactor
	if it == null or it.held_mode == Interactor.CarryMode.FIXED:
		return true
	set_meta(&"tab_switch", true)          # to the game it's never left your hands
	it.drop()
	remove_meta(&"tab_switch")
	it.pick_up(self)
	return is_same(it.held, self) and it.held_mode == Interactor.CarryMode.FIXED

# Both hands on it. In a car you drive the left one stays on the wheel.
func _hands(who: Node3D) -> void:
	var b := global_basis.orthonormalized()
	var fwd := -b.z
	var down := -b.y
	var right := b.x
	var r := to_global(R_GRIP)
	var l := to_global(L_GRIP)
	if _load_t >= 0.0 and _round:
		l = (_round.global_transform * Vector3(0, -0.02, -0.03))
	var poses := {
		r = [r + right * 0.030 - fwd * 0.066 + down * 0.012, (fwd - right * 0.08).normalized(), -right, TRIGGER, WRAP, 0.5],
		l = [l - right * 0.032 - fwd * 0.060 + down * 0.030, (fwd + right * 0.10 + b.y * 0.15).normalized(), right, WRAP, WRAP, 0.5] }
	hands_on(who, poses)
