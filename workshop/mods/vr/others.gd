extends Node
# Your head's tilt and how your hands are turned, for the other players. Where the hands are, the game itself tells them, so somebody
# without this mod sees the arms move too.

const EVERY := 1.0 / 15.0
var mod: Node
var _t := 0.0
var _hello := 0.0
var _here := {}              # players who have this
var _said := {}
var _seen := {}              # player: [what he sent last, when]
var _rolled := {}            # skeleton: how I left its head
var _was := false

func _ready() -> void:
	process_priority = 1005      # after the arms and the fingers

func _online() -> bool:
	var net := get_node_or_null(^"/root/Net")
	return net != null and bool(net.call("is_online")) and multiplayer.has_multiplayer_peer()

func _process(dt: float) -> void:
	var mine: PackedFloat32Array = mod.shape()
	if not mine.is_empty() and is_instance_valid(mod.hands.pl):
		_tilt(mod.hands.pl, mine[0])
	if not _online():
		if not _here.is_empty():
			_here.clear()
			_said.clear()
			_seen.clear()
		return
	_hello -= dt
	if _hello <= 0.0:
		_hello = 3.0
		for p in multiplayer.get_peers():
			if int(_said.get(p, 0)) < 5 and not _here.has(p):
				_said[p] = int(_said.get(p, 0)) + 1
				_i_have_it.rpc_id(p)
	_t -= dt
	if _t <= 0.0 and (not mine.is_empty() or _was):
		_t = EVERY
		_was = not mine.is_empty()
		for p: int in _here:
			if p in multiplayer.get_peers():
				_arms.rpc_id(p, mine)
	var net := get_node_or_null(^"/root/Net")
	for p: int in _seen:
		var s: Array = _seen[p]
		if Time.get_ticks_msec() - int(s[1]) > 1500 or (s[0] as PackedFloat32Array).size() != 13:
			continue
		var who := net.call("player_node", p) as Node3D
		if who and who.is_inside_tree():
			_show(who, s[0])

@rpc("any_peer", "call_remote", "reliable")
func _i_have_it() -> void:
	var p := multiplayer.get_remote_sender_id()
	if not _here.has(p):
		_here[p] = true
		_i_have_it.rpc_id(p)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _arms(what: PackedFloat32Array) -> void:
	if what.size() != 0 and what.size() != 13:
		return
	for v in what:
		if not is_finite(v):
			return
	_seen[multiplayer.get_remote_sender_id()] = [what, Time.get_ticks_msec()]

# [tilt, for each hand: four numbers for how it's turned (all 0: not there), the index finger, the others]
func _show(who: Node3D, s: PackedFloat32Array) -> void:
	var h := who.get_node_or_null(^"HumanModel")
	var skel := h.get("skel") as Skeleton3D if h else null
	var sc := get_tree().current_scene
	var grip := sc.get_node_or_null(^"Grab/Grip") if sc else null
	if skel == null or grip == null or not (h as Node3D).is_visible_in_tree():
		return
	for i in 2:
		var q := Quaternion(s[1 + i * 6], s[2 + i * 6], s[3 + i * 6], s[4 + i * 6])
		if q.length_squared() < 0.5:
			continue
		var b := who.get_global_transform_interpolated().basis.orthonormalized() * Basis(q.normalized())
		grip.call("_posed_hand", skel, "l" if i == 0 else "r", mod.hands.pose(b, i, s[5 + i * 6], s[6 + i * 6]))
	_tilt(who, s[0])

func _tilt(who: Node3D, roll: float) -> void:
	var h := who.get_node_or_null(^"HumanModel")
	var skel := h.get("skel") as Skeleton3D if h else null
	if skel == null:
		return
	var i := skel.find_bone("head")
	var now := skel.get_bone_pose_rotation(i)
	# From far away the game doesn't pose him in every frame. Then it's tilted already.
	if _rolled.has(skel.get_instance_id()) and (_rolled[skel.get_instance_id()] as Quaternion).is_equal_approx(now):
		return
	var g := skel.get_bone_global_pose(i).basis
	var way: Vector3 = (skel.global_basis.inverse() * -(who.call("view_transform") as Transform3D).basis.z).normalized()
	var up := skel.get_bone_global_pose(skel.get_bone_parent(i)).basis
	skel.set_bone_pose_rotation(i, (up.inverse() * (Basis(way, -clampf(roll, -0.9, 0.9)) * g)).orthonormalized().get_rotation_quaternion())
	_rolled[skel.get_instance_id()] = skel.get_bone_pose_rotation(i)
