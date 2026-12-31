extends Node3D
# On whoever is cuffed, in everybody's game: his hands behind his back with the cuffs on them. Where the game runs him, this is also
# what he does: he stands there, or walks after whoever took him along. farmers/man.gd and police/officer.gd ask it instead of
# thinking for themselves.

const Look := preload("look.gd")
const META := &"glovebox_cuffs"
const CLOSE := 1.45          # how far behind you he stops
const LOST := 11.0           # further away than this you've lost hold of him
const WALK := 3.0
const RUN := 6.6

var man: CharacterController
var mod: Node
var leader := -1             # number of the player who has him, 0 when you play alone, or -1
var was := 0                 # what he was doing when he was cuffed
var _speeds := Vector2.ZERO
var _talk := 6.0
var _h: Node3D
var _sk: Skeleton3D
var _pair: Node3D
var _in := 0.0

func _enter_tree() -> void:
	man.set_meta(META, self)

func _ready() -> void:
	process_priority = 1003          # after the game has posed him, and after a dead man's slump
	_h = man.get_node_or_null(^"HumanModel") as Node3D
	_sk = _h.get("skel") as Skeleton3D if _h else null
	if _sk:
		_pair = Look.pair()
		_pair.visible = false
		# Here and not on his skeleton: a corpse is a copy of that.
		_pair.top_level = true
		_pair.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_pair)

# He got them off, or he's gone.
func _exit_tree() -> void:
	if man.get("remote") != true:
		if _speeds != Vector2.ZERO:
			man.walk_speed = _speeds.x
			man.sprint_speed = _speeds.y
		if man.is_queued_for_deletion() and bool(man.call("is_dead")) and mod:
			mod.call_deferred("drop", man.global_transform.translated_local(Vector3(0, 0.5, 0.3)))
	if man.has_meta(META):
		man.remove_meta(META)

func dead() -> bool:
	return bool(man.call("is_dead"))

func rides() -> Node3D:
	var s: Variant = man.seat if man.mode == CharacterController.Mode.SEATED else null
	var v: Variant = s.get("vehicle") if is_instance_valid(s) else null
	return v as Node3D if is_instance_valid(v) else null

# ---------- only where the game runs him ----------

func think(dt: float) -> void:
	if _speeds == Vector2.ZERO:
		_speeds = Vector2(man.walk_speed, man.sprint_speed)
		man.walk_speed = WALK
		man.sprint_speed = RUN
	man.set("doing", 0)
	man.set("_target", null)
	man.call("_act_end")
	var i: Variant = man.intent
	i.move = Vector2.ZERO
	i.sprint = false
	i.jump = false
	man.pitch = lerpf(man.pitch, -0.12, 1.0 - exp(-3.0 * dt))
	_talk -= dt
	if _talk <= 0.0:
		_talk = randf_range(14.0, 30.0)
		man.call("_say", "idle")
	if rides():
		man.yaw = lerp_angle(man.yaw, 0.0, 1.0 - exp(-3.0 * dt))
		return
	if leader < 0:
		return
	var p: Node3D = mod.call("player_of", leader)
	if p == null or bool(mod.call("sits", p)) or p.global_position.distance_to(man.global_position) > LOST:
		mod.call("let_go", man)
		return
	var gap := ((p.global_position - man.global_position) * Vector3(1, 0, 1)).length()
	if gap > CLOSE:
		man.call("_go_to", p.global_position, gap > CLOSE + 1.3)
	elif gap > 0.7:
		man.call("_turn_to", p.global_position)

# ---------- how it looks ----------

func _process(dt: float) -> void:
	if _sk == null or not is_instance_valid(_sk):
		return
	var gone: bool = dead() and not (man.has_method("limp") and man.call("limp") == true)
	_pair.visible = not gone
	if gone or not _h.is_visible_in_tree():
		return
	_in = minf(_in + dt / 0.35, 1.0)
	var k := smoothstep(0.0, 1.0, _in)
	# Everything goes by his back, however he's bent.
	var b := _sk.find_bone("spine_01")
	var back := _sk.get_bone_global_pose(b) * _sk.get_bone_global_rest(b).affine_inverse()
	var deep := -0.205 if rides() else -0.235
	for s: float in [1.0, -1.0]:
		_arm("l" if s > 0.0 else "r", s, back * Vector3(0.069 * s, 0.985, deep), back.basis, k)
	if _pair.visible:
		var a := _wrist("l")
		var c := _wrist("r")
		_pair.global_transform = _sk.get_global_transform_interpolated()
		Look.place(_pair, _ring(a, c.origin), _ring(c, a.origin))

# Two straight bones from the shoulder to there, with the elbow out and back. In his model x is to his left and z the way he faces.
func _arm(side: String, s: float, to: Vector3, turned: Basis, k: float) -> void:
	var u := _sk.find_bone("upperarm_" + side)
	var l := _sk.find_bone("lowerarm_" + side)
	var h := _sk.find_bone("hand_" + side)
	for b: int in [u, l, h]:
		_sk.set_bone_pose_scale(b, Vector3.ONE)
	var ru := _sk.get_bone_global_rest(u)
	var rl := _sk.get_bone_global_rest(l)
	var rh := _sk.get_bone_global_rest(h)
	var a := ru.origin.distance_to(rl.origin)
	var c := rl.origin.distance_to(rh.origin)
	var from := _sk.get_bone_global_pose(u).origin
	var way := to - from
	var d := clampf(way.length(), 0.1, a + c - 0.004)
	way = way.normalized()
	var pole := turned * Vector3(0.75 * s, 0.1, -0.65)
	pole = (pole - way * pole.dot(way)).normalized()
	var x := (a * a - c * c + d * d) / (2.0 * d)
	var elbow := from + way * x + pole * sqrt(maxf(a * a - x * x, 0.0))
	var end := from + way * d
	# At rest his arms are straight out with the palms down, the elbows pointing back.
	var out := Vector3(s, 0, 0)
	_turn(u, _frame(elbow - from, pole) * _frame(out, Vector3.FORWARD).inverse() * ru.basis, k)
	var palm := turned * Vector3(0.25 * s, 0.0, -1.0)
	_turn(l, _frame(end - elbow, palm) * _frame(out, Vector3(0, -0.8, -0.6)).inverse() * rl.basis, k)
	_turn(h, _frame((end - elbow).normalized() + turned * Vector3(0, -0.45, 0), palm) * _frame(out, Vector3.DOWN).inverse() * rh.basis, k)

static func _frame(x: Vector3, y: Vector3) -> Basis:
	x = x.normalized()
	y = (y - x * y.dot(x)).normalized()
	return Basis(x, y, x.cross(y))

func _turn(bone: int, want: Basis, k: float) -> void:
	var up := _sk.get_bone_global_pose(_sk.get_bone_parent(bone)).basis.orthonormalized()
	var q := (up.inverse() * want.orthonormalized()).orthonormalized().get_rotation_quaternion()
	_sk.set_bone_pose_rotation(bone, _sk.get_bone_pose_rotation(bone).slerp(q, k) if k < 1.0 else q)

# Where the ring goes: round the wrist, a bit above the hand. X: the way his arm goes there.
func _wrist(side: String) -> Transform3D:
	var e := _sk.get_bone_global_pose(_sk.find_bone("lowerarm_" + side)).origin
	var h := _sk.get_bone_global_pose(_sk.find_bone("hand_" + side)).origin
	var x := (h - e).normalized()
	return Transform3D(_frame(x, Vector3.UP if absf(x.y) < 0.9 else Vector3.RIGHT), h - x * 0.026)

# Turned so that the chain leaves it towards the other one.
func _ring(w: Transform3D, other: Vector3) -> Transform3D:
	var axis := w.basis.x
	var x := other - w.origin
	x = (x - axis * x.dot(axis)).normalized()
	# Shut tight, so it's a bit smaller than an open one.
	var k := 0.84 / _sk.global_basis.get_scale().x
	return Transform3D(Basis(x, axis.cross(x), axis) * Basis.from_scale(Vector3.ONE * k), w.origin + x * 0.004)
