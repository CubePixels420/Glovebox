extends Node
# What the bass does to you. With three or more subwoofers on full the screen shakes in the car, and right next to any box that works
# hard it shakes too, wherever you stand. It isn't a random wobble: every beat gives your head one push, which swings out by itself,
# and as long as the note lasts there's a fine tremble on top.
# Stand in front of a box, where it all goes, and every beat comes at you as a wave: it's there a moment later the further off you are,
# shoves you back, runs through the picture in rings and darkens its edges.

const RANGE := Vector2(0.45, 2.3)      # metres from a box: all of it, nothing any more
const PUSH := 0.0115                   # metres down at a beat
const NOD := 0.0135                    # radians
const TREMBLE := 0.0026
const SPEED := 7.0 * TAU               # how fast it swings back
const CALM := 0.32

const WAVE := 55.0                     # m/s. Really it's six times that, but then you wouldn't see it come
const SHOVE := 0.030                   # metres
const RINGS := "shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen : hint_screen_texture, filter_linear, repeat_disable;
uniform float much = 0.0;
uniform float age = 0.0;
uniform float dark = 0.0;
void fragment() {
	vec2 c = (SCREEN_UV - 0.5) * vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	float r = length(c);
	// One front that runs outwards, with a few weaker ones behind it.
	float at = r - age * 2.6;
	float ring = sin(at * 46.0) * exp(-abs(at) * 5.0) * much;
	vec2 by = (r > 0.0001 ? c / r : vec2(0.0)) * ring * 0.012 * smoothstep(0.03, 0.3, r);
	by.x *= SCREEN_PIXEL_SIZE.x / SCREEN_PIXEL_SIZE.y;
	vec3 p = texture(screen, SCREEN_UV + by).rgb;
	float edge = smoothstep(0.30, 0.98, r);
	COLOR = vec4(p * (1.0 - edge * dark) * (1.0 + ring * 0.05), 1.0);
}"

static var wanted := true

var beat := 0.0              # how hard the bass note is that plays right now, 0 to 1
var deep := 1.0              # how low it is: 1 for a deep note, 0 for one at the top of what a subwoofer plays
var _ear: AudioEffectSpectrumAnalyzerInstance
var _pitch: AudioEffectSpectrumAnalyzerInstance       # slower, but it can tell a low note from a high one
var hit := 0.0               # a new one just now: how hard it hits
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
var _path := 0.0             # how much you stand in the way of it
var _way := Vector3.BACK     # where it pushes you
var _off := 0.0              # how far you're from the box
var _coming: Array = []      # beats on their way to you: [seconds left, how hard]
var _wave := 0.0             # the one that's passing: how hard, and since when
var _age := 9.0
var _dark := 0.0
var _rings: ColorRect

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

# In front of a box, outside of its car. From a shut trunk only some of it gets out.
func _in_the_way(cam: Camera3D) -> float:
	var s := get_parent()
	var out := 0.0
	for l: Dictionary in s.get("_links"):
		if not is_instance_valid(l.box) or not is_instance_valid(l.amp) or not is_instance_valid(l.car) or not is_instance_valid(l.player) or not (l.player as AudioStreamPlayer3D).playing:
			continue
		if s.call("sits_in", l.car) or s.call("inside_of", l.car, cam):
			continue
		var box := l.box as Node3D
		var to := cam.global_position - box.global_position
		var d := to.length()
		var n: int = s.call("_in", l.car)
		var far := minf(7.0 + 3.5 * n, 21.0)
		if d > far or d < 0.05:
			continue
		var much := smoothstep(0.70, 0.94, (to / d).dot(box.global_basis.z.normalized())) * smoothstep(0.25, 1.0, float(s.call("power", float(l.amp.gain), n))) * (0.75 + 0.2 * n) * lerpf(0.25, 1.0, float(s.call("openness", l.car))) * (1.0 - smoothstep(far * 0.3, far, d))
		if much > out:
			out = much
			_way = to / d
			_off = d
	return minf(out, 1.6)

func _pass(dt: float, hard: float, cam: Camera3D) -> void:
	_path = lerpf(_path, _in_the_way(cam), 1.0 - exp(-dt * 8.0))
	if hard > 0.0 and _path > 0.02:
		_coming.append([_off / WAVE, hard])
	for c: Array in _coming:
		c[0] -= dt
	_age += dt
	while not _coming.is_empty() and float(_coming[0][0]) <= 0.0:
		_wave = float(_coming.pop_front()[1])
		_age = 0.0
	_dark = lerpf(_dark, _path * (0.22 * beat + 0.55 * _wave * exp(-_age * 5.0)), 1.0 - exp(-dt * 26.0))
	_draw_rings()

func _draw_rings() -> void:
	if _dark < 0.006 or get_viewport().use_xr:
		if _rings:
			_rings.visible = false
		return
	if _rings == null:
		var under := CanvasLayer.new()       # over the world, under everything you read
		under.layer = -20
		add_child(under)
		_rings = ColorRect.new()
		_rings.set_anchors_preset(Control.PRESET_FULL_RECT)
		_rings.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := ShaderMaterial.new()
		m.shader = Shader.new()
		m.shader.code = RINGS
		_rings.material = m
		under.add_child(_rings)
	_rings.visible = true
	var m := _rings.material as ShaderMaterial
	m.set_shader_parameter("much", minf(_path, 1.3) * _wave * exp(-_age * 3.5))
	m.set_shader_parameter("age", _age)
	m.set_shader_parameter("dark", clampf(_dark, 0.0, 0.72))

func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	hit = _hear(dt)
	var cam := get_viewport().get_camera_3d()
	if cam == null or not wanted:
		_path = 0.0
		_dark = 0.0
		_coming.clear()
		_draw_rings()
		_back()
		return
	_pass(dt, hit, cam)
	_much = lerpf(_much, maxf(_here(cam), _path * 0.9), 1.0 - exp(-dt * 8.0))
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
	if _path > 0.02 and _age < 1.2:
		# The wave itself: a shove away from the box, and back and forth a few times as it goes by.
		var w := _path * _wave
		var s := w * (exp(-_age * 11.0) * 0.9 * smoothstep(0.0, 0.012, _age) + sin(_age * TAU * 15.0) * exp(-_age * 7.0) * 0.6)
		cam.transform = cam.transform * Transform3D(Basis(Vector3.RIGHT, sin(_age * TAU * 13.0) * exp(-_age * 6.5) * w * 0.010) * Basis(Vector3.BACK, sin(_age * TAU * 17.0 + 0.6) * exp(-_age * 6.5) * w * 0.009), cam.global_basis.orthonormalized().inverse() * _way * s * SHOVE)
	_left = cam.transform

func _back() -> void:
	if is_instance_valid(_cam) and _cam.is_inside_tree() and _cam.transform == _left:
		_cam.transform = _was
	_cam = null
