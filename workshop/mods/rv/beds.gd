extends Node
# Lying in the beds. A bed is a seat of the RV that is turned on its back, so getting in, sleeping, driving along and the
# other players seeing it all work like any seat. This stretches out whoever lies in one.

var car: Node3D
var first := 9               # the seats from here on are beds
var _t := 0.0
var _was := -1.0             # how long he had been up when he lay down, or -1
var _up_s := 0.0

func _ready() -> void:
	process_priority = 1003  # after the game has bent the legs for sitting

# In a bed you can always sleep: hold the game's own key for it. Elsewhere the game wants you to be tired first.
func _sleepy(occ: Array, dt: float) -> void:
	var lying := false
	for i in range(first, occ.size()):
		var who: Variant = occ[i]
		lying = lying or is_instance_valid(who) and (who as Node).is_in_group(&"player") and (who as Node).get("remote") != true
	if not lying and _was < 0.0:
		return
	var scene := get_tree().current_scene
	var needs := scene.get_node_or_null(^"Needs") if scene else null
	var sleep := scene.get_node_or_null(^"Sleep") if scene else null
	if needs == null or sleep == null or needs.get("awake") == null or sleep.get_script() == null:
		return
	var tired: float = (sleep.get_script() as Script).get_script_constant_map().get("TIRED_AFTER", 840.0)
	var now := float(needs.get("awake"))
	if lying:
		if sleep.has_method("is_asleep") and sleep.call("is_asleep"):
			return
		if now < tired:                      # just lay down, or just woke up
			_was = now
			_up_s = 0.0
			needs.set("awake", tired + 1.0)
		_up_s += dt
	else:
		if now >= tired:
			needs.set("awake", _was + _up_s)
		_was = -1.0

func _process(dt: float) -> void:
	_t += dt
	var occ: Array = car.get("occupants")
	_sleepy(occ, dt)
	for i in range(first, occ.size()):
		var who: Variant = occ[i]
		if not is_instance_valid(who):
			continue
		# The bunk is right above the driver's seat, the legs must not go looking for the pedals.
		var legs := car.get_node_or_null(^"Legs")
		if legs and legs.get("_sits") is Dictionary:
			(legs.get("_sits") as Dictionary)[i] = null
		var body := (who as Node).get_node_or_null(^"HumanModel")
		if body == null or body.get("skel") == null:
			continue
		var breath := sin(_t * 1.5 + i) * 0.012
		for s: String in ["l", "r"]:
			var x := 1.0 if s == "l" else -1.0
			body.call("_rot", "thigh_" + s, Basis(Vector3.RIGHT, -0.03) * Basis(Vector3.BACK, x * 0.05))
			body.call("_rot", "calf_" + s, Basis(Vector3.RIGHT, 0.06))
			body.call("_rot", "foot_" + s, Basis(Vector3.RIGHT, 0.55) * Basis(Vector3.UP, x * 0.25))
		# Hands on the belly, unless they hold something.
		var busy: Variant = body.get("_ik_w")
		for k in 2:
			if busy is Array and float(busy[k]) > 0.05:
				continue
			var s := "l" if k == 0 else "r"
			var x := 1.0 if k == 0 else -1.0
			body.call("_limb_ik", "upperarm_" + s, "lowerarm_" + s, "hand_" + s, Vector3(x * 0.10, 1.03 + k * 0.06, 0.055 + breath), Vector3(x * 0.8, 1.05, -0.35), 1.0, false)
