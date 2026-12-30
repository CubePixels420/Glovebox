extends Node3D
# A driver who's dead stays in his seat: he hangs over the wheel or to the side, thrown about by the car, and the car goes where his
# foot and his weight on the wheel take it. Everybody's game shows him this way. Whoever wants the car pulls him out first.

const PULL := "glovebox_pull"
const NECK := 0.065

var man: Node3D
var headless := false
var ride: Variant           # the car he died in
var _h: Node3D
var _sk: Skeleton3D
var _lean := Vector2.ZERO        # forward and to his right, in radians
var _spin := Vector2.ZERO
var _rest := Vector2.ZERO        # how he hangs when the car is still
var _v_was := Vector3.INF
var _push := Vector3.ZERO
var _in := 0.0
# Only where the game runs him:
var _t := 0.0
var _gas := 0.0
var _gas_t := 0.0
var _turn := 0.0
var _slip := 0.0
var _horn := 0.0
var _off := 0.0

func _ready() -> void:
	process_priority = 1002          # after the game has posed him
	process_physics_priority = -9
	_h = man.get_node_or_null(^"HumanModel") as Node3D
	_sk = _h.get("skel") as Skeleton3D if _h else null
	var r := RandomNumberGenerator.new()
	r.seed = hash(str(man.name))     # the same for everybody
	var side := -1.0 if r.randf() < 0.5 else 1.0
	_rest = Vector2(r.randf_range(0.50, 0.68), side * r.randf_range(0.02, 0.18)) if r.randf() < 0.65 else Vector2(r.randf_range(0.18, 0.32), side * r.randf_range(0.38, 0.55))
	if man.get("remote") != true:
		_t = 0.0
		_gas = randf_range(0.35, 1.0) if randf() < 0.65 else 0.0
		_gas_t = randf_range(1.5, 6.0)
		_turn = randf_range(0.12, 0.6) * (-1.0 if randf() < 0.5 else 1.0)
		_horn = randf_range(1.5, 7.0) if _rest.x > 0.45 and randf() < 0.4 else 0.0
	var hand := Hand.new()
	hand.slump = self
	hand.collision_mask = 0
	hand.collision_layer = Layers.INTERACT
	hand.monitoring = false
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.44, 0.62, 0.46)
	cs.shape = b
	hand.add_child(cs)
	add_child(hand)
	if headless:
		_cut()

func _car() -> RigidBody3D:
	var s: Variant = man.get("seat")
	var c: Variant = s.get("vehicle") if is_instance_valid(s) else null
	return c as RigidBody3D if is_instance_valid(c) else null

func _physics_process(dt: float) -> void:
	var c := _car()
	if c == null:
		# The car's gone, or it threw him out.
		if man.get("remote") != true:
			_off += dt
			if _off > 0.15:
				set_physics_process(false)
				man.call("fall_out" if is_instance_valid(ride) and not (ride as Node).is_queued_for_deletion() else "_vanish")
		return
	global_transform = (man.get("seat") as Node3D).call("seat_transform", false) * Transform3D(Basis(), Vector3(0, -0.35, -0.08))
	# What the car does to him.
	var v := c.linear_velocity
	if _v_was != Vector3.INF and dt > 0.0:
		_push = _push.lerp(c.global_basis.inverse() * ((v - _v_was) / dt).limit_length(60.0), 0.35)
	_v_was = v
	if man.get("remote") != true:
		_steer(c, dt)

# Nobody drives any more, but his foot lies on the pedal and he hangs on the wheel.
func _steer(c: RigidBody3D, dt: float) -> void:
	_t += dt
	var it: Variant = man.get("intent")
	if it == null:
		return
	_slip = move_toward(_slip, 1.0, dt / 1.4)
	var gas := _gas if _t > 0.25 and _t < _gas_t else 0.0
	it.move = Vector2(clampf(_turn * _slip + sin(_t * 1.7) * 0.06 + _lean.y * 0.25, -1.0, 1.0), gas)
	it.jump = false
	it.sprint = false
	if c.get("handbrake_on") == true and c.linear_velocity.length() > 2.0:
		c.set("handbrake_on", false)
	if "horn_button" in c:
		c.set("horn_button", _t > 0.4 and _t < _horn)

func _process(dt: float) -> void:
	if _sk == null or not is_instance_valid(_sk) or _car() == null or not _h.is_visible_in_tree():
		return
	_in = minf(_in + dt / 0.55, 1.0)
	# A weight on a spring. Braking throws him forward, a bend throws him out.
	var want := _rest + Vector2(clampf(_push.z * 0.045, -0.45, 0.45), clampf(-_push.x * 0.06, -0.6, 0.6))
	for i in 2:
		var h := minf(dt, 0.05) * 0.5
		_spin += ((want - _lean) * 42.0 - _spin * 6.5) * h
		_lean += _spin * h
	_lean = Vector2(clampf(_lean.x, -0.1, 0.82), clampf(_lean.y, -0.75, 0.75))
	var k := smoothstep(0.0, 1.0, _in)
	var f := _lean.x
	var s := _lean.y
	for b: String in ["spine_01", "spine_02", "spine_03", "neck_01", "head", "clavicle_l", "clavicle_r"]:
		var i := _sk.find_bone(b)
		_sk.set_bone_pose_position(i, _sk.get_bone_pose_position(i).lerp(_sk.get_bone_rest(i).origin, k))
	# Bone space: x to his left, z the way he faces.
	var third := Basis(Vector3.BACK, s / 3.0) * Basis(Vector3.RIGHT, f / 3.0)
	_bend("spine_01", third, k)
	_bend("spine_02", third, k)
	_bend("spine_03", third, k)
	var nod := clampf(0.42 + _spin.x * 0.05, 0.1, 0.8)
	_bend("neck_01", Basis(Vector3.BACK, s * 0.35) * Basis(Vector3.RIGHT, nod * 0.8), k)
	_bend("head", Basis(Vector3.BACK, s * 0.4 + _spin.y * 0.05) * Basis(Vector3.RIGHT, nod * 0.7) * Basis(Vector3.UP, signf(_rest.y) * 0.35), k)
	# The arms hang straight down, wherever his shoulders are.
	for side: String in ["l", "r"]:
		var out := 1.0 if side == "l" else -1.0
		for b: String in ["upperarm_", "lowerarm_", "hand_"]:
			_sk.set_bone_pose_scale(_sk.find_bone(b + side), Vector3.ONE)
		var swing := Basis(Vector3.RIGHT, clampf(-_push.z * 0.05, -0.6, 0.6) - 0.12) * Basis(Vector3.BACK, clampf(-_push.x * 0.05, -0.5, 0.5))
		_world("upperarm_" + side, swing * Basis(Vector3.FORWARD, 1.36 * out), k)
		_bend("lowerarm_" + side, Basis(Vector3.UP, -0.22 * out), k)
		var hi := _sk.find_bone("hand_" + side)
		_sk.set_bone_pose_rotation(hi, _sk.get_bone_pose_rotation(hi).slerp(_sk.get_bone_rest(hi).basis.get_rotation_quaternion(), k))
	if headless:
		_sk.set_bone_pose_scale(_sk.find_bone("head"), Vector3.ONE * 0.001)

func _bend(bone: String, q: Basis, k: float) -> void:
	var i := _sk.find_bone(bone)
	if i < 0:
		return
	var was := _sk.get_bone_pose_rotation(i)
	_h.call("_rot", bone, q)
	_sk.set_bone_pose_rotation(i, was.slerp(_sk.get_bone_pose_rotation(i), k))

func _world(bone: String, q: Basis, k: float) -> void:
	var i := _sk.find_bone(bone)
	if i < 0:
		return
	var was := _sk.get_bone_pose_rotation(i)
	_h.call("_rot_global", bone, q)
	_sk.set_bone_pose_rotation(i, was.slerp(_sk.get_bone_pose_rotation(i), k))

# Where the head was.
func _cut() -> void:
	if _sk == null:
		return
	var at := BoneAttachment3D.new()
	_sk.add_child(at)
	at.bone_name = "neck_01"
	var maker: Node3D = (load("res://addons/tld_items/tld_worker_corpse.gd") as GDScript).new()
	var cap: MeshInstance3D = maker.call("_gore_cap", NECK)
	at.add_child(cap)
	var len := _sk.get_bone_rest(_sk.find_bone("head")).origin
	cap.position = len * 0.75
	cap.quaternion = Quaternion(Vector3.UP, len.normalized()) if len.length() > 0.001 else Quaternion.IDENTITY
	maker.call("_bleed", cap)
	maker.free()

class Hand extends Area3D:
	var slump: Node
	func can_interact(by: Node) -> bool:
		return by.get("seat") == null or not is_instance_valid(by.get("seat"))
	func get_interact_text() -> String:
		return "Pull him out"
	func use_press(_by: Node) -> void:
		var man: Node3D = slump.man
		if man.get("remote") != true:
			man.call("fall_out")
			return
		var net := get_node_or_null(^"/root/Net")
		var ent: Node = net.call("entity_of", man) if net else null
		if ent:
			net.call("send_big", 1, PULL, int(ent.get("net_id")))
	func use_release(_by: Node, _tap: bool) -> void:
		pass
