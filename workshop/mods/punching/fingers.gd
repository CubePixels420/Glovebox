extends Node
# The game closes somebody's fingers and turns his wrists for a punch or a gun, but nothing ever puts them back: afterwards he walks
# about with crooked claws, on everybody's screen. Here they slowly go back to how they hang. Whatever holds on to something closes them again right
# after this, in the same frame, so a hand that's really holding something isn't touched.

const NEAR := 40.0
const BONES := ["index", "middle", "ring", "pinky", "thumb"]
var _of := {}                # skeleton: [side, side], each [its bones, how they hang]

func _ready() -> void:
	process_priority = -1000     # before everything that puts hands on things

func _process(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var k := 1.0 - exp(-dt * 9.0)
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if not p is Node3D or (p as Node3D).global_position.distance_squared_to(cam.global_position) > NEAR * NEAR:
			continue
		var h := p.get_node_or_null(^"HumanModel")
		var s := h.get("skel") as Skeleton3D if h else null
		if s == null:
			continue
		if not _of.has(s):
			_of[s] = _find(s)
		for side: Array in _of[s]:
			for i in (side[0] as PackedInt32Array).size():
				var b: int = side[0][i]
				var now := s.get_bone_pose_rotation(b)
				var rest: Quaternion = side[1][i]
				if absf(now.dot(rest)) < 0.99999:
					s.set_bone_pose_rotation(b, now.slerp(rest, k))
	if _of.size() > 24:
		for s: Variant in _of.keys():
			if not is_instance_valid(s):
				_of.erase(s)

static func _find(s: Skeleton3D) -> Array:
	var out := []
	for side: String in ["l", "r"]:
		var bones := PackedInt32Array()
		var rest: Array[Quaternion] = []
		var hand := s.find_bone("hand_" + side)
		if hand >= 0:
			bones.append(hand)
			rest.append(s.get_bone_rest(hand).basis.get_rotation_quaternion())
		for f: String in BONES:
			for j in 3:
				var b := s.find_bone("%s_%02d_%s" % [f, j + 1, side])
				if b >= 0:
					bones.append(b)
					rest.append(s.get_bone_rest(b).basis.get_rotation_quaternion())
		out.append([bones, rest])
	return out
