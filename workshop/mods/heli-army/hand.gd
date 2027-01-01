extends Node3D
# A minigun that's off its mount. In your hands it's at your hip and the left button fires it. It's heavy: it kicks, it climbs, it hits less
# well than on a mount, and not while you run. The rest of the time it's a loose part that lies about.

const Fire := preload("fire.gd")
const Mount := preload("gun_mount.gd")
const HIP := Vector3(0.20, -0.36, -0.50)         # where it is from your eyes
const KICK := 0.45           # m/s it pushes you back
const WRAP := [1.3, 1.4, 1.0]

var part: RigidBody3D
var works: Node3D
var _pull := false
var _holder: Node3D
var _shake := 0.0
var _until := 0
var _claimed := 0.0
var _label: Label
var _layer: CanvasLayer
var _line := 0.0
var _was := false
static var _told := 0

func _enter_tree() -> void:
	add_to_group(&"net_sync")

func _ready() -> void:
	process_priority = 1000          # after the game has put it somewhere and before the arms reach for it
	works = Fire.new()
	works.name = "Fire"
	works.set("barrels", get_parent().get_node_or_null(^"Barrels"))
	works.set("spread", 0.016)
	add_child(works)
	works.set("ammo", clampi(Mount.rounds_of((part.get("data") as Dictionary).get("engine_load", {}), Fire.ROUNDS), 0, Fire.ROUNDS))
	works.set("skip", [part.get_rid()] as Array[RID])
	if not part.has_node(^"Carryable"):
		var c := Carryable.new()
		c.name = "Carryable"
		c.mode = Carryable.Mode.FIXED
		c.screen_point = Vector2(0.68, 0.85)
		c.depth = 0.55
		part.add_child(c)

func holder() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			var it := Fire.hands_of(p)
			if it and is_same(it.get("held"), part):
				return p as Node3D
	return null

func _input(e: InputEvent) -> void:
	if not is_instance_valid(_holder) or not e.is_action(&"tld_hand"):
		return
	if not Core.mouse_should_be_captured():
		_pull = false
		return
	_pull = e.is_pressed()
	get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	if not is_instance_valid(part) or works == null:
		return
	dt = minf(dt, 0.1)
	var who := holder()
	if who != _holder:
		_holder = who
		_pull = false
		if who and _told < 3:
			_told += 1
			_line = 7.0
	if who == null:
		works.call("step", dt, false, works.get("firing") == true and (part.has_meta(&"carried_by") or part.has_meta(&"held_by_other")), null)
		if _layer:
			_layer.visible = false
		return
	if not _firm(who):
		return
	if not Core.mouse_should_be_captured() or Core.is_moving_blocked():
		_pull = false
	var intent: Variant = who.get("intent")
	var runs: bool = intent != null and intent.get("sprint") == true and Vector2(intent.get("move")).length() > 0.1 and who.get("seat") == null
	var pull := _pull and not runs
	var ammo: int = works.get("ammo")
	if pull and ammo <= 0:
		if not _was:
			works.call("click")
			_line = 4.0
		_was = true
		pull = false
	elif not _pull:
		_was = false
	if pull:
		_line = 3.0
	_place(who, dt)
	var before: bool = works.get("firing")
	works.call("step", dt, pull, pull, who)
	var now: bool = works.get("firing")
	_claimed -= dt
	if now != before or pull and _claimed <= 0.0:
		_claimed = 0.4
		_claim()
	if now:
		_kick(who, dt)
	if now or now != before:
		_keep()
	_show_line(dt)

# It pushes, and it climbs.
func _kick(who: Node3D, dt: float) -> void:
	_shake = 1.0
	if "pitch" in who and "yaw" in who:
		who.set("pitch", minf(float(who.get("pitch")) + dt * randf_range(0.02, 0.16), 1.5))
		who.set("yaw", float(who.get("yaw")) + dt * randf_range(-0.16, 0.20))

func _physics_process(dt: float) -> void:
	if is_instance_valid(_holder) and works and works.get("firing") == true and _holder is CharacterBody3D and _holder.get("seat") == null:
		var back := (works.get("eye") as Transform3D).basis.z
		(_holder as CharacterBody3D).move_and_collide(Vector3(back.x, 0, back.z) * KICK * dt)

func _place(who: Node3D, dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not who.has_method("carry_basis"):
		return
	var eye := Transform3D(who.call("carry_basis"), who.call("eye_position"))
	if eye.origin.distance_to(cam.global_position) < 0.6:       # the camera sways a little
		eye = cam.global_transform.orthonormalized()
	_shake = move_toward(_shake, 0.0, dt * 6.0)
	var s := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(0.5, 2.5)) * 0.006 * _shake
	part.global_transform = eye * Transform3D(Basis.from_euler(Vector3(0.02, 0.03, 0)), HIP + s)
	part.set_meta(&"carried_rel", Transform3D(who.call("carry_basis"), who.call("eye_position")).affine_inverse() * part.global_transform)
	works.set("eye", eye)
	works.set("from_eye", true)
	var skip: Array[RID] = [part.get_rid()]
	if who is CollisionObject3D:
		skip.append((who as CollisionObject3D).get_rid())
	var seat: Variant = who.get("seat")
	var car: Variant = seat.get("vehicle") if is_instance_valid(seat) else null
	for b: Variant in [car, car.get("ghost"), car.get("cargo")] if is_instance_valid(car) else []:
		if is_instance_valid(b) and b is CollisionObject3D:
			skip.append((b as CollisionObject3D).get_rid())
	works.set("skip", skip)
	_hands(who)

# The game can also carry a thing loosely, like a box. Then the physics would pull at it while this holds it.
func _firm(who: Node3D) -> bool:
	var it := Fire.hands_of(who) as Interactor
	if it == null or it.held_mode == Interactor.CarryMode.FIXED:
		return true
	part.set_meta(&"tab_switch", true)     # to the game it's never left your hands
	it.drop()
	part.remove_meta(&"tab_switch")
	it.pick_up(part)
	return is_same(it.held, part) and it.held_mode == Interactor.CarryMode.FIXED

# Both hands on the two handles at its back.
func _hands(who: Node3D) -> void:
	var b := global_basis.orthonormalized()
	var fwd := -b.z
	var poses := {}
	for s: String in ["r", "l"]:
		var side := b.x if s == "r" else -b.x
		var at := global_transform * Vector3(0.095 if s == "r" else -0.095, 0.0, 0.318)
		poses[s] = [at + side * 0.032 - fwd * 0.060 - b.y * 0.012, (fwd - side * 0.10).normalized(), -side, WRAP, WRAP, 0.5]
	var grab := get_tree().current_scene.get_node_or_null(^"Grab") if get_tree().current_scene else null
	if grab and grab.has_method("left_busy") and bool(grab.call("left_busy")):
		poses.erase("l")
	var si := who.find_children("*", "CharacterStandIn", true, false)
	var hands: Variant = si[0].get("hands") if not si.is_empty() else null
	var anchors: Variant = who.get("hand_anchor")
	var locals: Variant = who.get("hand_local")
	var pts := [null, null]
	for i in 2:
		var s := "r" if i == 1 else "l"
		if not poses.has(s):
			continue
		var p: Vector3 = poses[s][0]
		if anchors is Array and locals is Array:
			anchors[i] = part
			locals[i] = part.to_local(p)
		pts[i] = [part, part.to_local(p)]
		if hands is Array and i < (hands as Array).size() and is_instance_valid(hands[i]):
			(hands[i] as Node3D).global_position = p
		poses[s] = (poses[s] as Array).slice(1)
	who.set_meta(&"right_busy", true)
	who.set_meta(&"hold_hands", pts)
	var gp := grab.get_node_or_null(^"Grip") if grab else null
	if gp:
		gp.set("hands", poses.size())
		gp.set("poses", poses)
		gp.set("poses_frame", Engine.get_process_frames())

func _show_line(dt: float) -> void:
	_line = maxf(_line - dt, 0.0)
	if _layer == null:
		_layer = Mount.line(self)
		_label = _layer.get_child(0)
	var ammo: int = works.get("ammo")
	var say := ""
	if _line > 0.0:
		var c := load("res://addons/tld_items/tld_controls.gd") as GDScript
		say = tr("Ammo") + " %d" % ammo
		if ammo > 0 and c:
			say = str(c.call("hint", tr("{tld_hand}  Fire"))) + "   " + say
		elif ammo <= 0:
			say += "\n" + tr("Fill it at the ammo box of a helicopter.")
	if _label.text != say:
		_label.text = say
	_layer.visible = say != "" and Core.mouse_should_be_captured()

# ---------- what's left in it ----------

func rounds() -> int:
	return works.get("ammo")

func refill() -> void:
	works.set("ammo", Fire.ROUNDS)
	works.call("play", "res://assets/items/pickupable/firearm/_shared/bbgun_reload.ogg")
	_line = 4.0
	_claim()
	_keep()

# With the part, the way the game keeps the oil with an engine: for the save, for the mount and for whoever joins.
func _keep() -> void:
	var d: Variant = part.get("data")
	if d is Dictionary:
		(d as Dictionary)["engine_load"] = { Mount.LOAD: int(works.get("ammo")) }

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func get_net_state() -> Array:
	return [works != null and works.get("firing") == true, int(works.get("ammo")) if works else 0]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() < 2 or not s[0] is bool or not s[1] is int or works == null or is_instance_valid(_holder) or Time.get_ticks_msec() < _until:
		return
	works.set("ammo", clampi(s[1], 0, Fire.ROUNDS))
	works.set("firing", s[0])
	_keep()
