extends RefCounted
# What the maps are made of. The meshes only name it.

const HERE := "res://glovebox/mods/maps/"
const ROAD := """
shader_type spatial;
render_mode cull_back;
uniform sampler2D tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color = vec3(0.62, 0.62, 0.63);
void fragment() {
	vec3 a = texture(tex, UV / 5.0).rgb;
	vec3 b = texture(tex, UV.yx / 13.7 + 0.31).rgb;
	vec3 c = a * mix(vec3(1.0), b * 1.6, 0.28) * tint * 0.62;
	// The rubber on the road, in streaks along it.
	float s = texture(tex, vec2(UV.x * 0.55, UV.y * 0.012)).g * 0.7 + texture(tex, vec2(UV.x * 1.7 + 0.4, UV.y * 0.021)).r * 0.5;
	float r = clamp(COLOR.r * smoothstep(0.42, 0.86, s) * 1.25, 0.0, 0.82);
	c *= 1.0 - r;
	float e = min(UV2.x, UV2.y);
	float w = fwidth(e) + 0.01;
	float l = COLOR.g * (1.0 - smoothstep(0.06, 0.06 + w, abs(e - 0.32)));
	l *= smoothstep(0.40, 0.62, a.g + 0.12) * (1.0 - r * 0.6);
	// Down the middle: dashes, where the road asks for them.
	float m = abs(UV2.x - UV2.y) * 0.5;
	float d = COLOR.b * (1.0 - smoothstep(0.06, 0.06 + w, m)) * step(fract(UV.y / 9.0), 0.45);
	c = mix(c, vec3(0.70, 0.69, 0.64), l);
	c = mix(c, vec3(0.72, 0.54, 0.12), d * smoothstep(0.40, 0.62, a.g + 0.12));
	ALBEDO = c;
	ROUGHNESS = mix(0.93, 0.62, r);
	SPECULAR = 0.35;
}
"""
const WINDOW := """
shader_type spatial;
render_mode cull_back;
uniform float night = 0.0;
void fragment() {
	// Glass: a bit of sky in it by day, and some have the light on at night.
	vec3 n = INV_VIEW_MATRIX[0].xyz * NORMAL.x + INV_VIEW_MATRIX[1].xyz * NORMAL.y + INV_VIEW_MATRIX[2].xyz * NORMAL.z;
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 r = reflect(-v, n);
	float f = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 3.0);
	vec3 sky = mix(vec3(0.42, 0.36, 0.27), vec3(0.30, 0.46, 0.66), smoothstep(-0.05, 0.35, r.y)) * (1.0 - night * 0.96);
	float blind = step(UV.y, COLOR.r * 0.9 - 0.25) * step(0.35, COLOR.a);
	vec3 in_ = mix(vec3(0.020, 0.024, 0.030), vec3(0.42, 0.39, 0.33), blind);
	ALBEDO = mix(in_, sky, (0.18 + 0.62 * f) * (1.0 - blind * 0.7));
	ROUGHNESS = 0.12;
	SPECULAR = 0.6;
	float on = step(0.52, COLOR.a) * night;
	EMISSION = vec3(1.0, 0.74, 0.40) * on * (0.55 + 0.8 * COLOR.a) * (1.0 - blind * 0.45);
}
"""
const SIGNAL := """
shader_type spatial;
uniform vec3 pad;
void fragment() {
	float t = fract(TIME / 24.0);
	float on = COLOR.a < 0.2 ? step(0.5, t) : (COLOR.a < 0.5 ? step(0.42, t) * step(t, 0.5) : step(t, 0.42));
	ALBEDO = COLOR.rgb * 0.25;
	EMISSION = COLOR.rgb * on * 2.2;
}
"""

static var _all := {}
static var lamps: StandardMaterial3D
static var windows: ShaderMaterial

static func pic(n: String) -> Texture2D:
	var im := Image.new()
	var f := FileAccess.get_file_as_bytes(HERE + n)
	if (im.load_png_from_buffer(f) if n.ends_with("png") else im.load_jpg_from_buffer(f)) != OK:
		return null
	im.generate_mipmaps()
	return ImageTexture.create_from_image(im)

static func _plain(tex := "", rough := 0.9, metal := 0.0, shine := 0.4) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = shine
	if tex != "":
		m.albedo_texture = pic(tex)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

static func _shader(code: String) -> ShaderMaterial:
	var s := Shader.new()
	s.code = code
	var m := ShaderMaterial.new()
	m.shader = s
	return m

static func ready() -> void:
	if not _all.is_empty():
		return
	var road := _shader(ROAD)
	road.set_shader_parameter("tex", pic("asphalt.jpg"))
	windows = _shader(WINDOW)
	lamps = _plain("", 0.4)
	lamps.emission_enabled = true
	lamps.emission = Color(1.0, 0.92, 0.75)
	lamps.emission_energy_multiplier = 0.0
	var fence := _plain("fence.png", 0.6, 0.0)
	fence.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	fence.alpha_scissor_threshold = 0.35
	fence.cull_mode = BaseMaterial3D.CULL_DISABLED
	var line := _plain("", 0.85)
	line.render_priority = 1
	var leaf := _plain("", 0.85)
	leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
	var water := _plain("", 0.08, 0.0, 0.8)
	water.albedo_color = Color(1, 1, 1, 0.86)
	water.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var all := { "road": road, "window": windows, "lamp": lamps, "fence": fence, "line": line, "leaf": leaf, "water": water, "signal": _shader(SIGNAL), "concrete": _plain("concrete.jpg", 0.92),
		"plaster": _plain("plaster.jpg", 0.94), "brick": _plain("brick.jpg", 0.93), "metal": _plain("metal.jpg", 0.55, 0.25), "dirt": _plain("dirt.jpg", 1.0, 0.0, 0.2), "paint": _plain("", 0.55), "metalpaint": _plain("", 0.5, 0.2),
		"rubber": _plain("", 0.95, 0.0, 0.2), "wood": _plain("", 0.8), "bark": _plain("", 0.95), "trim": _plain("", 0.8), "signs": _plain("signs.png", 0.6) }
	_all = all

static func of(n: String) -> Material:
	return _all.get(n, _all.get("concrete"))

static func night(v: float) -> void:
	if windows:
		windows.set_shader_parameter("night", v)
		lamps.emission_energy_multiplier = v * 3.0
