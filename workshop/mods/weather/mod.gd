extends Node
# Keeps the weather out of cars. The game drops its rain everywhere and only knows roofs, so drops and splashes ended up
# on the seats. Here nothing is drawn inside a closed car, and rain sounds like rain on a roof when you're in one.

const Cabin := preload("cabin.gd")
const MOST := 8              # cars at once, the nearest ones
const REACH := 60.0
const BUS := &"GloveboxWeather"
const DRAW := """shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, depth_draw_never;
uniform vec4 tint : source_color = vec4(1.0);
uniform sampler2D look : source_color, hint_default_white;
uniform bool upright = false;
uniform int cars = 0;
uniform mat4 inside[8];
varying vec3 at;
void vertex() {
	mat4 m = MODEL_MATRIX;
	vec3 big = vec3(length(m[0].xyz), length(m[1].xyz), length(m[2].xyz));
	vec3 x = upright ? normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)) : INV_VIEW_MATRIX[0].xyz;
	vec3 y = upright ? vec3(0.0, 1.0, 0.0) : INV_VIEW_MATRIX[1].xyz;
	at = m[3].xyz + x * VERTEX.x * big.x + y * VERTEX.y * big.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(at, 1.0);
}
void fragment() {
	for (int i = 0; i < cars; i++) {
		vec3 p = abs((inside[i] * vec4(at, 1.0)).xyz);
		if (max(p.x, max(p.y, p.z)) < 1.0) {
			discard;
		}
	}
	vec4 c = tint * texture(look, UV) * COLOR;
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
"""

var glovebox: Node
var on := true
var sound := true
var weather: Node
var mats: Array[ShaderMaterial] = []
var plain: Array = []        # [mesh, the game's own material]
var near: Array[Node3D] = []
var within := 0.0            # 1 when the camera is in a closed car
var _t := 0.0
var _which := 0
var _shader: Shader
var _roof: AudioStreamPlayer

func _ready() -> void:
	glovebox.add_switch("weather/dry", "Rain stays out of cars", "No drops or splashes inside a closed car. Off: like in the plain game.", true, func(yes: bool) -> void:
		on = yes
		_dress())
	glovebox.add_switch("weather/sound", "Rain sounds softer in a car", "With the doors and windows shut you hear the rain on the roof, and the storm outside is muffled.", true, func(yes: bool) -> void: sound = yes)
	_shader = Shader.new()
	_shader.code = DRAW
	_roof = AudioStreamPlayer.new()
	_roof.volume_db = -80.0
	var f := (get_script() as Script).resource_path.get_base_dir().path_join("roof.ogg")
	if FileAccess.file_exists(f):
		var s := AudioStreamOggVorbis.load_from_file(f)
		if s:
			s.loop = true
			_roof.stream = s
	add_child(_roof)

# ---------- hooking onto the game's weather ----------

func _find() -> void:
	var sc := get_tree().current_scene
	var w := sc.find_child("Weather", true, false) if sc else null
	if w == null or not w.get("_rain") is GPUParticles3D:
		return
	weather = w
	mats.clear()
	plain.clear()
	var rain: GPUParticles3D = w.get("_rain")
	_mine(rain, true)
	var sp := w.find_child("Splashes", true, false) as GPUParticles3D
	if sp:
		_mine(sp, false)
	_dress()

func _mine(p: GPUParticles3D, upright: bool) -> void:
	var mesh := p.draw_pass_1 as QuadMesh
	var old := mesh.material as StandardMaterial3D if mesh else null
	if old == null:
		return
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("tint", old.albedo_color)
	if old.albedo_texture:
		m.set_shader_parameter("look", old.albedo_texture)
	m.set_shader_parameter("upright", upright)
	mats.append(m)
	plain.append([mesh, old])

func _dress() -> void:
	for i in plain.size():
		(plain[i][0] as QuadMesh).material = mats[i] if on else plain[i][1]

# Anything else that's weather can be kept out too.
func also(m: ShaderMaterial) -> void:
	if not m in mats:
		mats.append(m)
		plain.append([QuadMesh.new(), null])

# ---------- where it's dry ----------

func _process(dt: float) -> void:
	if weather == null or not is_instance_valid(weather) or not weather.is_inside_tree():
		weather = null
		_t -= dt
		if _t <= 0.0:
			_t = 1.0
			_find()
		_hear(dt, 0.0)
		return
	var wet := float(weather.get("level")) if weather.get("level") is float else 0.0
	if wet <= 0.001 and within <= 0.0:
		_hear(dt, 0.0)
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_t -= dt
	if _t <= 0.0:
		_t = 0.4
		_gather(cam.global_position)
	var boxes: Array[Projection] = []
	var hit := 0.0
	for c in near:
		if not is_instance_valid(c) or not c.is_inside_tree():
			continue
		var box := Cabin.of(c)
		if box.size == Vector3.ZERO:
			continue
		var at := c.get_global_transform_interpolated()
		boxes.append(Projection((at * Transform3D(Basis.from_scale(box.size * 0.5), box.get_center())).affine_inverse()))
		if box.has_point(at.affine_inverse() * cam.global_position):
			hit = 1.0 - _open(c)
	var n := boxes.size()
	while boxes.size() < MOST:
		boxes.append(Projection())
	for m in mats:
		m.set_shader_parameter("cars", n)
		m.set_shader_parameter("inside", boxes)
	within = move_toward(within, hit, dt * 3.0)
	_hear(dt, wet)

func _gather(from: Vector3) -> void:
	var all: Array[Node3D] = []
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if c is Node3D and (c as Node3D).global_position.distance_to(from) < REACH:
			all.append(c)
	all.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.distance_squared_to(from) < b.global_position.distance_squared_to(from))
	near = all.slice(0, MOST)
	# A roof can come off, so they're measured again, one at a time.
	if not near.is_empty():
		_which = (_which + 1) % near.size()
		Cabin.of(near[_which], true)

# Open doors and windows let the noise in.
func _open(c: Node3D) -> float:
	var gap := 0.0
	var list: Variant = c.get("openings")
	if list is Array:
		for o: Variant in list:
			if is_instance_valid(o) and o is Node3D and o.get("mounted") != false and o.get("amount") is float:
				var n := str((o as Node).name).to_lower()
				if n.contains("door") or n.contains("window") or n.contains("roof"):
					gap = maxf(gap, clampf(float(o.get("amount")) * 1.5, 0.0, 1.0))
	return gap * 0.7

# ---------- what you hear ----------

func _hear(dt: float, wet: float) -> void:
	var b := AudioServer.get_bus_index(BUS)
	if b < 0:
		b = AudioServer.bus_count
		AudioServer.add_bus(b)
		AudioServer.set_bus_name(b, BUS)
		AudioServer.set_bus_send(b, &"Master")
		var f := AudioEffectLowPassFilter.new()
		f.cutoff_hz = 20000.0
		f.resonance = 0.35
		AudioServer.add_bus_effect(b, f)
	if weather:
		for p: Variant in [weather.get("_audio"), weather.get("_rumble")] + (weather.get("_thunder") if weather.get("_thunder") is Array else []):
			if is_instance_valid(p) and p is AudioStreamPlayer and p.bus != BUS:
				p.bus = BUS
	var k := within if sound else 0.0
	(AudioServer.get_bus_effect(b, 0) as AudioEffectLowPassFilter).cutoff_hz = 20000.0 * pow(700.0 / 20000.0, k)
	AudioServer.set_bus_volume_db(b, -4.0 * k)
	var heavy := 0.45
	if weather and str(weather.get("_shown_kind")) == "heavy":
		heavy = 1.0
	var loud := k * clampf(wet, 0.0, 1.0) * heavy
	if _roof.stream:
		if loud > 0.01:
			_roof.volume_db = -7.0 + linear_to_db(loud)
			if not _roof.playing:
				_roof.play()
		elif _roof.playing:
			_roof.stop()
