extends "res://addons/tld_items/tld_radio.gd"
# The game's radio, with your own music below the lowest station. Tune all the way down, wait a moment, and keep scrolling: every step is
# the next song. Up is the one before, and up past the first one is the normal radio again.

const REST := 350            # ms at the bottom before the music starts, so that you don't fall into it
const STEP := 220            # ms between two songs

var tape := {}               # what's on: { who, id, title, at, many, next, start }. Empty when it's the normal radio
var _bottom := 0
var _stepped := 0
var _pull := 0.0
var _playing := ""
var _told := 0
var _sent := 0
var _quiet := 0

func _enter_tree() -> void:
	super()
	add_to_group(&"glovebox_radio")

func _make_controls() -> void:
	super()
	var h := Knobs.new()
	h.name = "Knobs"
	h.radio = self
	add_child(h)

# On some cars the radio's own box covers its knobs, and then all you could do was take it out. When you aim at the radio and look at
# a knob, it's the knob.
class Knobs extends Node3D:
	const WIDE := 0.024
	var radio: Node
	var vehicle: Node = null         # what you get
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, dir: Vector3, _most: float) -> float:
		vehicle = null
		var car := radio.get_parent()
		if car == null or not car.has_method("aim_of") or global_position.distance_squared_to(from) > 16.0 and (car as Node3D).global_position.distance_squared_to(from) > 36.0:
			return INF
		var best := WIDE
		var t := INF
		for k: Node in radio.get_children():
			if not k is Node3D or not "what" in k:
				continue
			var to := (k as Node3D).global_position - from
			var along := to.dot(dir)
			var off := (to - dir * along).length()
			if along > 0.05 and along < 2.4 and off < best:
				best = off
				t = along
				vehicle = k
		if vehicle == null:
			return INF
		for p: Node in get_tree().get_nodes_in_group(&"player"):
			if p.get("remote") == true or not p is Node3D:
				continue
			var a: Dictionary = car.call("aim_of", p)
			var all: Variant = car.get("mounts")
			if a.get("kind", "") == "part" and all is Array and int(a.index) < all.size() and is_same(all[int(a.index)], radio.get("mount")):
				return t
		vehicle = null
		return INF

func _music() -> Node:
	return get_node_or_null(^"/root/Glovebox/subwoofer/Music")

static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func turn_control(what: String, amount: float, notch: bool) -> void:
	if what != "Tune" or not _on_car() or _music() == null:
		super(what, amount, notch)
		return
	var ms := Time.get_ticks_msec()
	if not tape.is_empty() or dial <= 0.0001 and amount < 0.0 and volume > 0:
		var by := 0
		if notch:
			by = -int(signf(amount))
		else:
			_pull += amount
			if absf(_pull) > 0.10:
				by = -int(signf(_pull))
				_pull = 0.0
		if by == 0 or ms - _stepped < STEP or tape.is_empty() and ms - _bottom < REST:
			if tape.is_empty() and notch and ms - _bottom < REST:
				_bottom = ms       # still scrolling: wait until you've stopped
			return
		_stepped = ms
		_skip(by)
		return
	super(what, amount, notch)
	if dial <= 0.0001:
		_bottom = ms

func aim_value(what: String) -> String:
	if what != "Tune" or tape.is_empty():
		return super(what)
	var s := "My music %d/%d: %s" % [int(tape.at) + 1, int(tape.many), tape.title]
	var m := _music()
	if m and _playing == "" and on:
		var p: float = m.call("progress", tape.id)
		s += "  (can't be played)" if m.call("bad", tape.id) else "  (%d%%)" % roundi(p * 100.0) if p > 0.0 else "  (loading)"
	return s

# ---------- which song ----------

func _skip(by: int) -> void:
	var m := _music()
	if tape.is_empty():
		_start(0)
	elif int(tape.who) == int(m.call("me")):
		_start(int(tape.at) + by)
	elif int(tape.at) + by < 0:
		_put({})
	elif _online():
		_please.rpc_id(int(tape.who), by)       # it's their music

@rpc("any_peer", "call_remote", "reliable")
func _please(by: int) -> void:
	if not tape.is_empty() and int(tape.who) == int(_music().call("me")) and absi(by) == 1:
		_start(int(tape.at) + by)

func _start(i: int) -> void:
	var m := _music()
	var l: Array = m.call("list")
	if l.is_empty():
		if Time.get_ticks_msec() - _told > 4000:
			_told = Time.get_ticks_msec()
			get_node(^"/root/Core").call("toast", "Your music folder is empty. Put mp3, ogg or wav files in glovebox/music in the game's folder.")
		return
	if i < 0:
		_put({})
		return
	i = posmod(i, l.size())
	_put({ who = m.call("me"), id = l[i][0], title = l[i][2], at = i, many = l.size(), next = l[(i + 1) % l.size()][0], start = _now() })

func _put(t: Dictionary) -> void:
	_local_until = Time.get_ticks_msec() + 1500
	_change_tape(t)
	_click()
	if _online():
		_tape_all.rpc(_pack())

func _change_tape(t: Dictionary) -> void:
	if t.is_empty():
		_ch.stop()
		dial = 0.0
		_bottom = Time.get_ticks_msec()
	if t.is_empty() or tape.is_empty() or t.id != tape.id:
		_playing = ""
		_ch_path = ""
	tape = t

# Sent as how far the song is, because every computer has its own clock.
func _pack() -> Array:
	return [] if tape.is_empty() else [tape.who, tape.id, tape.title, tape.at, tape.many, tape.next, snappedf(_now() - float(tape.start), 0.01)]

func _unpack(a: Array, age: float) -> void:
	if a.is_empty():
		if not tape.is_empty():
			_change_tape({})
		return
	if a.size() != 7 or not (a[0] is int and a[1] is String and a[2] is String and a[3] is int and a[4] is int and a[5] is String and (a[6] is float or a[6] is int)) or not is_finite(float(a[6])):
		return
	var t := { who = a[0], id = (a[1] as String).left(40), title = (a[2] as String).left(60), at = a[3], many = a[4], next = (a[5] as String).left(40), start = _now() - float(a[6]) - age }
	if not tape.is_empty() and t.id == tape.id and absf(float(t.start) - float(tape.start)) < 0.35:
		t.start = tape.start       # close enough, don't make it jump
	_change_tape(t)

@rpc("any_peer", "call_remote", "reliable")
func _tape_all(a: Array) -> void:
	_local_until = Time.get_ticks_msec() + 700
	_unpack(a, 0.05)

func get_net_state() -> Array:
	var s := super()
	s.append(_pack())
	return s

func apply_net_state(state: Array, age := 0.0) -> void:
	if Time.get_ticks_msec() < _local_until:
		return
	super(state, age)
	if state.size() > 8 and state[8] is Array:
		_unpack(state[8], age)

# ---------- playing ----------

func _process(dt: float) -> void:
	if tape.is_empty() or not on or _music() == null:
		if _playing != "":
			_playing = ""
			_ch.stop()
			_ch_path = ""
		super(dt)
		return
	_move_pointer()
	if mount and is_instance_valid(mount):
		for p: AudioStreamPlayer3D in [_ch, _ch2, _static]:
			p.global_position = mount.global_position
	if _scale and not _scale_lit and is_instance_valid(_scale):
		_scale_lit = true
		_scale.material_override = _scale_on
	for p: AudioStreamPlayer3D in [_ch2, _static]:
		if p.playing:
			p.stop()
	station = -1
	_heard = ""
	var m := _music()
	var mine: bool = int(tape.who) == int(m.call("me"))
	if not mine and m.call("online") and not (get_node(^"/root/Net").get("players") as Dictionary).has(int(tape.who)):
		_change_tape({})       # they've left, and their music with them
		return
	var at := _now() - float(tape.start)
	var s: AudioStream = m.call("song", tape.id, int(tape.who), at)
	if s == null:
		if mine:
			tape.start = _now()          # it begins when it's been read
			if m.call("bad", tape.id):
				_quiet += 1
				if _quiet > 90:          # not a real song: on to the next
					_quiet = 0
					_start(int(tape.at) + 1)
		if _ch.playing:
			_ch.stop()
		return
	_quiet = 0
	if at >= s.get_length():
		if mine:
			_start(int(tape.at) + 1)
		elif _ch.playing:
			_ch.stop()
		return
	if _playing != tape.id or not _ch.playing or not is_same(_ch.stream, s) or absf(_ch.get_playback_position() - at) > 1.0:
		_ch.stream = s
		_ch.play(maxf(at, 0.0))
		if _playing != tape.id and mine and _online():
			_tape_all.rpc(_pack())
		_playing = tape.id
	_level(_ch, float(volume) / float(VOLUME_STEPS))
	if at > 4.0 and str(tape.next) != "":
		m.call("song", tape.next, int(tape.who))       # so the next one is there in time
