extends Node
# One of these is on every worker, farmer and officer. It sees when he falls, bends his arms and legs for it, and says what the landing
# or the water did to him. What happens to him is up to the game he belongs to, the others only see it.

const SAFE := 12.0           # m/s, about 3.6 m down: everything here falls twice as fast as at home
const DEAD := 22.0           # about 12 m
const HEALTH := 6.0
const BREATH := 14.0         # seconds with the head under water
const TIRES := 45.0          # and so long he keeps himself up where he can't stand
const BACK := 4.0

var man: CharacterBody3D
var air := 1.0
var _fast := 0.0             # how fast he was coming down
var _was := Vector3.INF
var _v := 0.0                # what everybody sees of it
var _show := 0.0
var _t := randf() * 10.0
var _sway := randf_range(0.8, 1.2)

func _ready() -> void:
	process_priority = 1002       # after the body has been posed for walking
	process_physics_priority = 5

func _dead() -> bool:
	return not is_instance_valid(man) or float(man.get("health")) <= 0.0 or man.has_method("is_dead") and bool(man.call("is_dead")) or not man.is_visible_in_tree()

func _held() -> bool:
	return man.get("mode") == 4 or man.get("mode") == 3 or man.get("_ride") != null or man.has_meta(&"carried_by")

func _physics_process(dt: float) -> void:
	if _dead() or man.get("remote") == true:
		return
	_water(dt)
	if _held() or not man.is_physics_processing():
		_fast = 0.0
		return
	if man.is_on_floor() or man.get("mode") == 2:
		if _fast > SAFE and man.get("mode") != 2:
			_land(_fast)
		_fast = 0.0
	else:
		_fast = maxf(-man.velocity.y, 0.0)

func _land(v: float) -> void:
	var how := (v - SAFE) / (DEAD - SAFE) * HEALTH
	var left := float(man.get("health")) - how
	if left <= 0.01:
		man.call("_kill", Vector3(man.velocity.x * 0.4, 0.5, man.velocity.z * 0.4), false)
		return
	man.set("health", left)
	if man.has_method("_wounded"):
		man.call("_wounded", 0.0, Vector3.ZERO)

func _water(dt: float) -> void:
	var lakes := get_tree().get_first_node_in_group(&"tld_lakes")
	var under := float(lakes.call("under", man.global_position + Vector3.UP * (float(man.get("height")) - 0.2))) if lakes and lakes.has_method("under") else -INF
	if under > 0.03:
		air -= dt / BREATH
	elif man.get("mode") == 2:
		air -= dt / TIRES
	else:
		air = minf(air + dt / BACK, 1.0)
	if air <= 0.0:
		air = 1.0
		man.call("_kill", Vector3.ZERO, false)

# ---------- what it looks like ----------

func _process(dt: float) -> void:
	if _dead() or dt <= 0.0:
		return
	var at := man.get_global_transform_interpolated().origin
	if _was != Vector3.INF and (at - _was).length_squared() < 100.0:
		_v = lerpf(_v, (at.y - _was.y) / dt, 1.0 - exp(-dt * 12.0))
	_was = at
	var falls: bool = _v < -3.5 and not _held() and man.get("mode") != 2
	_show = move_toward(_show, 1.0 if falls else 0.0, dt * (3.5 if falls else 6.0))
	if _show <= 0.0:
		return
	var body := man.get_node_or_null(^"HumanModel")
	if body == null or body.get("skel") == null:
		return
	_t += dt * _sway
	_flail(body, smoothstep(0.0, 1.0, _show))

# Arms up and rowing, legs running in the air.
func _flail(body: Node, k: float) -> void:
	var sk := body.get("skel") as Skeleton3D
	var bones: Dictionary = body.get("_b")
	for side: String in ["l", "r"]:
		var s := 1.0 if side == "l" else -1.0
		var p := _t * 9.5 + (0.0 if side == "l" else 2.2)
		_turn(body, sk, bones, "upperarm_" + side, Basis(Vector3.BACK, s * (0.75 + 0.45 * sin(p))) * Basis(Vector3.UP, s * 0.55 * cos(p)), k)
		_turn(body, sk, bones, "lowerarm_" + side, Basis(Vector3.BACK, s * (0.35 + 0.35 * sin(p * 1.3 + 1.0))), k)
		var q := _t * 7.5 + (0.0 if side == "l" else PI)
		_turn(body, sk, bones, "thigh_" + side, Basis(Vector3.RIGHT, -0.45 + 0.6 * sin(q)) * Basis(Vector3.BACK, s * 0.18), k)
		_turn(body, sk, bones, "calf_" + side, Basis(Vector3.RIGHT, 0.75 + 0.5 * sin(q + 1.2)), k)
	_turn(body, sk, bones, "spine_02", Basis(Vector3.RIGHT, 0.14 * sin(_t * 5.0)) * Basis(Vector3.BACK, 0.10 * sin(_t * 3.7)), k)

# Turned from how the bone rests, blended with how it is now.
func _turn(body: Node, sk: Skeleton3D, bones: Dictionary, n: String, q: Basis, k: float) -> void:
	var i: int = bones.get(n, -1)
	if i < 0:
		return
	var up: Basis = body.get("_prest")[i]
	var rest: Basis = body.get("_rest")[i]
	var to := (up.inverse() * q * up * rest).orthonormalized().get_rotation_quaternion()
	sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i).slerp(to, k))
