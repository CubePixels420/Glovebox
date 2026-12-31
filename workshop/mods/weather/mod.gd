extends Node
# Keeps the weather out of cars. The game drops its rain everywhere and only knows roofs, so drops and splashes ended up
# on the seats. Here nothing is drawn inside a closed car, and rain sounds like rain on a roof when you're in one.

const Cabin := preload("cabin.gd")
const Dust := preload("dust.gd")
const MOST := 8              # cars at once, the nearest ones
const REACH := 60.0
const BUS := &"GloveboxWeather"
const DRAW := """shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled, depth_draw_never;
uniform vec4 tint : source_color = vec4(1.0);
uniform sampler2D look : source_color, hint_default_white;
uniform bool upright = false;
uniform vec3 along = vec3(0.0);      // streaks lie this way
uniform float fades = 0.0;           // closer than this it gets thinner
uniform int cars = 0;
uniform mat4 inside[8];
varying vec3 at;
varying float thin;
void vertex() {
	mat4 m = MODEL_MATRIX;
	vec3 big = vec3(length(m[0].xyz), length(m[1].xyz), length(m[2].xyz));
	vec3 x = upright ? normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)) : INV_VIEW_MATRIX[0].xyz;
	vec3 y = upright ? vec3(0.0, 1.0, 0.0) : INV_VIEW_MATRIX[1].xyz;
	if (dot(along, along) > 0.01) {
		x = normalize(along);
		y = normalize(cross(x, m[3].xyz - CAMERA_POSITION_WORLD));
	}
	thin = fades > 0.0 ? smoothstep(fades * 0.25, fades, distance(m[3].xyz, CAMERA_POSITION_WORLD)) : 1.0;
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
	ALPHA = c.a * thin;
}
"""

var glovebox: Node
var on := true
var sound := true
var weather: Node
var dust: Node
var mats: Array[ShaderMaterial] = []
var others: Array = []       # more materials like these, as weak references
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
	dust = Dust.new()
	dust.name = "Dust"
	dust.mod = self
	add_child(dust)
	glovebox.add_slider("weather/dust", "Dust storms", "How often one comes. 1 is about every half hour to hour of playing, 0 is never. A closed car keeps the dust out.", 0.0, 5.0, 0.25, 1.0, func(v: float) -> void: dust.often = v, "World")
	glovebox.add_slider("weather/dust_strong", "Dust storm strength", "1 is the full thing: you can hardly see the front of your car. Lower is easier to drive in and lighter on the computer.", 0.2, 1.0, 0.1, 1.0, func(v: float) -> void: dust.strong = v, "World")
	glovebox.add_tool("Dust storm", func() -> void:
		var was: bool = dust.blowing
		dust.toggle()
		get_node(^"/root/Core").call("toast", "The storm dies down." if was else "A dust storm is coming. Get in a car."), "Starts a dust storm, or ends the one that's blowing.")
	glovebox.add_panel(_panel, "Weather")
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

# ---------- weather and time to order ----------

const RISES := 6.0           # the game's day goes from six to eight in the evening, and its night is shorter
const SETS := 20.0

func _day() -> Node:
	var sc := get_tree().current_scene
	return sc.get_node_or_null(^"DayNight") if sc else null

# Only the host's game can. A guest who may use the tools asks it.
func order(what: String, value: Variant = 0.0) -> void:
	if not dust.call("_host"):
		get_node(^"/root/Net").call("send_big", 1, Dust.KEY, [what, value])
		return
	if weather == null:
		_find()
	match what:
		"clear":
			if weather:
				weather.call("_do_ask", "")
			if dust.blowing:
				dust.stop()
		"light", "heavy":
			if weather:
				if dust.blowing:
					dust.stop()
				weather.call("_do_ask", what)
		"dust":
			if weather:
				weather.call("_do_ask", "")
			if not dust.blowing:
				dust.start()
		"hour":
			var d := _day()
			if d == null or not (value is float or value is int) or not is_finite(float(value)):
				return
			var h := fposmod(float(value), 24.0)
			var c: Dictionary = (d.get_script() as Script).get_script_constant_map()
			var day: float = c.get("DAY_MINUTES", 0.0)
			var night: float = c.get("NIGHT_MINUTES", 0.0)
			if day > 0.0 and night > 0.0:
				d.set("minutes", day * (h - RISES) / (SETS - RISES) if h >= RISES and h < SETS else day + night * fposmod(h - SETS, 24.0) / (24.0 - SETS + RISES))

func _panel() -> Control:
	var all := VBoxContainer.new()
	all.name = "Weather"
	all.add_theme_constant_override("separation", 14)
	var row := HFlowContainer.new()
	all.add_child(row)
	for b: Array in [["Clear up", "clear"], ["Light rain", "light"], ["Rain storm", "heavy"], ["Dust storm", "dust"]]:
		_button(row, b[0], order.bind(b[1]))
	var l := Label.new()
	l.text = "Clear up stops the rain and the dust storm."
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	all.add_child(l)
	all.add_child(HSeparator.new())
	var line := HBoxContainer.new()
	all.add_child(line)
	var t := Label.new()
	t.text = "Time of day"
	t.custom_minimum_size.x = 130
	line.add_child(t)
	var s := HSlider.new()
	s.max_value = 23.75
	s.step = 0.25
	s.custom_minimum_size = Vector2(320, 30)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(s)
	var clock := Label.new()
	clock.custom_minimum_size.x = 64
	line.add_child(clock)
	var say := func(h: float) -> void: clock.text = "%02d:%02d" % [int(h), int(fmod(h, 1.0) * 60.0)]
	var d := _day()
	s.set_value_no_signal(float(d.call("hour")) if d and d.has_method("hour") else 12.0)
	say.call(s.value)
	s.value_changed.connect(func(h: float) -> void:
		say.call(h)
		order("hour", h))
	var times := HFlowContainer.new()
	all.add_child(times)
	for b: Array in [["Morning", 7.0], ["Noon", 13.0], ["Evening", 19.0], ["Night", 0.0]]:
		_button(times, b[0], func() -> void: s.value = b[1])
	return all

func _button(to: Control, text: String, run: Callable) -> void:
	var q := Button.new()
	q.text = text
	q.pressed.connect(run)
	to.add_child(q)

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
	others = others.filter(func(o: WeakRef) -> bool: return o.get_ref() != null)
	others.append(weakref(m))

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
	if wet <= 0.001 and dust.level <= 0.0 and within <= 0.0:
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
	for m: ShaderMaterial in mats + others.map(func(o: WeakRef) -> Variant: return o.get_ref()).filter(func(x: Variant) -> bool: return x != null):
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
	var gap := float(c.call("windows_open")) if c.has_method("windows_open") else 0.0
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
	var k := maxf(within, dust.indoors * 0.8 if dust and dust.level > 0.0 else 0.0) if sound else 0.0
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
