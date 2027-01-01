extends Node
# What the bass does to you. With three or more subwoofers on full the screen shakes in the car, and right next to any box that works
# hard it shakes too, wherever you stand. It isn't a random wobble: every beat gives your head one push, which swings out by itself,
# and as long as the note lasts there's a fine tremble on top.

const RANGE := Vector2(0.45, 2.3)      # metres from a box: all of it, nothing any more
const PUSH := 0.0115                   # metres down at a beat
const NOD := 0.0135                    # radians
const TREMBLE := 0.0026
const SPEED := 7.0 * TAU               # how fast it swings back
const CALM := 0.32

static var wanted := true

var beat := 0.0              # how hard the bass note is that plays right now, 0 to 1
var deep := 1.0              # how low it is: 1 for a deep note, 0 for one at the top of what a subwoofer plays
var _ear: AudioEffectSpectrumAnalyzerInstance
var _pitch: AudioEffectSpectrumAnalyzerInstance       # slower, but it can tell a low note from a high one
var _quick := 0.0
var _slow := 0.0
var _most := 0.0
var _wait := 0.0
var _x := Vector3.ZERO       # down, nod, tilt: where the head is in its swing
var _v := Vector3.ZERO
var _side := 1.0
var _t := 0.0
var _much := 0.0
var _cam: Camera3D
var _left: Transform3D       # how we left the camera, and how it was before that
var _was: Transform3D

func _ready() -> void:
	process_priority = 900       # after the game has put the camera in its place

func listen(bus: int, i: int) -> void:
	_ear = AudioServer.get_bus_effect_instance(bus, i) as AudioEffectSpectrumAnalyzerInstance
	_pitch = AudioServer.get_bus_effect_instance(bus, i + 1) as AudioEffectSpectrumAnalyzerInstance

# A deep note moves a whole car. Further up there's less and less of that, it only hums.
func _low(dt: float) -> void:
	if _pitch == null:
		return
	var sum := 0.0
	var at := 0.0
	for hz in range(25, 190, 10):
		var m := _pitch.get_magnitude_for_frequency_range(hz - 5.0, hz + 5.0).length()
		m *= m
		sum += m
		at += m * hz
	if sum > 0.0000000001:
		deep = lerpf(deep, 1.0 - smoothstep(52.0, 88.0, at / sum), 1.0 - exp(-dt * 14.0))

# Follows the low notes the way they are in the music, before the amplifier flattens them. Gives back how hard a new beat hits, or 0.
func _hear(dt: float) -> float:
	_low(dt)
	var now := _ear.get_magnitude_for_frequency_range(32.0, 115.0).length() if _ear else 0.0
	_most = maxf(now, _most * exp(-dt * 0.35))
	var rel := clampf(now / maxf(_most, 0.0005), 0.0, 1.0) if _most > 0.0005 else 0.0
	_quick = lerpf(_quick, rel, 1.0 - exp(-dt * 45.0))
	_slow = lerpf(_slow, rel, 1.0 - exp(-dt * 7.0))
	beat = maxf(_quick, beat - dt * 6.0)
	_wait -= dt
	var up := _quick - _slow
	if up > 0.16 and _wait <= 0.0:
		_wait = 0.14
		return clampf(0.35 + up * 1.6, 0.0, 1.0)
	return 0.0

# How much of it you get where you are.
func _here(cam: Camera3D) -> float:
	var s := get_parent()
	var out := 0.0
	var cars := {}
	for l: Dictionary in s.get("_links"):
		if not is_instance_valid(l.box) or not is_instance_valid(l.amp) or not is_instance_valid(l.car) or not is_instance_valid(l.player) or not (l.player as AudioStreamPlayer3D).playing:
			continue
		var n: int = s.call("_in", l.car)
		var hard: float = s.call("power", float(l.amp.gain), n)
		var near := 1.0 - smoothstep(RANGE.x, RANGE.y, cam.global_position.distance_to((l.box as Node3D).global_position))
		out = maxf(out, near * smoothstep(0.3, 1.0, hard) * (0.85 + 0.15 * n))
		if n > 2 and not cars.has(l.car):
			cars[l.car] = true
			if s.call("inside_of", l.car, cam):
				out = maxf(out, smoothstep(0.75, 1.0, float(l.amp.gain)) * (0.55 + 0.15 * n))
	return minf(out, 1.7)

func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	var hit := _hear(dt)
	var cam := get_viewport().get_camera_3d()
	if cam == null or not wanted:
		_back()
		return
	_much = lerpf(_much, _here(cam), 1.0 - exp(-dt * 8.0))
	if _much < 0.01 and _x.length_squared() < 0.0001:
		_x = Vector3.ZERO
		_v = Vector3.ZERO
		_back()
		return
	if hit > 0.0:
		_side = -_side if randf() < 0.7 else _side
		_v += Vector3(1.0, randf_range(0.75, 1.0), _side * randf_range(0.3, 0.6)) * hit * SPEED * 1.55
	# A few small steps, so that it swings the same at 40 and at 200 pictures a second.
	var n := ceili(dt / 0.006)
	for i in n:
		_v -= (_x * SPEED * SPEED + _v * 2.0 * CALM * SPEED) * (dt / n)
		_x += _v * (dt / n)
	_x = _x.limit_length(2.0)
	_t = fmod(_t + dt, 1000.0)
	var fine := _much * beat
	var a := sin(_t * 71.0) * 0.6 + sin(_t * 113.0 + 1.3) * 0.4
	var b := sin(_t * 83.0 + 0.4) * 0.6 + sin(_t * 127.0) * 0.4
	var turn := Basis(Vector3.RIGHT, -(_x.y * NOD * _much + a * TREMBLE * fine)) * Basis(Vector3.BACK, _x.z * NOD * 0.8 * _much + b * TREMBLE * 0.7 * fine)
	# Where nothing puts the camera back by itself, it's taken back here first.
	var from := _was if is_same(cam, _cam) and cam.transform == _left else cam.transform
	_cam = cam
	_was = from
	cam.transform = from * Transform3D(turn, Vector3(b * 0.0006 * fine, -_x.x * PUSH * _much + a * 0.0008 * fine, _x.x * PUSH * 0.35 * _much))
	_left = cam.transform

func _back() -> void:
	if is_instance_valid(_cam) and _cam.is_inside_tree() and _cam.transform == _left:
		_cam.transform = _was
	_cam = null
