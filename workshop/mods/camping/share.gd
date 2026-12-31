extends Node
# Keeps what its parent looks like the same for everybody and in the save. The parent has take(state, at_once) and state().

var _until := 0
var _born := 0

func _init() -> void:
	name = "Share"

func _enter_tree() -> void:
	add_to_group(&"saveable")
	add_to_group(&"net_sync")
	_born = Time.get_ticks_msec()

# Call it after changing something here: tells the others right away, and doesn't listen to older news for a moment.
func tell() -> void:
	_until = Time.get_ticks_msec() + 1500
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		_now.rpc(get_parent().call("state"))

@rpc("any_peer", "call_remote", "reliable")
func _now(s: Array) -> void:
	if _fine(s):
		_until = Time.get_ticks_msec() + 1000
		get_parent().call("take", s, false)

# [on, where in the world, which way], and a carpet also says [.., how wide, how long, on which car]
static func _fine(s: Array) -> bool:
	if not (s.size() in [3, 6] and s[0] is bool and s[1] is Vector3 and (s[1] as Vector3).is_finite() and s[2] is float and is_finite(s[2])):
		return false
	return s.size() == 3 or s[3] is float and s[4] is float and s[3] >= 0.3 and s[4] >= 0.3 and s[3] <= 5.2 and s[4] <= 5.2 and s[5] is String

func save_data() -> Dictionary:
	return { state = get_parent().call("state") }

func load_data(d: Dictionary) -> void:
	var s: Variant = d.get("state")
	if s is Array and _fine(s):
		get_parent().call("take", s, true)

func get_net_state() -> Array:
	return get_parent().call("state")

func apply_net_state(s: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() > _until and _fine(s):
		get_parent().call("take", s, Time.get_ticks_msec() - _born < 3000)      # somebody who just joined sees it as it is
