extends Node3D
# The panel on his shoulder: a red button that makes him stop or drive on, a dial for how fast he goes, and one to turn around.
# In a helicopter he always flies flat out, and the dial says how high.
# Shared with the other players and saved with the car.

const SLOW := 10.0
const FAST := 200.0
const FLAT_OUT := 210.0      # past the end of the scale: as fast as the tyres hold
const Wings := preload("wings.gd")
const CLICK := "res://assets/items/cars/_shared/loff02.ogg"

var pilot: Node3D
var vehicle: Node:           # what the player ends up aiming at
	get: return self
var halted := false
var touched := false        # somebody has pressed the button
var turns := 0               # how often he was told to turn around
var speed := 0.0             # km/h; 0: the speed from the settings
var high := 0.0              # metres over the ground, for a helicopter. 0: nobody has turned it yet
var calls := -1              # stops at buildings: 1 yes, 0 no, -1 nobody has pressed it and the settings count
var _what := ""
var _until := 0
var _moved := 0.0
var _dial := false

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _here() -> bool:
	return pilot.rig != null and pilot.rig.fine()

func limit() -> float:
	return speed if speed > 0.0 else float(pilot.mod.speed)

func flies() -> bool:
	return pilot.wings != null

# Does he stop at buildings, and for how many seconds?
func calls_in() -> bool:
	return calls == 1 or calls < 0 and float(pilot.mod.wait) > 0.0

func wait() -> float:
	return float(pilot.mod.wait) if float(pilot.mod.wait) > 0.0 else 60.0

func metres() -> float:
	return high if high > 0.0 else Wings.START

# How far the dial is turned, 0 to 1. Low down a turn does less, because there it matters more.
func _turned() -> float:
	return sqrt(inverse_lerp(Wings.LOW, Wings.HIGH, metres())) if flies() else inverse_lerp(SLOW, FLAT_OUT, limit())

# What he aims for on a straight, km/h.
func aim() -> float:
	return 2000.0 if limit() > FAST + 1.0 else limit()

# How much of the grip he uses: 0 is a gentle driver, 1 is all of it.
func eager() -> float:
	return clampf((limit() - 60.0) / 120.0, 0.0, 1.0)

func _process(_dt: float) -> void:
	if _here():
		pilot.rig.show_stops(calls_in() and not flies())
		(pilot.rig.part.Dial as Node3D).set_meta(&"turn", Basis((pilot.rig.rest.Dial as Transform3D).basis.inverse() * Vector3(0.6157, 0.788, 0), -deg_to_rad(lerpf(-45.0, 225.0, _turned()) - 90.0)))

func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	_what = ""
	if not is_inside_tree() or not _here():
		return INF
	var best := INF
	for n: String in ["Button", "Dial", "Turn", "Stops"]:
		if not pilot.rig.part.has(n) or n == "Stops" and flies():
			continue
		var at: Vector3 = (pilot.rig.part[n] as Node3D).global_position
		var along := (at - from).dot(dir)
		if along < 0.05 or along > minf(most + 0.12, 2.2):
			continue
		var off := at.distance_to(from + dir * along)
		if off < 0.045 and off < best:
			best = off
			_what = n
			global_position = at
	return (global_position - from).dot(dir) if _what != "" else INF

func can_interact(_by: Node) -> bool:
	return _what != ""

func get_interact_text() -> String:
	if _what == "Dial":
		return "Height over the ground (scroll, or hold and move)" if flies() else "Speed (scroll, or hold and move)"
	if _what == "Turn":
		return "Turn around"
	if _what == "Stops":
		return "Drive past the buildings" if calls_in() else "Stop at buildings"
	if flies():
		return "Fly on" if halted else "Land"
	return "Drive on" if halted else "Stop"

func get_aim_value() -> String:
	if _what == "Dial" and flies():
		return "%d m" % roundi(metres())
	return "" if _what != "Dial" else "Flat out" if limit() > FAST + 1.0 else "%d km/h" % roundi(limit())

func wants_drag() -> bool:
	return _dial

func takes_wheel() -> bool:
	return _what == "Dial"

func use_press(_by: Node) -> void:
	_moved = 0.0
	_dial = _what == "Dial"
	_claim()
	if _what == "Turn":
		turns += 1
		_click()
	elif _what == "Stops":
		calls = 0 if calls_in() else 1
		_click()
	elif not _dial:
		halted = not halted
		touched = true
		_click()

func use_drag(look: Vector2, _by: Node) -> void:
	_moved += absf(look.x) + absf(look.y)
	if flies():
		var to := clampf(_turned() + (look.x - look.y) * 0.45, 0.0, 1.0)
		_set_height(lerpf(Wings.LOW, Wings.HIGH, to * to))
		return
	_set_speed(limit() + (look.x - look.y) * 90.0)

func use_release(_by: Node, _tap: bool) -> void:
	if _dial and flies():
		_set_height(roundf(metres()))
	elif _dial and speed > 0.0:
		_set_speed(roundf(speed / 5.0) * 5.0)
	_dial = false

func hand_target(_by: Node) -> Array:
	return [self, Vector3.ZERO]

func _unhandled_input(event: InputEvent) -> void:
	if _what != "Dial" or not event is InputEventMouseButton:
		return
	var s := InputSetup.scroll(event)
	if s == 0 or not Core.mouse_should_be_captured() or not _looked_at():
		return
	if flies():
		var step := 5.0 if metres() + s < 50.0 else 10.0 if metres() + s < 150.0 else 25.0
		_set_height((roundf(metres() / step) + s) * step)
	else:
		_set_speed(roundf(limit() / 5.0) * 5.0 + 5.0 * float(s))
	_click()
	get_viewport().set_input_as_handled()

func _looked_at() -> bool:
	for p in get_tree().get_nodes_in_group(&"player"):
		for c in p.get_children():
			if "target" in c and c.has_signal(&"target_changed") and is_same(c.get("target"), self):
				return true
	return false

func _set_speed(v: float) -> void:
	_claim()
	speed = clampf(v, SLOW, FLAT_OUT)

func _set_height(v: float) -> void:
	_claim()
	high = clampf(v, Wings.LOW, Wings.HIGH)

func _click() -> void:
	if ResourceLoader.exists(CLICK):
		var p := AudioStreamPlayer3D.new()
		p.stream = load(CLICK)
		p.max_distance = 12.0
		p.pitch_scale = 1.3
		add_child(p)
		p.finished.connect(p.queue_free)
		p.play()

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func save_data() -> Dictionary:
	var there: bool = pilot.place.mounted
	return { halted = halted, speed = speed, high = high, calls = calls, touched = touched, there = there } if there or touched or speed > 0.0 or high > 0.0 or calls >= 0 else {}

func load_data(d: Dictionary) -> void:
	halted = bool(d.get("halted", false))
	touched = d.get("touched", true) == true
	speed = float(d.get("speed", 0.0))
	if d.get("there", false) == true:
		_back.call_deferred()
	_take_height(d.get("high", 0.0))
	_take_calls(d.get("calls", -1))

# A car gets its parts back before his place is in it, so he looks after that himself.
func _back() -> void:
	var car: Node = pilot.car
	var i: int = (car.get("mounts") as Array).find(pilot.place)
	var net := get_node_or_null(^"/root/Net")
	if i < 0 or pilot.place.mounted or not car.has_method("_change_mount") or net and bool(net.call("is_online")) and not bool(net.call("is_server")):
		return
	car.call("_change_mount", i, true, pilot.place.part_color, str((pilot.place.get_script() as GDScript).call("data").source))

func _take_height(v: Variant) -> void:
	if v is float or v is int:
		high = clampf(float(v), Wings.LOW, Wings.HIGH) if float(v) > 0.0 else 0.0

func _take_calls(v: Variant) -> void:
	if v is int or v is float:
		calls = clampi(int(v), -1, 1)

func get_net_state() -> Array:
	return [halted, roundf(speed), turns, roundf(high), calls]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() < 2 or Time.get_ticks_msec() < _until:
		return
	halted = bool(state[0])
	touched = true
	speed = float(state[1])
	if state.size() > 2:
		turns = int(state[2])
	if state.size() > 3:
		_take_height(state[3])
	if state.size() > 4:
		_take_calls(state[4])
