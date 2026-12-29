extends Node3D
# One of these is on every car. It knows how high every wheel with an air bag should be, moves them there slowly, and shares and saves it.

const Bag := preload("bag.gd")
const DIR := "res://glovebox/mods/air-lift/"
const MOST := 0.5            # metres
const RATE := 0.20           # metres a second

var car: RigidBody3D
var bags: Array = []         # one for every wheel, also where there's none on
var want := PackedFloat32Array()
var _until := 0
var _pump: AudioStreamPlayer3D
var _hiss: AudioStreamPlayer3D
var _on := false
var _off := false            # being taken off, once the car is down
static var _sounds := {}

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	car = get_parent()
	for w: Node in (car.get("mounts") as Array).duplicate():
		if w is VehicleWheel and (w as VehicleWheel).radius > 0.15:
			var b := Bag.fit(car, w)
			b.set("gone", _gone)
			bags.append(b)
	want.resize(bags.size())

func has_any() -> bool:
	return bags.any(func(b: Node) -> bool: return b.mounted)

func has_all() -> bool:
	return not bags.is_empty() and bags.all(func(b: Node) -> bool: return b.mounted)

func _gone(b: Node) -> void:
	want[bags.find(b)] = 0.0

# ---------- which wheels ----------

# The choices on the remote: [name, wheels].
func groups() -> Array:
	var mid := 0.0
	for b: Node in bags:
		mid += b.wheel.mount.z / bags.size()
	var out := [["ALL", []], ["FRONT", []], ["BACK", []], ["LEFT", []], ["RIGHT", []]]
	var one := []
	var count := {}
	for i in bags.size():
		var b: Node = bags[i]
		if not b.mounted:
			continue
		var front: bool = b.wheel.mount.z < mid
		var left: bool = b.side < 0.0
		out[0][1].append(i)
		out[1 if front else 2][1].append(i)
		out[3 if left else 4][1].append(i)
		var n := ("FRONT " if front else "BACK ") + ("LEFT" if left else "RIGHT")
		count[n] = int(count.get(n, 0)) + 1
		one.append([n if count[n] == 1 else "%s %d" % [n, count[n]], [i]])
	out = out.filter(func(g: Array) -> bool: return not g[1].is_empty())
	return out + one if one.size() > 1 else [["ALL", one[0][1]]] if one.size() == 1 else []

func height(which: Array) -> float:
	var h := 0.0
	for i: int in which:
		h += want[i] / which.size()
	return h

func move(which: Array, by: float) -> void:
	_claim()
	for i: int in which:
		want[i] = clampf(want[i] + by, 0.0, MOST)

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

# ---------- moving ----------

func _physics_process(dt: float) -> void:
	var goes := 0.0
	for i in bags.size():
		var b: Node = bags[i]
		var to: float = want[i] if b.mounted else 0.0
		if absf(b.up - to) > 0.0005:
			goes += to - b.up
			b.lift(move_toward(b.up, to, RATE * 1.3 * dt))
	if goes != 0.0 and car.sleeping and car.get("_remote") != true:
		car.sleeping = false
	_noise(goes)
	if _off and goes == 0.0:
		_off = false
		_change(false)

func _noise(goes: float) -> void:
	if goes == 0.0 and not _on:
		return
	_on = goes != 0.0
	if _pump == null:
		_pump = _player("pump.wav")
		_hiss = _player("hiss.wav")
	for p: Array in [[_pump, goes > 0.001], [_hiss, goes < -0.001]]:
		if p[1] and not p[0].playing:
			p[0].play()
		elif not p[1] and p[0].playing:
			p[0].stop()

func _player(file: String) -> AudioStreamPlayer3D:
	if not _sounds.has(file):
		var s := AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes(DIR + file))
		if s:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_end = int(s.get_length() * s.mix_rate)
		_sounds[file] = s
	var p := AudioStreamPlayer3D.new()
	p.stream = _sounds[file]
	p.max_distance = 40.0
	p.unit_size = 5.0
	p.volume_db = -6.0
	add_child(p)
	return p

# ---------- putting it on without tools ----------

# Whoever the car belongs to makes the change, and the game tells everyone.
func put(on: bool) -> void:
	if car.get("_remote") == true:
		_put.rpc_id(int(car.call("_owner_id")) if car.has_method("_owner_id") else 1, on)
	else:
		_put(on)

@rpc("any_peer", "call_remote", "reliable")
func _put(on: bool) -> void:
	if car.get("_remote") == true:
		return
	_off = false
	if on:
		_change(true)
	else:
		_claim()
		want.fill(0.0)
		_off = true

func _change(on: bool) -> void:
	var list: Array = car.get("mounts")
	for b: Node in bags:
		if b.mounted != on:
			car.call("_change_mount", list.find(b), on, Color.WHITE, str(Bag.data().source))

# ---------- shared and saved ----------

func save_data() -> Dictionary:
	return { want = Array(want).map(func(h: float) -> float: return snappedf(h, 0.001)) } if has_any() else {}

func load_data(d: Dictionary) -> void:
	var l: Variant = d.get("want", [])
	if l is Array:
		_take(l)
		for i in bags.size():
			if bags[i].mounted:
				bags[i].lift(want[i])

func get_net_state() -> Array:
	return Array(want).map(func(h: float) -> float: return snappedf(h, 0.005))

func apply_net_state(state: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() >= _until:
		_take(state)

func _take(l: Array) -> void:
	for i in mini(l.size(), want.size()):
		if l[i] is float or l[i] is int:
			want[i] = clampf(float(l[i]), 0.0, MOST)
