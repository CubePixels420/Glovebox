extends Node
# Writes down in log.txt when a car near you loses a part or a window, and what was going on just then. Nothing else.

const NEAR := 12.0

var crash: Node
var glovebox: Node
var _parts := {}          # car -> what's on it
var _panes := -1
var _t := 0.0
var _seat_t := -99.0      # when you last got in or out
var _shut_t := -99.0      # when a door of your car last fell shut
var _key_t := -99.0       # when you last pressed the take off key
var _sat := false
var _doors := {}
var _now := 0.0
var _said := 0

func _me() -> Node3D:
	for p in get_tree().get_nodes_in_group(&"player"):
		if p is Node3D and p.get("remote") != true:
			return p
	return null

func _physics_process(dt: float) -> void:
	_now += dt
	_t -= dt
	if _t > 0.0 or _said > 40:
		return
	_t = 0.1
	var me := _me()
	if me == null:
		return
	var sat: bool = me.get("seat") != null
	if sat != _sat:
		_sat = sat
		_seat_t = _now
	for a: StringName in [&"pick_up", &"grab", &"take_off"]:
		if InputMap.has_action(a) and Input.is_action_pressed(a):
			_key_t = _now
	if Input.is_physical_key_pressed(KEY_F):
		_key_t = _now
	var seen := {}
	for car in get_tree().get_nodes_in_group(&"vehicle"):
		if not car is RigidBody3D or not "mounts" in car or me.global_position.distance_to((car as Node3D).global_position) > NEAR:
			continue
		var on := {}
		for m: Variant in car.get("mounts"):
			if is_instance_valid(m) and m.mounted:
				on[m] = true
		for o: Variant in car.get("openings"):
			if is_instance_valid(o):
				if float(_doors.get(o, 0.0)) > 0.02 and float(o.amount) <= 0.02:
					_shut_t = _now
				_doors[o] = float(o.amount)
		seen[car] = on
		if _parts.has(car):
			for m: Variant in _parts[car]:
				if is_instance_valid(m) and not on.has(m):
					_tell("%s lost its %s" % [car.name, m.title], me, car)
	_parts = seen
	if _doors.size() > 200:
		_doors.clear()
	var glass := get_tree().current_scene.get_node_or_null(^"Glass") if get_tree().current_scene else null
	if glass:
		var n := 0
		for s: Variant in (glass.get("_state") as Dictionary).values():
			n += int((s as Array)[0])
		if n > _panes and _panes >= 0:
			_tell("%d more broken in windows" % (n - _panes), me, null)
		_panes = n

func _ago(at: float) -> String:
	return "%.1f s ago" % (_now - at) if _now - at < 20.0 else "no"

func _tell(what: String, me: Node3D, car: Node3D) -> void:
	_said += 1
	var by := []
	for g: StringName in [&"tld_wheelborg", &"tld_munkas", &"tld_rabbit"]:
		for c in get_tree().get_nodes_in_group(g):
			if c is Node3D and (c as Node3D).global_position.distance_to(me.global_position) < 15.0:
				by.append("%s %.0f m" % [c.name, (c as Node3D).global_position.distance_to(me.global_position)])
	var it := me.get_node_or_null(^"Interactor")
	var held: Variant = it.get("held") if it else null
	var hit: Array = crash.get("last") if crash.get("last") is Array else []
	glovebox.say("%s. Got in or out %s, door shut %s, take off key %s, crash %s, car %.0f km/h, %s, in hand: %s, near: %s" % [what, _ago(_seat_t), _ago(_shut_t), _ago(_key_t),
			"%.0f km/h %s" % [hit[1], _ago(hit[0])] if hit.size() == 2 else "no", (car.linear_velocity as Vector3).length() * 3.6 if car else 0.0,
			("somebody else's" if car.get("_remote") == true else "mine") if car else "", str((held as Node).name) if is_instance_valid(held) else "nothing", by])
