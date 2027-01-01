extends Node
# What the game's own paint and rust don't do here: cloth that looks like cloth, scratched steel on the guns, and over the paint the
# seams and rivets of the metal sheets, dust that has run down and paint that's worn off where people climb in.

const TEX := "res://assets/shared/textures/"
const LINEN := "res://assets/items/cars/targonca/targonca_videoblocks-dirty-linen-fabric-closeup-background_s6k2c181_thumbnail-full01.jpg"      # the cover of the game's truck
const WORN := "worn"         # the blotches and streaks of the Helicopter mod, for plain paint
# The material in the model: [picture, bumps, how deep those are, the colour over it]. They repeat once in about a metre, like on the game's cars.
const DRESS := {
	"p_canvas": [LINEN, TEX + "fabric_jute_matting2_512_normal.png", 0.8, Color(0.44, 0.44, 0.29)],
	"p_quilt": [LINEN, TEX + "fabric_jute_matting2_512_normal.png", 0.5, Color(0.45, 0.47, 0.37)],
	"p_gun": [TEX + "metal_steel_scratched_1k_albedo.png", TEX + "metal_steel_scratched_1k_normal.png", 0.5, Color(0.19, 0.195, 0.21)],
	"p_metal": [TEX + "metal_steel_scratched_1k_albedo.png", TEX + "metal_steel_scratched_1k_normal.png", 0.6, Color(0.85, 0.86, 0.88)],
	"p_dark": [TEX + "plastic_bakelite2_512_albedo.png", TEX + "plastic_bakelite2_512_normal.png", 0.6, Color(0.20, 0.20, 0.21)],
	"p_rubber": [TEX + "damaged_rubber_0_5x0_5_512_albedo.png", TEX + "damaged_rubber_0_5x0_5_512_normal.png", 0.6, Color(0.45, 0.45, 0.45)],
	"p_brass": [TEX + "metal_steel_brushed_1k_albedo.png", TEX + "metal_steel_brushed_1k_normal.png", 0.5, Color(0.95, 0.70, 0.30)],
	"p_white": [WORN, TEX + "metal_steel_rusted_1k_normal.png", 0.4, Color(0.72, 0.70, 0.61)],
	"p_red": [WORN, TEX + "metal_steel_rusted_1k_normal.png", 0.4, Color(0.55, 0.04, 0.03)] }

const SKIN := "shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform sampler2D grime : filter_linear_mipmap, repeat_enable;
uniform float much;
varying vec3 at;
varying vec3 way;
void vertex() { at = VERTEX; way = NORMAL; }
float seam(float d, float w) { float f = fwidth(d); return (1.0 - smoothstep(w, w + f * 1.5, abs(d))) * min(1.0, 2.0 * w / (f + 0.0001)); }
// A row of rivets on both sides of a seam. d: how far from it, l: how far along it
float rivets(float d, float l, float f) { vec2 q = vec2(abs(d) - 0.022, (fract(l / 0.055) - 0.5) * 0.055); return (1.0 - smoothstep(0.0055, 0.0055 + f * 1.5, length(q))) * min(1.0, 0.009 / (f + 0.0001)); }
vec4 over(vec4 a, vec3 c, float k) { k = clamp(k, 0.0, 1.0); float o = k + a.a * (1.0 - k); return vec4((c * k + a.rgb * a.a * (1.0 - k)) / max(o, 0.0001), o); }
void fragment() {
	vec3 n = abs(normalize(way));
	bool side = n.x > 0.55;
	float f = max(max(fwidth(at.x), fwidth(at.y)), fwidth(at.z));
	float around = side ? at.y : at.x;
	float a = texture(grime, vec2(at.z * 0.9 + at.x * 0.3, at.y * 0.35)).a;
	float b = texture(grime, at.zx * 0.31 + at.y * 0.11).a;
	float c = texture(grime, vec2(at.z + at.y * 0.7, at.x + at.y * 1.3) * 5.1).a;
	vec4 o = vec4(0.0);
	// The sun has bleached what looks up, the dust has run down the sides and sits thick below.
	o = over(o, vec3(0.50, 0.47, 0.33), smoothstep(0.35, 0.9, way.y) * b * 0.16 * (0.4 + much) * step(0.001, much));
	o = over(o, vec3(0.055, 0.045, 0.030), side ? smoothstep(0.32, 0.95, a) * 0.42 * much : 0.0);
	o = over(o, vec3(0.42, 0.31, 0.19), smoothstep(1.35, 0.50, at.y + 0.25 * a) * (0.35 + 0.65 * b) * 0.55 * much);
	float row = 0.0;
	float line = 0.0;
	bool boom = at.z > 2.95 && at.y < 2.3;
	bool hood = at.y > 2.215 && at.z > -1.2 && at.z < 2.6;
	if (at.z > -2.98 && at.y < 2.75) {
		// Where they're joined round the body.
		float z[6] = float[](-2.56, -1.84, -0.62, 0.25, 1.62, 2.06);
		if (boom) { z = float[](3.30, 4.12, 4.98, 5.48, 6.32, 7.20); }
		if (hood) { z = float[](-0.66, -0.12, 0.36, 1.00, 2.09, 2.44); }
		for (int i = 0; i < 6; i++) { if (abs(at.z - z[i]) < 0.05) { line = max(line, seam(at.z - z[i], 0.0018)); row = max(row, rivets(at.z - z[i], around, f)); } }
		// And along it.
		if (side && !hood) {
			float y = boom ? mix(1.50, 1.83, (at.z - 2.95) / 5.4) : at.z < -1.7 || at.z > 0.9 ? 1.13 : 0.70;
			if (at.z < 7.4) { line = max(line, seam(at.y - y, 0.0018)); row = max(row, rivets(at.y - y, at.z, f)); }
		}
		if (!side && at.y > 1.9 && !boom && !hood) { float x = abs(at.x) - 0.78; line = max(line, seam(x, 0.0018)); row = max(row, rivets(x, at.z, f)); }
	}
	o = over(o, vec3(0.012, 0.012, 0.010), line * 0.75);
	o = over(o, vec3(0.30, 0.30, 0.25), row * 0.34);
	// Bare metal round the openings, along the lower edge and on top where you step.
	if (side && at.z < 1.0) {
		vec2 q = abs(vec2(at.z + 0.23, at.y - 1.405)) - vec2(1.09, 0.605);
		float d = abs(length(max(q, 0.0)) + min(max(q.x, q.y), 0.0));
		vec2 r = abs(vec2(at.z + 2.60, at.y - 1.30)) - vec2(0.56, 0.66);
		d = min(d, abs(length(max(r, 0.0)) + min(max(r.x, r.y), 0.0)) + 0.02);
		float k = smoothstep(0.075, 0.0, d) * (at.y < 0.95 ? 1.0 : 0.62);
		o = over(o, vec3(0.21, 0.21, 0.195), smoothstep(0.66, 0.74, c * 0.72 + k * 0.36 * (0.55 + 0.45 * much)) * step(0.01, k) * 0.8 * step(0.001, much));
	}
	ALBEDO = o.rgb;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	ALPHA = o.a;
}"

static var _shader: Shader
static var _sheet: ArrayMesh
static var _from: Mesh

var ship: Node3D
var _mat: ShaderMaterial
var _t := 0.0

# The pieces of a model share their materials, so this is done once for all of them.
static func dress(root: Node, only: Array) -> void:
	for m: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count() if m.mesh else 0:
			var mat := m.mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null or mat.has_meta(&"dressed") or not mat.resource_name in only or not DRESS.has(mat.resource_name):
				continue
			mat.set_meta(&"dressed", true)
			if mat.albedo_texture == null:
				put(mat, DRESS[mat.resource_name])

# What isn't in the game any more is left out. Then it keeps the plain colour it has.
static func put(mat: StandardMaterial3D, d: Array) -> void:
	var pic: Texture2D = null
	if d[0] == WORN:
		pic = (load("res://glovebox/mods/heli/wear.gd") as GDScript).call("grime", true)
	elif ResourceLoader.exists(d[0]):
		pic = load(d[0])
	if pic == null:
		return
	mat.albedo_texture = pic
	mat.albedo_color = d[3]
	if ResourceLoader.exists(d[1]):
		mat.normal_enabled = true
		mat.normal_texture = load(d[1])
		mat.normal_scale = d[2]

func _ready() -> void:
	dress(ship, ["p_canvas", "p_quilt", "p_white", "p_red", "p_brass"])

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or not is_instance_valid(ship):
		return
	_t = 1.0
	var body := ship.get_node_or_null(^"Body/Body") as MeshInstance3D
	if body == null or body.mesh == null:
		return
	if _mat == null:
		_make(body)
	# The soot behind the exhaust is made for the first helicopter, and this one's pipe is somewhere else.
	var soot := body.get_node_or_null(^"GloveboxSandySoot") as MeshInstance3D
	if soot and soot.material_override is ShaderMaterial:
		(soot.material_override as ShaderMaterial).set_shader_parameter("pipe", ship.call("_sz", "pipe"))
	if _mat == null:
		return
	var level := 0
	var cond: Variant = ship.get("_cond")
	for s: Array in (cond as Dictionary).get("Body", []) if cond is Dictionary else []:
		if is_instance_valid(s[0]) and str((s[0] as Node).get_meta(&"wear_part", "Body")) == "Body":
			level = maxi(level, int(s[3]))
	_mat.set_shader_parameter("much", 0.0 if level == 0 and ship.get("clean") == true else [0.22, 0.5, 0.75, 1.0, 1.15][clampi(level, 0, 4)])

func _make(body: MeshInstance3D) -> void:
	if _sheet == null or _from != body.mesh:
		_from = body.mesh
		_sheet = _over([body] + body.get_children() + body.get_parent().get_children())
	if _sheet == null:
		return
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SKIN
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_mat.set_shader_parameter("grime", (load("res://glovebox/mods/heli/wear.gd") as GDScript).call("grime"))
	var m := MeshInstance3D.new()
	m.name = "GloveboxSandySheets"           # by this name the sandy cars mod leaves it alone
	m.mesh = _sheet
	m.material_override = _mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visibility_range_end = 90.0
	m.set_meta(&"tld_no_wear", true)
	body.add_child(m)

# Everything that's painted and doesn't move, a hair further out.
static func _over(from: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var some := false
	for n: Node in from:
		var m := n as MeshInstance3D
		if m == null or m.mesh == null or not str(m.name) in ["Body", "Body_band", "Slide_L", "Slide_R"]:
			continue
		var mat := m.mesh.surface_get_material(0)
		if mat == null or not mat.resource_name in ["p_paint", "p_band"]:
			continue
		var a := m.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var nm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		for i: int in a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size())):
			some = true
			st.set_normal(nm[i])
			st.add_vertex(v[i] + nm[i] * 0.0012)
	return st.commit() if some else null
