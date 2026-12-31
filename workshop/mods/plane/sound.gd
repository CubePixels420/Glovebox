extends Node3D
# What the plane sounds like: the starter, the V8 idling with every cylinder on its own, the roar and the buzz of the propeller when it
# works, and the wind around the cabin. It all comes from what everybody knows about the plane, so it's the same for all.

const DIR := "res://glovebox/mods/plane/"
const NOSE := Vector3(0, 1.2, -2.3)
const NEAR := 24.0           # up to here it's as loud as it gets
const FAR := 2200.0
const SOUND := 343.0
const BUS := &"GloveboxHeli"         # the helicopter's: in the cabin it takes the top off, outside it's louder

static var _files := {}
static var _mine: Node

var plane: Node3D
var _prop: AudioStreamPlayer3D
var _idle: AudioStreamPlayer3D
var _wind: AudioStreamPlayer3D
var _start: AudioStreamPlayer3D
var _in := 0.0
var _at := Vector3.INF
var _v := Vector3.ZERO
var _gap := 0.0
var _shift := 1.0
var _work := 0.0
var _heli: GDScript

static func file(n: String) -> AudioStreamOggVorbis:
	if not _files.has(n):
		var s: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(DIR + n + ".ogg")) if FileAccess.file_exists(DIR + n + ".ogg") else null
		if s:
			s.loop = true
		_files[n] = s
	return _files[n]

func _ready() -> void:
	_heli = load("res://glovebox/mods/heli/sound.gd") as GDScript if FileAccess.file_exists("res://glovebox/mods/heli/sound.gd") else null
	if _heli:
		_heli.call("bus")
	_prop = _player("prop", NOSE)
	_idle = _player("idle", NOSE)
	_start = _player("starter", NOSE)
	_wind = _player("wind", Vector3(0, 1.7, -0.6))
	_wind.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"

func _exit_tree() -> void:
	if _mine == self:
		_mine = null
		_cabin(0.0)

func _player(n: String, at: Vector3) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = file(n)
	p.position = at
	p.bus = BUS if AudioServer.get_bus_index(BUS) >= 0 else &"Master"
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.attenuation_filter_cutoff_hz = 20500.0
	p.max_db = 6.0
	p.panning_strength = 0.7
	add_child(p)
	return p

func _loud(p: AudioStreamPlayer3D, vol: float, pitch: float) -> void:
	if p.stream == null:
		return
	if vol < -58.0:
		if p.playing:
			p.stop()
		return
	p.volume_db = minf(vol, 6.0)
	p.pitch_scale = clampf(pitch, 0.1, 3.0)
	if not p.playing:
		p.play(randf() * maxf(p.stream.get_length() - 0.1, 0.0))

static func _db(x: float) -> float:
	return linear_to_db(maxf(x, 0.00001))

func _cabin(k: float) -> void:
	var i := AudioServer.get_bus_index(BUS)
	if i < 0 or _heli == null:
		return
	(AudioServer.get_bus_effect(i, 0) as AudioEffectLowPassFilter).cutoff_hz = lerpf(20000.0, 1900.0, pow(k, 0.4))
	(AudioServer.get_bus_effect(i, 1) as AudioEffectAmplify).volume_db = float(_heli.get("LOUDER")) * (1.0 - k)

func _process(dt: float) -> void:
	if not is_instance_valid(plane) or not plane.is_inside_tree():
		return
	dt = minf(dt, 0.1)
	var now := plane.global_position
	_gap += dt
	if _at == Vector3.INF:
		_at = now
		_gap = 0.0
	elif _gap > 0.045:           # the world jumps now and then, that doesn't count
		var v := (now - _at) / _gap
		if v.length() < 160.0:
			_v = _v.lerp(v, 1.0 - exp(-_gap * 5.0))
		_at = now
		_gap = 0.0
	var inside: bool = bool(plane.call("inside"))
	_in = move_toward(_in, 1.0 if inside else 0.0, dt * 5.0)
	if _in > 0.0 or _mine == self:
		_mine = self if _in > 0.0 else null
		var g := plane.get_node_or_null(^"PlaneGust")
		_cabin(_in * (1.0 - 0.55 * clampf(float(g.get("open")), 0.0, 1.0)) if g else _in)
	var r := clampf(float(plane.get("rotor")), 0.0, 1.2)
	var on: bool = plane.get("engine_on") == true
	var cam := get_viewport().get_camera_3d()
	var to := cam.global_position - plane.to_global(NOSE) if cam else Vector3.ZERO
	var d := to.length()
	var away := -11.0 * log(maxf(d, NEAR) / NEAR) / log(10.0) + _db(1.0 - smoothstep(FAR * 0.6, FAR, d))
	var came := _v.dot(to.normalized()) if d > 8.0 else 0.0
	_shift = lerpf(_shift, SOUND / (SOUND - clampf(came, -100.0, 100.0)), 1.0 - exp(-dt * 4.0))
	_work = lerpf(_work, float(plane.get("gas")) if on else 0.0, 1.0 - exp(-dt * 4.0))
	# Beside it the propeller is loudest, in front and behind you hear less of it.
	var flat := 2.5 * (1.0 - absf(to.normalized().dot(plane.global_basis.z.normalized()))) if d > 5.0 else 0.0
	var fast := smoothstep(0.30, 0.62, r)
	_loud(_prop, away + _db(fast) - 9.0 + 9.0 * _work + flat + 3.0 * smoothstep(0.85, 1.0, r) if on else -99.0, _shift * r * 2700.0 / 2400.0)
	_loud(_idle, away + _db(1.0 - 0.85 * fast) - 3.0 + 2.0 * _work if on else -99.0, _shift * maxf(r, 0.15) * 2700.0 / 700.0)
	_loud(_start, away - 6.0 if plane.get("starting") == true else -99.0, 1.0)
	var speed := _v.length()
	_loud(_wind, _db(pow(clampf(speed / 75.0, 0.0, 1.3), 1.6)) + lerpf(away - 8.0, 1.0, _in) if speed > 6.0 else -99.0, 0.7 + speed / 130.0)
