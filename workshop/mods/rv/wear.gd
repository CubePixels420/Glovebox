extends RefCounted
# Wear for the RV's own body, inside and out, in the game's five steps: new, used, worn, old, rusty. Worn is how the model looks by
# itself. Below that the grime in its textures fades out, above it dirt or rust comes on top. The cream paint takes spray paint.

const PAINT := ["paint_cream", "paint_cream_house", "roof_white"]
const METAL := ["paint_green", "paint_rust_red", "paint_dark_green", "chrome", "dark_metal", "alu", "rust_metal", "steel_rim", "enamel_avocado", "enamel_brown"]
const PATTERN := ["fabric_plaid", "curtain", "blanket", "lino_floor", "wood_panel", "wood_light", "wood_dark", "carpet_brown", "carpet_orange", "fabric_green", "fabric_orange", "fabric_cream"]
const TIP := "rv_"
const START := 2
const CODE := """shader_type spatial;
render_mode %s;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec4 clean : source_color = vec4(1.0);
uniform float wear = 2.0;
uniform float rusts = 0.0;
uniform float plain = 1.0;
uniform float metallic = 0.0;
uniform float smoothness = 0.45;
void fragment() {
	vec3 t = texture(tex, UV).rgb;
	float fresh = clamp(1.0 - wear * 0.5, 0.0, 1.0);
	vec3 grime = clamp(t / max(clean.rgb, vec3(0.01)), vec3(0.0), vec3(1.6));
	grime = mix(grime, mix(max(grime, vec3(dot(grime, vec3(0.333)))), vec3(1.0), 0.88 * plain), fresh);
	vec3 c = grime * albedo_color.rgb * (1.0 + 0.12 * fresh * (1.0 - plain));
	float rough = 1.0 - smoothness - 0.12 * fresh * plain;
	float metal = metallic;
	float bad = clamp(wear - 2.0, 0.0, 2.0);
	if (bad > 0.0) {
		float n = texture(noise, UV * 0.61).r * 0.55 + texture(noise, UV * 2.3 + 0.37).r * 0.30 + texture(noise, UV * 9.1).r * 0.15;
		float fine = texture(noise, UV * 14.0).r;
		float dirt = smoothstep(0.30, 0.75, n) * min(bad, 1.0) * 0.45 + bad * 0.06;
		c = mix(c, c * vec3(0.52, 0.43, 0.33), dirt);
		float edge = 0.80 - bad * 0.105;
		float on = smoothstep(edge, edge + 0.045, n + (fine - 0.5) * 0.10) * rusts;
		c = mix(c, mix(vec3(0.075, 0.028, 0.012), vec3(0.24, 0.085, 0.025), fine), on);
		float stain = smoothstep(edge + 0.02, edge + 0.14, n) * (1.0 - rusts);
		c = mix(c, c * vec3(0.30, 0.23, 0.16), stain * 0.85);
		rough = mix(rough, 0.95, max(on, dirt));
		metal = mix(metal, 0.0, on);
	}
	ALBEDO = c;
	ROUGHNESS = clamp(rough, 0.12, 1.0);
	METALLIC = metal;
}
"""

static var _shaders := {}
static var _noise: Texture2D
static var _clean := {}          # material: its color without the grime

static func _shader(two_sided: bool) -> Shader:
	if not _shaders.has(two_sided):
		var s := Shader.new()
		s.code = CODE % ("cull_disabled" if two_sided else "cull_back")
		_shaders[two_sided] = s
	return _shaders[two_sided]

static func _speckle() -> Texture2D:
	if _noise == null:
		var f := FastNoiseLite.new()
		f.seed = 7
		f.frequency = 0.02
		f.fractal_octaves = 3
		var im := f.get_seamless_image(256, 256)
		im.generate_mipmaps()
		_noise = ImageTexture.create_from_image(im)
	return _noise

# The lighter half of a texture is what it was like before it got dirty.
static func _color_of(m: BaseMaterial3D) -> Color:
	if not _clean.has(m):
		var im := m.albedo_texture.get_image().duplicate() as Image
		if im.is_compressed():
			im.decompress()
		im.clear_mipmaps()
		im.resize(32, 32, Image.INTERPOLATE_LANCZOS)
		var all: Array[Color] = []
		for i in 1024:
			all.append(im.get_pixel(i % 32, i / 32))
		all.sort_custom(func(a: Color, b: Color) -> bool: return a.get_luminance() > b.get_luminance())
		var sum := Vector3.ZERO
		for i in 420:
			sum += Vector3(all[i].r, all[i].g, all[i].b)
		_clean[m] = Color(sum.x / 420.0, sum.y / 420.0, sum.z / 420.0)
	return _clean[m]

static func takes(m: Material) -> bool:
	return m is BaseMaterial3D and (m as BaseMaterial3D).albedo_texture != null and (m as BaseMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and (m.resource_name in PAINT or m.resource_name in METAL or m.resource_name in PATTERN or m.resource_name.contains("plastic") or m.resource_name.contains("vinyl") or m.resource_name in ["rubber", "laminate_top"])

static func tip_of(m: Material) -> String:
	return TIP + "paint" if m.resource_name in PAINT else TIP + m.resource_name

static func ours(s: Array) -> bool:
	return str(s[2]).begins_with(TIP)

static func made(m: BaseMaterial3D, level: float) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = _shader(m.cull_mode == BaseMaterial3D.CULL_DISABLED)
	var c := _color_of(m)
	out.set_shader_parameter(&"tex", m.albedo_texture)
	out.set_shader_parameter(&"noise", _speckle())
	out.set_shader_parameter(&"clean", c)
	out.set_shader_parameter(&"albedo_color", c * m.albedo_color)
	out.set_shader_parameter(&"wear", level)
	out.set_shader_parameter(&"rusts", 1.0 if m.resource_name in PAINT or m.resource_name in METAL else 0.0)
	out.set_shader_parameter(&"plain", 0.0 if m.resource_name in PATTERN else 1.0)
	out.set_shader_parameter(&"metallic", m.metallic)
	out.set_shader_parameter(&"smoothness", 1.0 - m.roughness)
	return out
