extends Node
# Looks at which boxes and amplifiers are in which car, wires them up and plays the car's radio through them, only the low part.
# Every box needs an amplifier in the same car, and the car needs its battery.

const Look := preload("look.gd")
const Shake := preload("shake.gd")
const View := preload("view.gd")
const GROUP := &"glovebox_sub"
const BUS := &"GloveboxSub"
const THIN := &"GloveboxSubRadio"
const RADIOS := &"glovebox_radio"
const ALL := &"GloveboxCarAudio"
const LOUDER := 9.0          # dB over the radio with the gain all the way up, before the amplifier on the bus

var _t := 0.0
var _links: Array = []       # { box, amp, car, player, wires, was }
var _phase := 0.0
var _since := 0.0
var _view: View
var _high: AudioEffectHighPassFilter
var _wall: AudioEffectLowPassFilter
var _push: AudioEffectAmplify
var _clear: AudioEffectEQ6
var _dirt: AudioEffectDistortion
var _soft: AudioEffectDistortion
var _top: AudioEffectHardLimiter
var _low: AudioEffectLowPassFilter
var _amp: AudioEffectAmplify
var _growl: AudioEffectDistortion
var _stop: AudioEffectHardLimiter
var _round: AudioEffectLowPassFilter
var _duck: AudioEffectAmplify
var _out := 0.0              # dB, for what's open
var _air := 1.0              # 0: you're outside and it's all shut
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
	_wall = AudioEffectLowPassFilter.new()         # what doors and glass let through
	_wall.cutoff_hz = 20000.0
	_wall.resonance = 0.4
	AudioServer.add_bus_effect(t, _wall)
	_push = AudioEffectAmplify.new()
	AudioServer.add_bus_effect(t, _push)
	_clear = AudioEffectEQ6.new()                  # separate speakers: what the car's own small ones lose at the top
	AudioServer.add_bus_effect(t, _clear)
	_dirt = AudioEffectDistortion.new()
	_dirt.mode = AudioEffectDistortion.MODE_WAVESHAPE
	_dirt.keep_hf_hz = 16000.0
	AudioServer.add_bus_effect(t, _dirt)
	AudioServer.set_bus_effect_enabled(t, 4, false)
	var i := _bus(BUS, ALL)
	_low = AudioEffectLowPassFilter.new()
	_low.cutoff_hz = 92.0
	_low.resonance = 0.7
	_low.db = AudioEffectFilter.FILTER_24DB
	AudioServer.add_bus_effect(i, _low)
	var hump := AudioEffectEQ6.new()       # a ported box is loudest just above where it's tuned
	hump.set_band_gain_db(0, 4.5)
	hump.set_band_gain_db(1, 6.0)
	AudioServer.add_bus_effect(i, hump)
	_amp = AudioEffectAmplify.new()
	AudioServer.add_bus_effect(i, _amp)
	_growl = AudioEffectDistortion.new()   # driven too hard, the cone can't follow any more: that growl is what makes it sound huge
	_growl.mode = AudioEffectDistortion.MODE_WAVESHAPE
	_growl.keep_hf_hz = 16000.0
	AudioServer.add_bus_effect(i, _growl)
	AudioServer.set_bus_effect_enabled(i, 3, false)
	_round = AudioEffectLowPassFilter.new()
	_round.cutoff_hz = 420.0
	_round.resonance = 0.5
	_round.db = AudioEffectFilter.FILTER_12DB
	AudioServer.add_bus_effect(i, _round)
	_stop = AudioEffectHardLimiter.new()
	AudioServer.add_bus_effect(i, _stop)
	var ear := AudioEffectSpectrumAnalyzer.new()     # listens for the beat before anything is done to it
	ear.buffer_length = 0.5
	ear.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024
	AudioServer.add_bus_effect(i, ear, 0)
	var pitch := AudioEffectSpectrumAnalyzer.new()
	pitch.buffer_length = 0.5
	pitch.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_4096
	AudioServer.add_bus_effect(i, pitch, 1)
	_view = View.new()
	_view.name = "View"
	add_child(_view)
	_view.listen(i, 0)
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
				if d < near + 240.0 * float(r.get_meta(&"glovebox_beam", 0.0)):
					near = d
					best = r
	var loud := smoothstep(0.45, 1.0, float(best.get("volume")) / 10.0) if best else 0.0
	var gain := -1.0
	var many := 0
	for l: Dictionary in _links:
		if best and is_same(l.radio, best.get("_ch")) and is_instance_valid(l.amp):
			gain = maxf(gain, float(l.amp.gain))
			many += 1
	# How hard the bass works, with the gain and with every box that's added. 1 is one box with the gain all the way up.
	var hard := power(gain, many)
	var full := smoothstep(0.45, 1.15, hard)
	# Clean up to 80 percent on the knob, however many boxes there are. From there on it growls, and more with every box.
	var rough := smoothstep(0.8, 1.0, gain) * lerpf(0.42, 0.85, smoothstep(1.0, 1.36, hard))
	var k := 1.0 - exp(-dt * 6.0)
	var spk := speakers(best.get_parent()) if best else 0.0
	_high.cutoff_hz = 20.0 if gain < 0.0 else lerpf(100.0, 155.0, full)
	_push.volume_db = lerpf(_push.volume_db, 3.0 * loud + 6.0 * spk - (3.5 if gain >= 0.0 else 0.0) - 4.0 * smoothstep(0.15, 0.75, hard) * (1.0 - 0.45 * spk) - 7.0 * maxf(hard - 1.0, 0.0) + 1.8 * full * (1.0 - smoothstep(1.0, 1.3, hard)), k)
	_clear.set_band_gain_db(3, 2.0 * spk)
	_clear.set_band_gain_db(4, 5.5 * spk)
	_clear.set_band_gain_db(5, 7.0 * spk)
	var air := 1.0
	if best:
		air = maxf(float(best.get_meta(&"glovebox_open", 1.0)), 1.0 if inside_of(best.get_parent(), cam) else 0.0)
	_air = lerpf(_air, air, 1.0 - exp(-dt * 5.0))
	# Shut, the car keeps some of it in. Open the trunk, a door or a window and it comes out, for you outside more than in the seat.
	var loose := float(best.get_meta(&"glovebox_open", 1.0)) if best else 1.0
	_out = lerpf(_out, lerpf(-3.0 if inside_of(best.get_parent(), cam) else -7.0, 0.0, loose) if best else 0.0, 1.0 - exp(-dt * 5.0))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(ALL), _out)
	# Good speakers get through doors and glass a lot clearer than the car's own small one.
	_wall.cutoff_hz = lerpf(lerpf(800.0, 5200.0, spk), 20000.0, _air * _air)
	_dirt.drive = ((0.22 * loud if gain < 0.0 else 0.0) + 0.6 * rough) * (1.0 - 0.75 * spk)
	AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index(THIN), 4, _dirt.drive > 0.02)
	_soft.drive = 0.6 * rough
	AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index(ALL), 0, _soft.drive > 0.02)
	_low.cutoff_hz = lerpf(95.0, 175.0, smoothstep(0.15, 0.9, hard))
	_amp.volume_db = lerpf(9.0, 25.0, smoothstep(0.0, 0.85, hard)) + 4.0 * maxf(hard - 0.85, 0.0)
	# A touch of it all the time packs the bass tighter, which only makes it louder. The filter behind it takes away what you'd hear of that.
	_growl.drive = 0.30 * smoothstep(0.1, 0.6, hard) * (1.0 - rough) + 0.92 * rough
	_round.cutoff_hz = lerpf(190.0, 420.0, smoothstep(0.0, 0.4, rough))
	AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index(BUS), 5, _growl.drive > 0.01)
	_stop.ceiling_db = lerpf(-6.0, -0.3, clampf(hard / 0.65, 0.0, 1.0))
	if _duck:
		var sat := best != null and sits_in(best.get_parent())
		var inside := 1.0 if sat else 1.0 - smoothstep(2.0, 7.0, near)
		# Looking at your own car from behind, the game makes its engine about 19 dB louder than from the seat.
		var behind := smoothstep(2.0, 4.5, near) if sat else 0.0
		_duck.volume_db = lerpf(_duck.volume_db, -(9.0 * loud + 5.0 * full + (4.0 + 5.0 * loud) * behind * float(best.get("volume")) / 10.0) * inside if best else 0.0, k)

static func power(gain: float, many: int) -> float:
	return clampf(gain + 0.18 * log(maxf(many, 1)) / log(2.0) * smoothstep(0.0, 0.3, gain), 0.0, 1.5) if gain > 0.0 else 0.0

# ---------- how far you hear it ----------

# 0 with only the car's own speaker, and closer to 1 with every one that's added.
static func speakers(car: Node) -> float:
	return 1.0 - pow(0.62, float(car.get_meta(&"glovebox_speakers", 0))) if car else 0.0

# 1 right in front of a box or speaker, where it all goes, and 0 well beside it. From a shut trunk only some of that gets out.
func beam(car: Node, cam: Camera3D) -> float:
	if cam == null or car == null or sits_in(car):
		return 0.0
	var best := 0.0
	for g: StringName in [GROUP, &"glovebox_speaker"]:
		for t: Node in get_tree().get_nodes_in_group(g):
			if g == GROUP and str(t.get("kind")) != "box" or not t is Node3D or not t.is_inside_tree():
				continue
			var at := (t as Node3D).global_position
			if at.distance_squared_to((car as Node3D).global_position) > 64.0 or not is_same(car_of(t as Node3D), car):
				continue
			var to := (cam.global_position - at).normalized()
			best = maxf(best, smoothstep(0.72, 0.95, to.dot((t as Node3D).global_basis.z.normalized())))
	return best * lerpf(0.3, 1.0, openness(car))

# How many times further than from a car: from something in the sky the music carries.
static func reach(car: Node) -> float:
	return float(car.call("music_reach")) if car != null and car.has_method("music_reach") else 1.0

static func sits_in(car: Node) -> bool:
	return car != null and car.has_method("_local_occupant") and car.call("_local_occupant") != null

# Sitting in it you hear it as if from the seat, also with the camera behind the car.
static func size_for(at: Node3D, cam: Camera3D, near: float, usual: float) -> float:
	return maxf(near, near * at.global_position.distance_to(cam.global_position) / usual) if cam else near

static func inside_of(car: Node, cam: Camera3D) -> bool:
	if cam == null or not car is Node3D or not car.get("_body_box") is AABB:
		return false
	if car.has_method("_local_occupant") and car.call("_local_occupant") != null:
		return true
	var box := (car.get("_body_box") as AABB).grow(0.05)
	box.size.y += 0.3            # what's measured ends at the top of the doors on some cars
	return box.has_point((car as Node3D).get_global_transform_interpolated().affine_inverse() * cam.global_position)

# How open a car is, from 0 to 1: its doors, its windows, the trunk and the soft top. What's been taken off is wide open.
static func openness(car: Node) -> float:
	if car.has_method("windows_open"):
		return float(car.call("windows_open"))
	var sum := 0.0
	var behind := 1.0 if car.has_meta(&"glovebox_subs") or speakers(car) > 0.0 else 0.45      # with the boxes back there it all comes out of the trunk
	for o: Variant in car.get("openings") if car.get("openings") is Array else []:
		if not is_instance_valid(o):
			continue
		var n := (str(o.name) + " " + str(o.get("title"))).to_lower()
		var how: float = 1.0 if o.get("mounted") == false else clampf(float(o.get("amount")) * 1.6, 0.0, 1.0)
		if n.contains("tank") or n.contains("visor") or n.contains("glove"):
			continue
		if n.contains("top") or n.contains("door") or n.contains("dr "):
			sum += how
			for w in (o as Node).get_children():
				if str(w.name).begins_with("Spot_glovebox_window") and w.get("amount") != null:
					sum += clampf(float(w.get("amount")), 0.0, 1.0) * 0.6
		elif n.contains("roof"):
			sum += how * 0.5
		elif n.contains("trunk") or n.contains("gate") or n.contains("hatch"):
			sum += how * behind
	return clampf(sum, 0.0, 1.0)

# Louder than the game has them, and from outside it depends on what's open.
func _carry(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	for r: Node in get_tree().get_nodes_in_group(RADIOS):
		if not r.has_meta(&"glovebox_bus") or r.get("on") != true:
			continue
		var car := r.get_parent()
		var open := move_toward(float(r.get_meta(&"glovebox_open", 0.0)), openness(car), dt * 3.0)
		r.set_meta(&"glovebox_open", open)
		var spk := speakers(car)
		var far := 6.0 if inside_of(car, cam) else lerpf(3.5, 11.0, open) * (1.0 + 1.3 * spk)
		var front := lerpf(float(r.get_meta(&"glovebox_beam", 0.0)), beam(car, cam), 1.0 - exp(-dt * 4.0))
		r.set_meta(&"glovebox_beam", front)
		if not inside_of(car, cam):
			far *= 1.0 + 1.6 * front
		var loud := reach(car)
		if loud > 1.0 and not inside_of(car, cam):
			far *= loud
		for n: String in ["_ch", "_ch2", "_static"]:
			var p := r.get(n) as AudioStreamPlayer3D
			if p:
				if sits_in(car):
					far = size_for(p, cam, 6.0, 1.4)
				p.unit_size = lerpf(p.unit_size, far, 1.0 - exp(-dt * 6.0))
				p.max_distance = (lerpf(55.0, 160.0, open) + 150.0 * spk) * (1.0 + 1.3 * front)
				if loud > 1.0 and not sits_in(car):
					p.max_distance *= loud
				p.max_db = 6.0
				p.attenuation_filter_cutoff_hz = 20500.0 if sits_in(car) or spk > 0.0 else 12000.0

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
		_carry(dt)
		_mix(dt)
	_since = fmod(_since + dt, 1000.0)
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
		c.set_meta(&"glovebox_subs", boxes[c].size())
		for i in boxes[c].size():
			var b: Node3D = boxes[c][i]
			var a: Node3D = amps[c][i % amps[c].size()]
			var l: Dictionary = {}
			for o: Dictionary in _links:
				if is_same(o.box, b) and is_same(o.amp, a) and is_same(o.car, c):
					l = o
			if l.is_empty():
				l = { box = b, amp = a, car = c, player = null, wires = [], was = Transform3D(), sync = 0.0, radio = null, lid = null, shake = null }
			_cables(l)
			keep.append(l)
	for o: Dictionary in _links:
		if not keep.any(func(k: Dictionary) -> bool: return is_same(k, o)):
			_drop(o)
	_links = keep
	for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if v.has_meta(&"glovebox_subs") and not (boxes.has(v) and amps.has(v)):
			v.remove_meta(&"glovebox_subs")

func _drop(l: Dictionary) -> void:
	for n: Variant in [l.player] + l.wires:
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
	# As loud everywhere in and around the car, and quieter from there on. Right behind an open trunk it carries a lot further.
	var front := float(r.get_meta(&"glovebox_beam", 0.0))
	p.volume_db = clampf(ch.volume_db + lerpf(-13.0, LOUDER, gain), -60.0, 6.0)
	p.max_db = clampf(p.volume_db, -24.0, 6.0)
	p.unit_size = size_for(p, get_viewport().get_camera_3d(), 9.0, 2.2) if sits_in(l.car) else 9.0 * lerpf(1.0, reach(l.car), 0.8) * (1.0 + 1.6 * front)
	p.max_distance = 170.0 * reach(l.car) * (1.0 + 1.3 * front)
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
	# From about half the gain, and more with every box.
	var many := _in(l.car)
	_shake(l, minf(smoothstep(0.4, 1.0, power(gain, many)) * smoothstep(0.15, 0.75, _hits) * (0.45 + 0.75 * _view.beat if _view else 1.0) * (0.6 + 0.4 * many), 2.6) * (lerpf(0.1, 1.0, _view.deep) if _view else 1.0))

func _in(car: Node) -> int:
	return _links.filter(func(l: Dictionary) -> bool: return is_same(l.car, car)).size()

func _thin(l: Dictionary, ch: AudioStreamPlayer3D) -> void:
	l.radio = ch

# ---------- the trunk ----------

# Turned up, the car shakes with the bass (shake.gd), and the trunk lid most of all. Without a trunk it's the door, hatch or hood next to the box.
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
	if much <= 0.01:
		if l.shake:
			l.shake.still()
		return
	if l.shake == null or l.shake.old() or l.lid != null and (not is_instance_valid(l.lid) or l.lid.get("mounted") == false):
		_still(l)
		l.lid = _lid(l)
	# With several boxes in one car, the first one shakes it for all of them.
	for o: Dictionary in _links:
		if is_same(o.car, l.car):
			if not is_same(o, l):
				return
			break
	if l.shake == null:
		l.shake = Shake.new(l.car, l.lid if is_instance_valid(l.lid) else null)
	l.shake.now(_since, much, get_viewport().get_camera_3d())

func _still(l: Dictionary) -> void:
	if l.shake:
		l.shake.still()
	l.shake = null
	l.lid = null
