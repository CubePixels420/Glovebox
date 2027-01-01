extends "res://addons/tld_items/tld_sandstorm.gd"
# The game's own sandstorm, with two things more: it can be switched off or come more often, and it's a hundred metres high.
# Over that the air is clear and the storm rolls along below you. From the ground it looks the way the game made it.

const TALL := 100.0          # metres over the land
const ROUND := 260           # the top, seen from above: pieces around and outwards
const RINGS := 150
const FIRST := 6.0
const GROWS := 1.05
const TOP := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled;
uniform sampler2D lumps : hint_default_black, repeat_enable, filter_linear_mipmap;
uniform vec2 mid;            // of the storm
uniform vec2 drift = vec2(0.0);      // what has rolled by since it came
uniform float radius = 1000.0;
uniform float deep = 110.0;  // from the top down to the land
uniform float power = 0.0;
uniform float clock = 0.0;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float lit = 1.0;
uniform vec3 sand : source_color = vec3(0.72, 0.48, 0.31);
varying vec2 at;
varying float h;
varying float rim;
varying float away;
// Big rolls, smaller ones on top of them, and wisps. Each goes its own speed, so they turn over and swallow each other.
float round_(float v) {
	return 1.0 - (1.0 - v) * (1.0 - v);
}
float heap(vec2 p) {
	float a = textureLod(lumps, (p - drift) / 620.0, 0.0).r;
	float b = textureLod(lumps, (p - drift * 1.7).yx / 235.0 + vec2(0.37, 0.11), 0.0).r;
	float c = textureLod(lumps, (p - drift * 2.6) / 88.0 + vec2(0.0, clock * 0.006), 0.0).r;
	return round_(a) * 0.50 + round_(b) * 0.34 + round_(c) * 0.16;
}
float fine(vec2 p) {
	return texture(lumps, (p - drift * 3.4) / 31.0).r * 0.6 + texture(lumps, (p - drift * 4.5).yx / 12.0).r * 0.4;
}
// It falls off to the land all round, with a bulging edge.
float down(vec2 p, float lump) {
	float d = length(p) - radius + (lump - 0.66) * 190.0;
	float k = clamp((d + 130.0) / 190.0, 0.0, 1.0);
	return 1.0 - sqrt(max(1.0 - k * k, 0.0));
}
float high(vec2 p) {
	float l = heap(p);
	return (l - 0.66) * 64.0 - down(p, l) * deep;
}
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	at = w.xz - mid;
	h = heap(at);
	rim = length(at) - radius + (h - 0.66) * 190.0;
	away = length(VERTEX.xz);
	VERTEX.y += high(at);
}
void fragment() {
	if (rim > 62.0 || !FRONT_FACING) {
		discard;
	}
	float e = clamp(away * 0.02, 3.0, 40.0);
	float x = high(at + vec2(e, 0.0)) - high(at - vec2(e, 0.0));
	float z = high(at + vec2(0.0, e)) - high(at - vec2(0.0, e));
	float f = fine(at) - 0.5;
	float near = 1.0 - smoothstep(150.0, 900.0, away);
	vec3 n = normalize(vec3(-x, 2.0 * e, -z) + vec3(f, 0.0, f) * e * 0.9 * near);
	float sun = clamp(dot(n, normalize(sun_dir)) * 0.6 + 0.4, 0.0, 1.0);
	float hollow = smoothstep(0.40, 0.85, h);
	vec3 c = sand * mix(0.66, 1.12, sun) * mix(0.72, 1.06, hollow) * (1.0 + f * 0.16 * near);
	ALBEDO = c * lit;
	ALPHA = power * (1.0 - smoothstep(-10.0, 62.0, rim)) * smoothstep(2.0, 16.0, distance((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, CAMERA_POSITION_WORLD));
}
"""

var keeper: Node             # storm.gd: the settings
var over := 0.0              # 1 when the camera is over it
var _top: MeshInstance3D
var _land := NAN             # the land under the camera, smoothed
var _low := 0.0              # how far the wall has come down for somebody who looks at it from above
var _rolled := Vector2.ZERO
var _ours := false

func _high(p: Vector3, land := NAN) -> float:
	if is_nan(land):
		var t := get_tree().get_first_node_in_group(&"alapok_terrain")
		land = float(t.call("height_at", p)) if t and t.has_method("height_at") else 0.0
	return 0.0 if is_nan(land) else smoothstep(TALL * 0.86, TALL * 1.04, p.y - land)

func thick_at(p: Vector3) -> float:
	var k := super(p)
	return k * (1.0 - _high(p)) if k > 0.0 else 0.0

func _schedule(dt: float) -> void:
	if keeper and not keeper.allowed:
		if on() and not dying and not _ours:
			stop()
		if not on():
			_ours = false
			next_in = maxf(next_in, 600.0)
			return
	elif keeper and not on() and next_in > 0.0 and weather.kind == "" and weather.pending == "" and weather.level <= 0.0:
		next_in = maxf(next_in - dt * (float(keeper.often) - 1.0), 0.0) if keeper.often > 0.0 else maxf(next_in, 600.0)
	super(dt)

func _show(cam: Camera3D, dt: float) -> void:
	if not on() or cam == null:
		over = 0.0
		_low = 0.0
		_land = NAN
		if _top:
			_top.visible = false
		super(cam, dt)
		return
	var c := cam.global_position
	var wo := FloatingOrigin.offset_of(self)
	var t := get_tree().get_first_node_in_group(&"alapok_terrain")
	var y := float(t.call("height_at", c)) if t and t.has_method("height_at") else 0.0
	if not is_nan(y):
		_land = y + wo.y if is_nan(_land) or absf(_land - y - wo.y) > 300.0 else lerpf(_land, y + wo.y, 1.0 - exp(-1.2 * dt))
	over = _high(c)
	_cover *= 1.0 - over
	super(cam, dt)
	var r := float(SIZES[size].radius)
	# Who climbs beside it sees it from above too. The wall the game draws is higher than that, so it sinks away as he rises.
	_low = lerpf(_low, smoothstep(TALL * 0.5, TALL * 1.1, c.y - (_land - wo.y)) if not is_nan(_land) else 0.0, 1.0 - exp(-1.5 * dt))
	_low = maxf(_low, over)
	if _low > 0.002:
		var m := _wall.material_override as ShaderMaterial
		var full := float(SIZES[size].height) * lerpf(0.35, 1.0, life)
		m.set_shader_parameter(&"height", lerpf(full, minf(full, TALL * 0.8), smoothstep(0.0, 0.8, _low)))
		m.set_shader_parameter(&"power", smoothstep(0.0, 0.8, life) * (1.0 - smoothstep(0.6, 1.0, _low)))
		_wall.visible = _wall.visible and _low < 0.995
	_rolled += Vector2(cos(way), sin(way)) * (3.5 + speed * 0.35) * dt
	# Down in the thick of it nobody sees the top, so it's there before the air clears.
	var shown := smoothstep(TALL * 0.62, TALL * 0.82, c.y - (_land - wo.y)) * smoothstep(0.0, 0.8, life)
	if shown <= 0.002 or is_nan(_land):
		if _top:
			_top.visible = false
		return
	if _top == null:
		_make_top()
	_top.visible = true
	_top.global_position = Vector3(c.x, _land - wo.y + TALL * 0.74, c.z)
	var sm := _top.material_override as ShaderMaterial
	sm.set_shader_parameter(&"mid", Vector2(x - wo.x, z - wo.z))
	sm.set_shader_parameter(&"radius", r)
	sm.set_shader_parameter(&"power", shown)
	sm.set_shader_parameter(&"drift", _rolled)
	sm.set_shader_parameter(&"clock", fmod(age, 3600.0))
	sm.set_shader_parameter(&"lit", _light())
	if daynight and daynight.get("sun") is Node3D:
		sm.set_shader_parameter(&"sun_dir", (daynight.get("sun") as Node3D).global_basis.z)

# A sheet around the camera, fine close by and coarse far off.
func _make_top() -> void:
	var v := PackedVector3Array()
	var idx := PackedInt32Array()
	v.append(Vector3.ZERO)
	var r := FIRST
	for j in RINGS:
		for i in ROUND:
			var a := TAU * i / ROUND
			v.append(Vector3(cos(a) * r, 0.0, sin(a) * r))
		r = r * GROWS + 3.0
	for i in ROUND:
		idx.append_array([0, 1 + i, 1 + (i + 1) % ROUND])
	for j in RINGS - 1:             # from near to far, so what's in front is drawn first
		for i in ROUND:
			var a := 1 + j * ROUND + i
			var b := 1 + j * ROUND + (i + 1) % ROUND
			idx.append_array([a, a + ROUND, b, b, a + ROUND, b + ROUND])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_top = MeshInstance3D.new()
	_top.name = "Top"
	_top.top_level = true
	_top.mesh = mesh
	_top.custom_aabb = AABB(Vector3(-r, -400.0, -r), Vector3(r * 2.0, 600.0, r * 2.0))
	_top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_top.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	n.seed = 11
	n.frequency = 0.028
	n.fractal_octaves = 2
	n.fractal_gain = 0.3
	n.domain_warp_enabled = true
	n.domain_warp_amplitude = 14.0
	n.domain_warp_frequency = 0.02
	var img := n.get_seamless_image(256, 256, true)     # round heads with creases between them, like a cloud
	img.generate_mipmaps()
	var sh := Shader.new()
	sh.code = TOP
	var m := ShaderMaterial.new()
	m.shader = sh
	m.render_priority = 25
	m.set_shader_parameter(&"lumps", ImageTexture.create_from_image(img))
	m.set_shader_parameter(&"sand", SAND)
	_top.material_override = m
	add_child(_top)
