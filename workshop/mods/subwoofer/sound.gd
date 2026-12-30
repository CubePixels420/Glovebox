extends Node
# Looks at which boxes and amplifiers are in which car, wires them up and plays the car's radio through them, only the low part.
# Every box needs an amplifier in the same car, and the car needs its battery.

const Look := preload("look.gd")
const GROUP := &"glovebox_sub"
const BUS := &"GloveboxSub"
const THIN := &"GloveboxSubRadio"
const RADIOS := &"glovebox_radio"
const ALL := &"GloveboxCarAudio"
const RATTLE := -3.0
const LOUDER := 9.0          # dB over the radio with the gain all the way up, before the amplifier on the bus

var _t := 0.0
var _links: Array = []       # { box, amp, car, player, wires, was }
var _phase := 0.0
var _high: AudioEffectHighPassFilter
var _push: AudioEffectAmplify
var _dirt: AudioEffectDistortion
var _soft: AudioEffectDistortion
var _top: AudioEffectHardLimiter
var _low: AudioEffectLowPassFilter
var _amp: AudioEffectAmplify
var _growl: AudioEffectDistortion
var _stop: AudioEffectHardLimiter
var _duck: AudioEffectAmplify
var _noise: AudioStream
var _hits := 0.0             # the bass right now, quick up and a bit slower down

func _ready() -> void:
	if AudioServer.get_bus_index(BUS) >= 0:
		return
	# Every car radio goes through THIN: up there it gets louder than the game lets it, and with a subwoofer in the car it leaves the
	# bass to it. Both at once would eat each other up.
	var both := _bus(ALL)
	_soft = AudioEffectDistortion.new()
	_soft.mode = AudioEffectDistortion.MODE_WAVESHAPE
	_soft.keep_hf_hz = 16000.0
	AudioServer.add_bus_effect(both, _soft)
	AudioServer.set_bus_effect_enabled(both, 0, false)
	_top = AudioEffectHardLimiter.new()    # and together they never go over the top
	_top.ceiling_db = -0.4
	_top.release = 0.06
	AudioServer.add_bus_effect(both, _top)
	var t := _bus(THIN, ALL)
	_high = AudioEffectHighPassFilter.new()
	_high.cutoff_hz = 20.0
	_high.resonance = 0.7
	_high.db = AudioEffectFilter.FILTER_12DB
	AudioServer.add_bus_effect(t, _high)
	_push = AudioEffectAmplify.new()
	AudioServer.add_bus_effect(t, _push)
	_dirt = AudioEffectDistortion.new()
	_dirt.mode = AudioEffectDistortion.MODE_WAVESHAPE
	_dirt.keep_hf_hz = 16000.0
	AudioServer.add_bus_effect(t, _dirt)
	AudioServer.set_bus_effect_enabled(t, 2, false)
	var i := _bus(BUS, ALL)
	_low = AudioEffectLowPassFilter.new()
	_low.cutoff_hz = 92.0
	_low.resonance = 0.7
	_low.db = AudioEffectFilter.FILTER_24DB
	AudioServer.add_bus_effect(i, _low)
	var hump := AudioEffectEQ6.new()       # a ported box is loudest just above where it's tuned
	hump.set_band_gain_db(0, 3.0)
	hump.set_band_gain_db(1, 4.0)
	AudioServer.add_bus_effect(i, hump)
	_amp = AudioEffectAmplify.new()
	AudioServer.add_bus_effect(i, _amp)
	_growl = AudioEffectDistortion.new()   # driven too hard, the cone can't follow any more: that growl is what makes it sound huge
	_growl.mode = AudioEffectDistortion.MODE_WAVESHAPE
	_growl.keep_hf_hz = 16000.0
	AudioServer.add_bus_effect(i, _growl)
	AudioServer.set_bus_effect_enabled(i, 3, false)
	var round_off := AudioEffectLowPassFilter.new()
	round_off.cutoff_hz = 420.0
	round_off.resonance = 0.5
	round_off.db = AudioEffectFilter.FILTER_12DB
	AudioServer.add_bus_effect(i, round_off)
	_stop = AudioEffectHardLimiter.new()
	AudioServer.add_bus_effect(i, _stop)
	# In a car with the radio on full you hardly hear the engine.
	var fx := AudioServer.get_bus_index(&"Effects")
	if fx >= 0:
		_duck = AudioEffectAmplify.new()
		AudioServer.add_bus_effect(fx, _duck)

func _bus(n: StringName, to := &"Music") -> int:
	var i := AudioServer.bus_count
	AudioServer.add_bus(i)
	AudioServer.set_bus_name(i, n)
	AudioServer.set_bus_send(i, to if AudioServer.get_bus_index(to) >= 0 else &"Master")
	return i

# How everything is set, by the car whose radio you hear best.
func _mix(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var best: Node = null
	var near := 60.0
	if cam:
		for r: Node in get_tree().get_nodes_in_group(RADIOS):
			var ch: Variant = r.get("_ch")
			if r.get("on") == true and is_instance_valid(ch) and r.get("volume") is int and int(r.get("volume")) > 0:
				var d := (ch as Node3D).global_position.distance_to(cam.global_position)
				if d < near:
					near = d
					best = r
	var loud := smoothstep(0.45, 1.0, float(best.get("volume")) / 10.0) if best else 0.0
	var gain := -1.0
	for l: Dictionary in _links:
		if best and is_same(l.radio, best.get("_ch")) and is_instance_valid(l.amp):
			gain = maxf(gain, float(l.amp.gain))
	var full := smoothstep(0.55, 1.0, gain)
	var k := 1.0 - exp(-dt * 6.0)
	var g := clampf(gain, 0.0, 1.0)
	_high.cutoff_hz = 20.0 if gain < 0.0 else lerpf(100.0, 150.0, full)
	_push.volume_db = lerpf(_push.volume_db, 3.0 * loud - 6.5 * full, k)
	_dirt.drive = 0.22 * loud + 0.33 * full
	AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index(THIN), 2, _dirt.drive > 0.02)
	_soft.drive = 0.45 * clampf(gain * 1.3, 0.0, 1.0)
	AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index(ALL), 0, _soft.drive > 0.02)
	_low.cutoff_hz = lerpf(92.0, 140.0, full)
	_amp.volume_db = lerpf(-2.0, 16.0, g)
	_growl.drive = lerpf(0.0, 0.8, full)
	AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index(BUS), 3, full > 0.02)
	_stop.ceiling_db = lerpf(-9.0, -0.5, g)
	if _duck:
		var inside := 1.0 - smoothstep(2.0, 7.0, near)
		_duck.volume_db = lerpf(_duck.volume_db, -(9.0 * loud + 5.0 * full) * inside, k)

# The car something is in: stuck to it, lying in its trunk, or just inside its shape.
func car_of(b: Node3D) -> Node3D:
	var on: Variant = b
	for i in 4:
		var next: Variant = null
		for m: StringName in [&"attached_to", &"parked_in"]:
			if (on as Node).has_meta(m):
				next = (on as Node).get_meta(m)
				break
		if not is_instance_valid(next):
			break
		if (next as Node).is_in_group(&"vehicle"):
			return next as Node3D
		on = next
	if b.has_meta(&"carried_by"):
		return null
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var v := c as Node3D
		if v == null or v.global_position.distance_squared_to(b.global_position) > 150.0 or not c.get("_body_box") is AABB:
			continue
		if (c.get("_body_box") as AABB).grow(0.15).has_point(v.global_transform.affine_inverse() * b.to_global(Vector3(0, 0.05, 0))):
			return v
	return null

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.4
		_wire()
	var i := AudioServer.get_bus_index(BUS)
	var peak := clampf(db_to_linear(maxf(AudioServer.get_bus_peak_volume_left_db(i, 0), AudioServer.get_bus_peak_volume_right_db(i, 0))), 0.0, 1.0)
	_hits = maxf(peak, _hits - dt * 5.0)
	if _amp:
		_mix(dt)
	_phase = fmod(_phase + dt * 47.0 * TAU, TAU * 1000.0)
	for l: Dictionary in _links:
		if is_instance_valid(l.box) and is_instance_valid(l.amp) and is_instance_valid(l.car):
			_play(l, peak)

func _wire() -> void:
	for r: Node in get_tree().get_nodes_in_group(RADIOS):
		if r.has_meta(&"glovebox_bus") or r.get_parent() == null or not r.get_parent().is_in_group(&"vehicle") or bool(r.call("_in_menu")):
			continue
		r.set_meta(&"glovebox_bus", true)
		for n: String in ["_ch", "_ch2", "_static"]:
			var p := r.get(n) as AudioStreamPlayer3D
			if p:
				p.bus = THIN
	var boxes := {}
	var amps := {}
	for t: Node in get_tree().get_nodes_in_group(GROUP):
		var k := str(t.get("kind"))
		if k == "sub" or k == "box" and t.get("loaded") != true or not (t as Node3D).is_visible_in_tree():
			continue
		var c := car_of(t as Node3D)
		if c == null:
			if k == "amp":
				t.call("light", false, 0.0)
			continue
		var into := boxes if k == "box" else amps
		if not into.has(c):
			into[c] = []
		into[c].append(t)
	for c: Node in amps:
		var on := not c.has_method("has_power") or bool(c.call("has_power"))
		for a: Node in amps[c]:
			a.call("light", on, 0.0)
	var keep: Array = []
	for c: Node in boxes:
		if not amps.has(c):
			continue
		for i in boxes[c].size():
			var b: Node3D = boxes[c][i]
			var a: Node3D = amps[c][i % amps[c].size()]
			var l: Dictionary = {}
			for o: Dictionary in _links:
				if is_same(o.box, b) and is_same(o.amp, a) and is_same(o.car, c):
					l = o
			if l.is_empty():
				l = { box = b, amp = a, car = c, player = null, wires = [], was = Transform3D(), sync = 0.0, radio = null, rattle = null, lid = null, parts = [] }
			_cables(l)
			keep.append(l)
	for o: Dictionary in _links:
		if not keep.any(func(k: Dictionary) -> bool: return is_same(k, o)):
			_drop(o)
	_links = keep

func _drop(l: Dictionary) -> void:
	for n: Variant in [l.player, l.rattle] + l.wires:
		if is_instance_valid(n):
			n.queue_free()
	_thin(l, null)
	_still(l)
	if is_instance_valid(l.box) and is_instance_valid(l.box.cone):
		l.box.cone.position = Vector3.ZERO

# Two wires from the amplifier to the box, drawn again when one of them has moved.
func _cables(l: Dictionary) -> void:
	var rel: Transform3D = (l.box as Node3D).global_transform.affine_inverse() * (l.amp as Node3D).global_transform
	if not l.wires.is_empty() and rel.origin.distance_to((l.was as Transform3D).origin) < 0.02 and rel.basis.x.distance_to((l.was as Transform3D).basis.x) < 0.03:
		return
	l.was = rel
	for w: Variant in l.wires:
		if is_instance_valid(w):
			w.queue_free()
	l.wires = []
	if rel.origin.length() > 4.5:
		return
	for i in 2:
		var w := Look.cable(Look.BOX_PLUGS[i], Vector3.RIGHT, rel * (Look.AMP_PLUGS[i] as Vector3), rel.basis.x.normalized(), Vector3.UP, [Color(0.45, 0.02, 0.02), Color(0.02, 0.02, 0.022)][i])
		(l.box as Node).add_child(w)
		l.wires.append(w)

func _play(l: Dictionary, peak: float) -> void:
	var r := (l.car as Node).get_node_or_null(^"RadioSound")
	var ch: AudioStreamPlayer3D = r.get("_ch") if r else null
	var gain := float(l.amp.gain)
	var on: bool = ch != null and r.get("on") == true and ch.playing and ch.stream != null and gain > 0.01 and l.box.loaded
	var p: Variant = l.player
	if not is_instance_valid(p):
		if not on:
			return
		p = AudioStreamPlayer3D.new()
		p.name = "SubSound"
		p.bus = BUS
		p.unit_size = 9.0
		p.max_distance = 170.0
		p.attenuation_filter_cutoff_hz = 20500.0
		p.position = Look.HOLE
		(l.box as Node).add_child(p)
		l.player = p
	if not on:
		if p.playing:
			p.stop()
			_shake(l, 0.0)
			l.box.cone.position = Vector3.ZERO
			_thin(l, null)
			_shake(l, 0.0)
		return
	_thin(l, ch)
	# As loud everywhere in and around the car, and quieter from there on.
	p.volume_db = clampf(ch.volume_db + lerpf(-13.0, LOUDER, gain), -60.0, 6.0)
	p.max_db = clampf(p.volume_db, -24.0, 6.0)
	var at := ch.get_playback_position() + AudioServer.get_time_since_last_mix()
	l.sync -= get_process_delta_time()
	if not is_same(p.stream, ch.stream) or not p.playing:
		p.stream = ch.stream
		p.play(at)
		l.sync = 1.0
	elif l.sync <= 0.0:
		l.sync = 1.5
		var off: float = at - (p.get_playback_position() + AudioServer.get_time_since_last_mix())
		if absf(off) > 0.05:
			p.play(at)
	# The cone works, and a red light says that it's too much.
	var hit := peak * clampf(gain * 1.3, 0.0, 1.0)
	l.box.cone.position = Vector3(0, 0, sin(_phase) * 0.011 * hit)
	l.amp.light(true, 1.0 if gain > 0.85 and peak > 0.6 else 0.0)
	_shake(l, smoothstep(0.72, 1.0, gain) * smoothstep(0.2, 0.85, _hits))

func _thin(l: Dictionary, ch: AudioStreamPlayer3D) -> void:
	l.radio = ch

# ---------- the trunk ----------

# Turned all the way up, the trunk lid rattles with the bass. Without a trunk it's the door, hatch or hood next to the box.
func _lid(l: Dictionary) -> Node3D:
	var best: Node3D = null
	var near := INF
	for o: Variant in (l.car as Node).get("openings"):
		if not is_instance_valid(o) or o.get("mounted") == false or str(o.name).to_lower().contains("visor"):
			continue
		var d: float = (o as Node3D).global_position.distance_to((l.box as Node3D).global_position)
		if str(o.name).to_lower().contains("trunk"):
			d = -1.0
		if d < near:
			near = d
			best = o
	return best

func _shake(l: Dictionary, much: float) -> void:
	_rattle(l, much)
	if much <= 0.01:
		_still(l)
		return
	if not is_instance_valid(l.lid) or l.lid.get("mounted") == false:
		_still(l)
		l.lid = _lid(l)
		if l.lid == null:
			return
		for c: Node in (l.lid as Node).get_children():
			if c is Node3D and not c is CollisionShape3D and not c is Area3D:
				l.parts.append([c, (c as Node3D).transform])
	# Only what you see moves, so it can't fall off or push anything.
	var up := sin(_phase) * 0.0035 * much + randf_range(-0.0012, 0.0012) * much
	var turn := Basis(Vector3.BACK, sin(_phase * 0.73) * 0.0035 * much) * Basis(Vector3.RIGHT, cos(_phase * 0.91) * 0.0045 * much)
	for q: Array in l.parts:
		if is_instance_valid(q[0]):
			(q[0] as Node3D).transform = Transform3D(turn, Vector3(randf_range(-0.0008, 0.0008) * much, up, 0)) * (q[1] as Transform3D)

# The lid slaps on its lock and the plate buzzes, on every note of the bass.
func _rattle(l: Dictionary, much: float) -> void:
	var p: Variant = l.rattle
	if not is_instance_valid(p):
		if much <= 0.01:
			return
		if _noise == null:
			_noise = AudioStreamOggVorbis.load_from_file("res://glovebox/mods/subwoofer/rattle.ogg")
			if _noise == null:
				return
			_noise.set("loop", true)
		p = AudioStreamPlayer3D.new()
		p.name = "Rattle"
		p.stream = _noise
		p.unit_size = 5.0
		p.max_distance = 60.0
		p.max_db = 3.0
		p.bus = ALL
		(l.car as Node).add_child(p)
		l.rattle = p
	if much <= 0.01:
		if p.playing:
			p.stop()
		return
	if is_instance_valid(l.lid):
		p.global_position = l.lid.global_position
	else:
		p.global_position = l.box.global_position
	p.volume_db = linear_to_db(clampf(much, 0.001, 1.0)) + RATTLE
	p.pitch_scale = 0.96 + 0.08 * much
	if not p.playing:
		p.play(randf() * 3.0)

func _still(l: Dictionary) -> void:
	for q: Array in l.parts:
		if is_instance_valid(q[0]):
			(q[0] as Node3D).transform = q[1]
	l.parts = []
	l.lid = null
