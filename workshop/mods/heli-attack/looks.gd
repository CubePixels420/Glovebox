extends Node
# What the game's own paint and rust don't do here: woven cloth on the seats, quilted walls, tread plate on the floor and worn paint on
# what hangs under the wings. And over the helicopter's paint the seams and rivets of its sheets, dust, soot and bare edges.

const DIR := "res://glovebox/mods/heli-attack/"
# The material in the model: [picture, how deep its bumps are, how often it repeats in a metre, the colour under it, roughness, metallic]
const DRESS := {
	"p_cloth": ["cloth", 1.0, 3.0, Color(0.335, 0.335, 0.235), 0.95, 0.0],
	"p_quilt": ["quilt", 1.0, 2.0, Color(0.36, 0.375, 0.33), 0.9, 0.0],
	"p_plate": ["plate", 1.0, 2.0, Color(0.66, 0.67, 0.68), 0.6, 0.4],
	"p_redpaint": ["worn", 0.6, 1.3, Color(0.62, 0.05, 0.035), 0.55, 0.0],
	"p_white": ["worn", 0.6, 1.3, Color(0.80, 0.80, 0.76), 0.6, 0.0],
	"p_ball": ["worn", 0.6, 1.3, Color(0.88, 0.88, 0.85), 0.5, 0.0],
	"p_green2": ["worn", 0.8, 1.1, Color(0.155, 0.185, 0.125), 0.6, 0.1],
	"p_yellow": ["worn", 0.6, 1.3, Color(0.72, 0.53, 0.08), 0.6, 0.0],
	"p_steel": ["worn", 0.8, 1.4, Color(0.50, 0.51, 0.52), 0.45, 0.55],
	"p_black": ["worn", 0.8, 1.4, Color(0.075, 0.077, 0.08), 0.6, 0.2],
	"p_brass": ["worn", 0.5, 2.0, Color(0.62, 0.46, 0.20), 0.4, 0.6] }

const SKIN := "shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform sampler2D grime : filter_linear_mipmap, repeat_enable;
uniform float much;
uniform vec3 off;            // where the piece is on the helicopter
varying vec3 at;
varying vec3 way;
void vertex() { at = VERTEX + off; way = NORMAL; }
float seam(float d, float w) { float f = fwidth(d); return (1.0 - smoothstep(w, w + f * 1.5, abs(d))) * min(1.0, 2.0 * w / (f + 0.0001)); }
// A row of rivets on both sides of a seam. d: how far from it, l: how far along it
float rivets(float d, float l, float f) { vec2 q = vec2(abs(d) - 0.024, (fract(l / 0.06) - 0.5) * 0.06); return (1.0 - smoothstep(0.0055, 0.0055 + f * 1.5, length(q))) * min(1.0, 0.009 / (f + 0.0001)); }
float box(vec2 p, vec2 mid, vec2 half_) { vec2 q = abs(p - mid) - half_; return abs(length(max(q, 0.0)) + min(max(q.x, q.y), 0.0)); }
vec4 over(vec4 a, vec3 c, float k) { k = clamp(k, 0.0, 1.0); float o = k + a.a * (1.0 - k); return vec4((c * k + a.rgb * a.a * (1.0 - k)) / max(o, 0.0001), o); }
void fragment() {
	vec3 n = normalize(way);
	bool side = abs(n.x) > 0.55;
	float f = max(max(fwidth(at.x), fwidth(at.y)), fwidth(at.z));
	float x = abs(at.x);
	float a = texture(grime, vec2(at.z * 0.9 + at.x * 0.3, at.y * 0.35)).a;
	float b = texture(grime, at.zx * 0.31 + at.y * 0.11).a;
	float c = texture(grime, vec2(at.z + at.y * 0.7, at.x + at.y * 1.3) * 5.1).a;
	bool tail = at.z > 2.0 && at.y < 2.25;
	bool hood = at.y > 2.22 && at.z > -1.4 && at.z < 4.0;
	bool wing = x > 1.25 && at.y < 2.2 && at.z < 1.0;
	bool fin = at.z > 6.6;
	vec4 o = vec4(0.0);
	// The sun has bleached what looks up, dust has run down the sides and sits thick below.
	o = over(o, vec3(0.50, 0.48, 0.38), smoothstep(0.35, 0.9, n.y) * b * 0.20 * (0.4 + much) * step(0.001, much));
	o = over(o, vec3(0.050, 0.045, 0.035), side ? smoothstep(0.32, 0.95, a) * 0.40 * much : 0.0);
	if (!wing && !tail) { o = over(o, vec3(0.42, 0.32, 0.20), smoothstep(1.30, 0.45, at.y + 0.25 * a) * (0.35 + 0.65 * b) * 0.55 * much); }
	// What comes out of the two exhausts ends up along the tail.
	float back = at.z - 1.95;
	float soot = back > 0.0 ? smoothstep(0.0, 0.5, back) * exp(-back * 0.42) * smoothstep(1.0, 0.25, abs(at.y - 2.25 + back * 0.05)) : 0.0;
	o = over(o, vec3(0.018, 0.017, 0.016), soot * (0.45 + 0.55 * a) * (0.45 + 0.45 * much) * step(0.001, much));
	float line = 0.0;
	float row = 0.0;
	float along = side ? at.y : at.x;
	float z[8];
	if (hood) { z = float[](-0.96, -0.50, -0.02, 0.42, 0.90, 1.34, 1.75, 2.45); }
	else if (fin) { z = float[](7.05, 7.05, 7.05, 7.05, 7.05, 7.05, 7.05, 7.05); }
	else if (tail) { z = float[](2.05, 2.55, 3.20, 3.95, 4.62, 5.30, 5.95, 6.50); }
	else { z = float[](-3.86, -2.30, -1.66, -0.70, 0.27, 0.80, 1.30, 1.80); }
	if (!wing && at.z > -3.9) {
		for (int i = 0; i < 8; i++) { if (abs(at.z - z[i]) < 0.05) { line = max(line, seam(at.z - z[i], 0.0018)); row = max(row, rivets(at.z - z[i], along, f)); } }
		if (side && !hood && !fin) {
			float y = tail ? mix(1.38, 1.66, clamp((at.z - 2.0) / 5.2, 0.0, 1.0)) : at.z > 0.3 || at.z < -1.6 ? 1.20 : 0.595;
			if (at.z > -3.6) { line = max(line, seam(at.y - y, 0.0018)); row = max(row, rivets(at.y - y, at.z, f)); }
		}
		if (hood && side) { float y = at.y - 2.36; line = max(line, seam(y, 0.0018)); row = max(row, rivets(y, at.z, f)); }
		if (!side && at.y > 1.9 && !tail && !hood) { float d = x - 0.74; line = max(line, seam(d, 0.0018)); row = max(row, rivets(d, at.z, f)); }
	}
	if (fin && at.y > 1.6) {
		for (int i = 0; i < 4; i++) { float d = at.y - (2.15 + 0.38 * float(i)); if (abs(d) < 0.05) { row = max(row, rivets(d, at.z, f)); line = max(line, seam(d, 0.0015)); } }
	}
	if (wing) {
		for (int i = 0; i < 5; i++) { float d = x - (1.55 + 0.28 * float(i)); if (abs(d) < 0.05 && at.y > 1.75) { row = max(row, rivets(d, at.z, f)); line = max(line, seam(d, 0.0015)); } }
	}
	o = over(o, vec3(0.012, 0.013, 0.011), line * 0.7);
	o = over(o, vec3(0.34, 0.35, 0.31), row * 0.36);
	// Bare metal round the openings, where you step and on the edges that meet the air.
	float k = 0.0;
	if (side && !tail && !wing && !hood) {
		float d = min(box(at.zy, vec2(-0.70, 1.2875), vec2(0.90, 0.6475)), box(at.zy, vec2(-2.98, 1.36), vec2(0.62, 0.70)) + 0.02);
		k = smoothstep(0.075, 0.0, d) * (at.y < 0.85 ? 1.0 : 0.6);
	}
	if (wing && n.z < -0.4 || fin && n.z < -0.5) { k = 0.22; }
	if (hood && at.z < -0.60) { k = 0.25; }
	o = over(o, vec3(0.20, 0.205, 0.195), smoothstep(0.66, 0.74, c * 0.72 + k * 0.36 * (0.55 + 0.45 * much)) * step(0.01, k) * (k < 0.3 && (wing || fin || hood) ? 0.3 : 0.8) * step(0.001, much));
	ALBEDO = o.rgb;
	ROUGHNESS = 0.9;
	SPECULAR = 0.25;
	ALPHA = o.a;
}"

static var _pictures := {}
static var _shader: Shader
static var _sheets := {}     # the piece: its second skin

var ship: Node3D
var _mats := {}              # the piece: its material
var _t := 0.0

static func picture(n: String) -> Texture2D:
	if not _pictures.has(n):
		var b := FileAccess.get_file_as_bytes(DIR + n) if FileAccess.file_exists(DIR + n) else PackedByteArray()
		var i := Image.new()
		if b.is_empty() or i.load_jpg_from_buffer(b) != OK:
			_pictures[n] = null
		else:
			i.generate_mipmaps(n.ends_with("_n.jpg"))
			_pictures[n] = ImageTexture.create_from_image(i)
	return _pictures[n]

# The pieces of a model share their materials, so this is done once for all of them.
static func dress(root: Node) -> void:
	for m: MeshInstance3D in [root] + root.find_children("*", "MeshInstance3D", true, false) if root is MeshInstance3D else root.find_children("*", "MeshInstance3D", true, false):
		for s in m.mesh.get_surface_count() if m.mesh else 0:
			var mat := m.mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null or mat.has_meta(&"dressed") or not DRESS.has(mat.resource_name):
				continue
			var d: Array = DRESS[mat.resource_name]
			mat.set_meta(&"dressed", true)
			if picture(d[0] + ".jpg") == null:
				continue                # then it keeps the plain colour it has
			mat.albedo_texture = picture(d[0] + ".jpg")
			mat.albedo_color = d[3]
			mat.normal_texture = picture(d[0] + "_n.jpg")
			mat.normal_enabled = mat.normal_texture != null
			mat.normal_scale = d[1]
			mat.roughness = d[4]
			mat.metallic = d[5]
			mat.uv1_triplanar = true
			mat.uv1_scale = Vector3.ONE * float(d[2])
			mat.cull_mode = BaseMaterial3D.CULL_BACK
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

func _ready() -> void:
	dress(ship)

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or not is_instance_valid(ship):
		return
	_t = 1.0
	var body := ship.get_node_or_null(^"Body/Body") as MeshInstance3D
	if body == null:
		return
	_cover(body, "Body", Vector3.ZERO)
	# The soot of the first helicopter comes from one pipe in the middle. This one has two at the sides, and theirs is in the skin here.
	var soot := body.get_node_or_null(^"GloveboxSandySoot") as Node3D
	if soot:
		soot.visible = false
	var model := (load("res://glovebox/mods/heli/model.gd") as GDScript).call("root", DIR) as Node3D
	for m: MeshInstance3D in ship.find_children("DoorSkin_*", "MeshInstance3D", true, false):
		var n := str(m.name)
		var door := model.get_node_or_null(NodePath("Door_" + n.get_slice("_", 1))) as Node3D if model and n.count("_") == 1 else null
		if door:
			_cover(m, n.get_slice("_", 1).to_lower() + "door", door.position)

func _cover(m: MeshInstance3D, part: String, off: Vector3) -> void:
	if m.mesh == null:
		return
	if m.get_node_or_null(^"GloveboxSandySheets") == null:           # by this name the sandy cars mod leaves it alone
		if not _sheets.has(m.mesh):
			_sheets[m.mesh] = _over(m.mesh)
		if _sheets[m.mesh] == null:
			return
		if _shader == null:
			_shader = Shader.new()
			_shader.code = SKIN
		var mat := ShaderMaterial.new()
		mat.shader = _shader
		mat.set_shader_parameter("grime", (load("res://glovebox/mods/heli/wear.gd") as GDScript).call("grime"))
		mat.set_shader_parameter("off", off)
		var c := MeshInstance3D.new()
		c.name = "GloveboxSandySheets"
		c.mesh = _sheets[m.mesh]
		c.material_override = mat
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.visibility_range_end = 90.0
		c.set_meta(&"tld_no_wear", true)
		m.add_child(c)
		_mats[part] = mat
	# As dirty as the game says the piece is old.
	var level := 0
	var cond: Variant = ship.get("_cond")
	if cond is Dictionary:
		for k: Variant in cond:
			if str(k).to_lower() == part.to_lower():
				for s: Array in cond[k]:
					if is_instance_valid(s[0]) and (part != "Body" or str((s[0] as Node).get_meta(&"wear_part", "Body")) == "Body"):
						level = maxi(level, int(s[3]))
	if _mats.get(part):
		(_mats[part] as ShaderMaterial).set_shader_parameter("much", 0.0 if level == 0 and ship.get("clean") == true else [0.22, 0.5, 0.75, 1.0, 1.15][clampi(level, 0, 4)])

# What's painted of it, a hair further out.
static func _over(from: Mesh) -> ArrayMesh:
	var mat := from.surface_get_material(0) if from.get_surface_count() > 0 else null
	if mat == null or not mat.resource_name.begins_with("p_paint"):
		return null
	var a := from.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	for i in v.size():
		v[i] += n[i] * 0.0012
	var all := []
	all.resize(Mesh.ARRAY_MAX)
	all[Mesh.ARRAY_VERTEX] = v
	all[Mesh.ARRAY_NORMAL] = n
	all[Mesh.ARRAY_INDEX] = a[Mesh.ARRAY_INDEX]
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	return out
