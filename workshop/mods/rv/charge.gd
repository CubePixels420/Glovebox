extends Node
# The part of the fire extinguisher that's saved and shared: how much is left, and whether somebody is spraying which way.

var left := 1.0
var on := false
var dir := Vector3.FORWARD
var mine := false            # it's in the hands of the player here
var fresh := 0               # until when the last news from another player counts

func _enter_tree() -> void:
	add_to_group(&"saveable")
	add_to_group(&"net_sync")

func set_spray(now: bool, way: Vector3) -> void:
	if now or on:
		for c in get_children():
			if c.has_method("take_control"):
				c.call("take_control")
	on = now
	dir = way

func save_data() -> Dictionary:
	return { left = snappedf(left, 0.001) }

func load_data(d: Dictionary) -> void:
	left = clampf(float(d.get("left", 1.0)), 0.0, 1.0)

func get_net_state() -> Array:
	return [snappedf(left, 0.01), on, dir.snapped(Vector3.ONE * 0.02), Time.get_ticks_msec() / 200 if on else 0]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() < 3 or mine:
		return
	left = float(state[0])
	on = bool(state[1])
	dir = (state[2] as Vector3).normalized() if (state[2] as Vector3).length() > 0.1 else Vector3.FORWARD
	fresh = Time.get_ticks_msec() + 1500
