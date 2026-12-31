extends Node3D
# What the helicopter sounds like: the blades beating the air, the slap when they hit their own wake, the tail rotor, the turbine's whistle
# and roar, and in the cabin the gearbox overhead. It all comes from what everybody knows about the helicopter, so it's the same for all.

const DIR := "res://glovebox/mods/heli/"
const BUS := &"GloveboxHeli"
const HUB := Vector3(0, 3.05, 0)
const TAIL := Vector3(0.36, 2.10, 6.30)
const PIPE := Vector3(0, 2.36, 1.93)
const ENGINE := Vector3(0, 2.40, 0.8)
const NEAR := 40.0           # up to here it's as loud as it gets, from there on it falls off slowly: you hear these from far away
const FAR := 2600.0
const SOUND := 343.0
const QUIET := -58.0
# How much of each sound the air swallows, in dB for a hundred metres. From far off only the beat is left.
const AIR := { thump = 0.25, swish = 2.6, slap = 0.6, tail = 1.3, whine = 4.5, roar = 1.5 }
const LOUDER := 8.0          # dB, for everybody who isn't sitting in it. What's too much is held back at the end
# From outside you always hear the blades chop. That part is what gets through a car's engine and small speakers, the thump is too low.
const CHOP := 0.42

static var _files := {}
static var _mine: Node

var heli: Node3D
var spool := 0.0             # how fast the gas generator turns, 0 to 1. The turbine is there long before the blades
var fire := 0.0              # and how much it burns
var slap := 0.0
var _beat: AudioStreamPlayer3D
var _three: AudioStreamSynchronized
var _tail: AudioStreamPlayer3D
var _whine: AudioStreamPlayer3D
var _roar: AudioStreamPlayer3D
var _cabin: AudioStreamPlayer3D
var _tick: AudioStreamPlayer3D
var _light: AudioStreamPlayer3D
var _in := 0.0
var _at := Vector3.INF
var _v := Vector3.ZERO
var _was := Basis()
var _spin := 0.0             # how fast it turns, rad/s
var _gap := 0.0
var _shift := 1.0            # higher when it comes, lower when it goes
var _lit := false
var _lies := 1.0
var _time := randf() * 1000.0
var _muffled := false

static func file(n: String, loop := true) -> AudioStreamOggVorbis:
	if not _files.has(n):
		var p := DIR + n + ".ogg"
		var s: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(p)) if FileAccess.file_exists(p) else null
		if s:
			s.loop = loop
		_files[n] = s
	return _files[n]

# In the cabin the walls take the top off everything. You only ever sit in one, so all of them share this.
static func bus() -> StringName:
	if AudioServer.get_bus_index(BUS) < 0:
		var i := AudioServer.bus_count
		AudioServer.add_bus(i)
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master")
		var l := AudioEffectLowPassFilter.new()
		l.cutoff_hz = 20000.0
		l.resonance = 0.35
		l.db = AudioEffectFilter.FILTER_12DB
		AudioServer.add_bus_effect(i, l)
		var amp := AudioEffectAmplify.new()
		amp.volume_db = LOUDER
		AudioServer.add_bus_effect(i, amp)
		var top := AudioEffectHardLimiter.new()
		top.ceiling_db = -1.5
		top.release = 0.12
		AudioServer.add_bus_effect(i, top)
	return BUS

func _exit_tree() -> void:
	if _mine == self:
		_mine = null
		var amp := AudioServer.get_bus_effect(AudioServer.get_bus_index(BUS), 1) as AudioEffectAmplify
		if amp:
			amp.volume_db = LOUDER

func _ready() -> void:
	bus()
	_three = AudioStreamSynchronized.new()
	_three.stream_count = 3
	for i in 3:
		var s := file(["thump", "swish", "slap"][i])
		if s:
			_three.set_sync_stream(i, s)
	_beat = _player(_three, HUB)
	_tail = _player(file("tail"), TAIL)
	_whine = _player(file("whine"), ENGINE)
	_roar = _player(file("roar"), PIPE)
	_cabin = _player(file("cabin"), Vector3(0, 2.2, -0.4))
	_tick = _player(file("tick"), ENGINE)
	_light = _player(file("light", false), PIPE)
	# These you hear in the cabin as well as outside: the turbine whistles right behind the ceiling.
	for p: AudioStreamPlayer3D in [_cabin, _whine, _tick]:
		p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"

func _player(s: AudioStream, at: Vector3) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.position = at
	p.bus = BUS
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED      # worked out below, for every layer on its own
	p.attenuation_filter_cutoff_hz = 20500.0
	p.max_db = 6.0
	p.panning_strength = 0.7
	add_child(p)
	return p

func _loud(p: AudioStreamPlayer3D, vol: float, pitch: float) -> void:
	if p.stream == null:
		return
	if vol < QUIET:
		if p.playing:
			p.stop()
		return
	p.volume_db = minf(vol, 6.0)
	p.pitch_scale = clampf(pitch, 0.04, 4.0)
	if not p.playing:
		p.play(randf() * maxf(p.stream.get_length() - 0.1, 0.0))

static func _db(x: float) -> float:
	return linear_to_db(maxf(x, 0.00001))

# How fast it goes and turns, seen from what it does. The world jumps now and then, that doesn't count.
func _move(dt: float) -> void:
	var now := heli.global_position
	var b := heli.global_basis.orthonormalized()
	_gap += dt
	if _at == Vector3.INF:
		_at = now
		_was = b
		_gap = 0.0
		return
	if _gap < 0.045:             # a step of the physics can last a few pictures
		return
	var v := (now - _at) / _gap
	if v.length() < 130.0:
		_v = _v.lerp(v, 1.0 - exp(-_gap * 5.0))
	_spin = lerpf(_spin, minf((_was.inverse() * b).get_rotation_quaternion().get_angle() / _gap, 4.0), 1.0 - exp(-_gap * 5.0))
	_at = now
	_was = b
	_gap = 0.0

func _process(dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree():
		return
	dt = minf(dt, 0.1)
	var rotor := clampf(float(heli.get("rotor")), 0.0, 1.2)
	var pull := clampf(float(heli.get("collective")), -1.0, 1.0)
	var on: bool = heli.get("engine_on") == true
	_lies = lerpf(_lies, 1.0 if heli.get("landed") == true else 0.0, 1.0 - exp(-dt * 3.0))
	pull = lerpf(pull, minf(pull, -0.7), _lies)          # standing on its skids it lifts nothing
	var starting: bool = heli.get("starting") == true and rotor < 0.97
	if rotor < 0.002 and not on and not starting and spool < 0.01:
		spool = 0.0
		fire = 0.0
		for p: AudioStreamPlayer3D in [_beat, _tail, _whine, _roar, _cabin, _tick]:
			if p.playing:
				p.stop()
		_at = Vector3.INF
		return
	_move(dt)

	# The turbine: the starter turns it, it catches, runs up to idle, and works harder the more the blades have to lift.
	var want := 0.0
	if on or starting:
		want = clampf(0.70 + 0.20 * rotor + 0.10 * maxf(pull, 0.0) * rotor, 0.0, 1.0) if spool > 0.24 or not starting else 0.30
	var step := 0.118 if spool < 0.18 else 0.15      # it catches after a second and a half, the blades are up after eight
	if want > spool:
		spool = minf(spool + step * dt, want) if spool < 0.66 else lerpf(spool, want, 1.0 - exp(-dt * 1.4))
	elif want > 0.0:
		spool = lerpf(spool, want, 1.0 - exp(-dt * 1.0))
	else:
		spool = maxf(spool - (0.03 + spool * 0.10) * dt, 0.0)
	var burns: bool = (on or starting) and spool > 0.17
	if burns and not _lit and rotor < 0.5 and spool < 0.5:
		_light.play()
	_lit = burns
	fire = lerpf(fire, clampf(0.25 + spool * 0.6 + 0.3 * maxf(pull, 0.0) * rotor, 0.0, 1.15) if burns else 0.0, 1.0 - exp(-dt * (1.6 if burns else 3.5)))

	# The slap: coming down onto its own wake at some speed, pulled round a corner, or yanked up.
	var fast := Vector2(_v.x, _v.z).length()
	var down := smoothstep(0.8, 4.5, -_v.y) * smoothstep(3.0, 14.0, fast) * (1.0 - 0.5 * smoothstep(9.0, 16.0, -_v.y))
	var turn := maxf(smoothstep(0.12, 0.7, 1.0 - heli.global_basis.y.normalized().y) * smoothstep(8.0, 25.0, fast), smoothstep(0.35, 1.3, _spin) * 0.7)
	var hard := smoothstep(0.55, 1.0, pull) * 0.35 + smoothstep(38.0, 60.0, fast) * 0.55
	slap = lerpf(slap, clampf(lerpf(CHOP, 0.10, _in) + 0.85 * down + 0.7 * turn + hard, 0.0, 1.2), 1.0 - exp(-dt * 3.0))

	var inside: bool = heli.has_method("inside") and bool(heli.call("inside"))
	_in = move_toward(_in, 1.0 if inside else 0.0, dt * 5.0)
	var g := heli.get_node_or_null(^"HeliGust")
	var shut := _in * (1.0 - 0.55 * clampf(float(g.get("open")), 0.0, 1.0)) if g else _in
	var low := AudioServer.get_bus_effect(AudioServer.get_bus_index(BUS), 0) as AudioEffectLowPassFilter
	if low and (_in > 0.0 or _muffled):
		_muffled = _in > 0.0
		low.cutoff_hz = lerpf(20000.0, 1250.0, pow(shut, 0.4))

	if _in > 0.0 or _mine == self:            # only the one you sit in turns it down
		_mine = self if _in > 0.0 else null
		var amp := AudioServer.get_bus_effect(AudioServer.get_bus_index(BUS), 1) as AudioEffectAmplify
		if amp:
			amp.volume_db = LOUDER * (1.0 - shut) - 4.0 * (_in - shut)

	var cam := get_viewport().get_camera_3d()
	var to := heli.to_local(cam.global_position) - HUB if cam else Vector3.ZERO
	var d := to.length()
	var away := -10.0 * log(maxf(d, NEAR) / NEAR) / log(10.0)
	away += linear_to_db(maxf(1.0 - smoothstep(FAR * 0.6, FAR, d), 0.0001))
	var hundred := maxf(d - NEAR, 0.0) / 100.0
	var ahead := -to.normalized().z if d > 5.0 else 0.0
	# What it does to the pitch: only how fast it comes nearer counts.
	var came := _v.dot((cam.global_position - heli.global_position).normalized()) if cam and d > 8.0 else 0.0
	_shift = lerpf(_shift, SOUND / (SOUND - clampf(came, -90.0, 90.0)), 1.0 - exp(-dt * 4.0))

	# The blades. Slowly turning ones only swish.
	var r2 := rotor * rotor
	var load_ := 0.62 + 0.38 * pull + 0.12 * smoothstep(20.0, 55.0, fast)
	var beat := away + _db(rotor * 1.02)
	# Gusts, so that you never hear the recording come round again.
	_time = fmod(_time + dt, 10000.0)
	var gust := sin(_time * 0.71) * 0.7 + sin(_time * 1.93 + 1.0) * 0.6 + sin(_time * 4.37 + 2.0) * 0.5
	var gust2 := sin(_time * 0.53 + 3.0) * 0.8 + sin(_time * 2.61) * 0.7
	var k := _shift * maxf(rotor, 0.04) * (1.0 + 0.0022 * gust2)
	_loud(_beat, beat, k)
	if _beat.playing:
		_three.set_sync_stream_volume(0, clampf(_db(rotor) + lerpf(-4.0, 3.5, load_) + 1.5 * slap + gust - AIR.thump * hundred - 6.0 * _in, -60.0, 6.0))
		_three.set_sync_stream_volume(1, clampf(_db(sqrt(rotor)) + lerpf(-2.0, 2.0, load_) + 2.5 * smoothstep(15.0, 50.0, fast) + gust2 - AIR.swish * hundred - 10.0 * _in, -60.0, 6.0))
		_three.set_sync_stream_volume(2, clampf(_db(slap * r2) + 8.0 + 1.5 * gust2 + 2.5 * ahead - AIR.slap * hundred - 6.0 * _in, -60.0, 9.0))
	_loud(_tail, away + _db(r2) - 7.0 + 3.0 * smoothstep(0.1, 0.9, _spin) - AIR.tail * hundred - 13.0 * _in, k)
	# The turbine.
	_loud(_whine, away + _db(smoothstep(0.02, 0.6, spool)) - 10.0 + 2.0 * ahead * (1.0 - _in) - 2.0 * rotor + 3.0 * _in * (1.0 - rotor) - AIR.whine * hundred - 7.0 * _in, _shift * lerpf(0.10, 1.0, spool))
	_loud(_roar, away + _db(fire) - 3.0 - 3.0 * ahead - AIR.roar * hundred - (8.0 - 4.0 * (1.0 - rotor)) * _in, _shift * lerpf(0.62, 1.05, clampf(fire, 0.0, 1.0)))
	_loud(_cabin, _db(_in * (0.12 * spool + rotor * (0.75 + 0.2 * pull + 0.15 * smoothstep(25.0, 60.0, fast)))) - 1.0, maxf(rotor, 0.12))
	_loud(_tick, away - 8.0 - 6.0 * hundred - 1.0 * _in if starting and spool < 0.38 else -99.0, 1.0)
	_light.volume_db = clampf(away - 3.0 - 6.0 * _in, -80.0, 6.0)
	for p: AudioStreamPlayer3D in [_beat, _tail, _whine, _roar]:
		p.panning_strength = 0.25 if _in > 0.5 or d < 4.0 else 0.8
