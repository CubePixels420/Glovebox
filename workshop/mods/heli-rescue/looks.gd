extends Node
# What the game's own paint and rust don't do here: its tires and rims on the legs, its worn steel and plastic on the rotors and the
# winch, and over the paint the seams and rivets of the metal sheets, dust that has run down and paint worn off where people climb in.

const TEX := "res://assets/shared/textures/"
const PARTS := "res://assets/items/pickupable/parts/_shared/tire03_meshes/"
const MINE := "heli-rescue/"
# The material in the model: [picture, bumps, how deep those are, how often it repeats in a metre, the colour over it]
const DRESS := {
	"p_dark": [TEX + "plastic_bakelite2_512_albedo.png", TEX + "damaged_rubber_0_5x0_5_512_normal.png", 0.5, 2.0, Color(0.20, 0.20, 0.21)],
	"p_metal": [TEX + "metal_steel_scratched_1k_albedo.png", TEX + "metal_steel_scratched_1k_normal.png", 0.6, 2.0, Color(0.66, 0.67, 0.69)],
	"p_band": [TEX + "fem01.jpg", TEX + "metal_steel_rusted_1k_normal.png", 0.5, 1.5, Color(0.95, 0.94, 0.90)],
	"p_white": [TEX + "fem01.jpg", TEX + "metal_steel_rusted_1k_normal.png", 0.5, 1.5, Color(0.95, 0.94, 0.90)],
	"p_yellow": [TEX + "fem01.jpg", TEX + "metal_steel_rusted_1k_normal.png", 0.6, 2.0, Color(1.0, 0.66, 0.08)],
	"p_redp": [TEX + "fem01.jpg", TEX + "metal_steel_rusted_1k_normal.png", 0.6, 2.0, Color(0.85, 0.08, 0.05)] }
# [x, height of the middle, z, how much smaller than on a car, how much narrower]
const WHEELS := [[-1.0, 0.227, 1.22, 0.783, 0.95], [1.0, 0.227, 1.22, 0.783, 0.95], [-0.125, 0.179, -2.74, 0.623, 0.64], [0.125, 0.179, -2.74, 0.623, 0.64]]

const SKIN := "shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform sampler2D grime : filter_linear_mipmap, repeat_enable;
uniform float much;
uniform vec3 off;
uniform float matte;
varying vec3 at;
varying vec3 way;
void vertex() { at = VERTEX + off; way = NORMAL; }
float seam(float d, float w) { float f = fwidth(d); return (1.0 - smoothstep(w, w + f * 1.5, abs(d))) * min(1.0, 2.0 * w / (f + 0.0001)); }
// A row of rivets on both sides of a seam. d: how far from it, l: how far along it
float rivets(float d, float l, float f) { vec2 q = vec2(abs(d) - 0.022, (fract(l / 0.06) - 0.5) * 0.06); return (1.0 - smoothstep(0.005, 0.005 + f * 1.5, length(q))) * min(1.0, 0.009 / (f + 0.0001)); }
float edge(vec2 p, vec2 lo, vec2 hi) { vec2 q = abs(p - (lo + hi) * 0.5) - (hi - lo) * 0.5; return abs(length(max(q, 0.0)) + min(max(q.x, q.y), 0.0)); }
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
	// The black in front is dull, so that it doesn't dazzle the pilot.
	o = over(o, vec3(0.040, 0.041, 0.044) * (0.75 + 0.5 * b), 0.62 * matte);
	// The sun has bleached what looks up, the dust has run down the sides and sits thick below.
	o = over(o, vec3(0.62, 0.50, 0.40), smoothstep(0.35, 0.9, way.y) * b * 0.15 * (0.3 + much) * step(0.001, much));
	o = over(o, vec3(0.07, 0.045, 0.03), side ? smoothstep(0.34, 0.95, a) * 0.34 * much : 0.0);
	o = over(o, vec3(0.42, 0.31, 0.19), smoothstep(1.25, 0.45, at.y + 0.25 * a) * (0.35 + 0.65 * b) * 0.50 * much);
	float row = 0.0;
	float line = 0.0;
	bool boom = at.z > 2.3 && at.y < 2.45;
	bool hood = at.y > 2.34 && at.z < 2.3;
	if (at.z > -3.45) {
		float z[6] = float[](-2.62, -1.68, -0.18, 0.86, 1.24, 1.94);
		if (boom) { z = float[](2.40, 3.00, 4.05, 4.62, 5.34, 5.90); }
		if (hood) { z = float[](-1.05, -0.45, 0.10, 0.66, 1.74, 2.06); }
		if (at.y > 2.6 && at.z > 5.0) { z = float[](6.0, 6.0, 6.0, 7.05, 7.05, 7.05); }
		for (int i = 0; i < 6; i++) { if (abs(at.z - z[i]) < 0.05) { line = max(line, seam(at.z - z[i], 0.0017)); row = max(row, rivets(at.z - z[i], around, f)); } }
		float y = boom ? mix(1.50, 1.74, (at.z - 2.3) / 3.1) : at.y > 2.6 && at.z > 5.0 ? 3.10 : hood ? 2.44 : at.y < 0.8 ? 0.70 : 1.395;
		if (side && (at.z > 0.86 || at.y < 0.8 || hood) && abs(at.y - y) < 0.05) { line = max(line, seam(at.y - y, 0.0017)); row = max(row, rivets(at.y - y, at.z, f)); }
	}
	o = over(o, vec3(0.03, 0.012, 0.010), line * 0.70);
	o = over(o, vec3(0.36, 0.20, 0.16), row * 0.38);
	// Bare metal round the doors, and most of it where you step.
	if (side && at.z < 0.2 && at.y < 2.2) {
		float d = min(edge(at.zy, vec2(-1.655, 0.905), vec2(-0.305, 2.10)), edge(at.zy, vec2(-2.56, 0.905), vec2(-1.70, 2.07)) + 0.02);
		float k = smoothstep(0.07, 0.0, d) * (at.y < 0.97 ? 1.0 : 0.6);
		o = over(o, vec3(0.30, 0.29, 0.28), smoothstep(0.66, 0.74, c * 0.72 + k * 0.36 * (0.5 + 0.5 * much)) * step(0.01, k) * 0.8 * step(0.001, much));
	}
	ALBEDO = o.rgb;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	ALPHA = o.a;
}"

static var _shader: Shader
static var _sheets := {}     # the mesh it lies on: the sheet
static var _steel: StandardMaterial3D

var ship: Node3D
var _mats: Array[ShaderMaterial] = []
var _t := 0.0

# ---------- before the game hands out its wear ----------

static func _try(path: String) -> Resource:
	return load(path) if ResourceLoader.exists(path) else null

# The game's own tires and rims, smaller. The ones in the model stay where there are none.
static func wheels(body: Node) -> void:
	var spare := body.get_node_or_null(^"Wheels") as Node3D if body else null
	var tire := _try(PARTS + "gumi.res") as Mesh
	var rim := _try(PARTS + "felni.res") as Mesh
	if spare == null or tire == null or rim == null or body.has_node(^"Tires"):
		return
	spare.visible = false
	for m: Node in [spare] + spare.get_children():
		m.set_meta(&"tld_no_wear", true)
	var all := Node3D.new()
	all.name = "Tires"
	body.add_child(all)
	for w: Array in WHEELS:
		for q: Array in [[tire, "Tire", "gumi"], [rim, "Rim", "metals"]]:
			var m := MeshInstance3D.new()
			m.name = "%s%d" % [q[1], all.get_child_count()]
			m.mesh = q[0]
			m.transform = Transform3D(Basis(Vector3.UP, PI if float(w[0]) < 0.0 else 0.0).scaled(Vector3(w[3] * w[4] * 1.25, w[3], w[3])), Vector3(w[0], w[1], w[2]))
			m.set_meta(&"tld_cond", [MINE + str(q[1]), q[2], false, []])
			m.set_meta(&"wear_part", "Skids")
			all.add_child(m)

# What gets no wear of its own (the rotors, small things in a colour) gets the game's pictures. The pieces share their materials with
# those on the other helicopters of this kind, so it's done once.
static func dress(root: Node) -> void:
	for m: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not m.has_meta(&"tld_no_wear") or m.mesh == null:
			continue
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null or mat.has_meta(&"dressed") or not DRESS.has(mat.resource_name):
				continue
			mat.set_meta(&"dressed", true)
			_wear(mat, DRESS[mat.resource_name])

static func _wear(mat: StandardMaterial3D, d: Array) -> void:
	var pic := _try(d[0]) as Texture2D
	var bumps := _try(d[1]) as Texture2D
	if pic == null or bumps == null:
		return                      # then it keeps the plain colour it has
	mat.albedo_texture = pic
	mat.albedo_color = d[4]
	mat.normal_enabled = true
	mat.normal_texture = bumps
	mat.normal_scale = d[2]
	mat.uv1_scale = Vector3.ONE * float(d[3])

# For the cable.
static func steel() -> StandardMaterial3D:
	if _steel == null:
		_steel = StandardMaterial3D.new()
		_steel.albedo_color = Color(0.30, 0.30, 0.31)
		_steel.metallic = 0.5
		_steel.roughness = 0.5
		_wear(_steel, DRESS["p_metal"])
		_steel.uv1_triplanar = true
		_steel.uv1_world_triplanar = false
	return _steel

# ---------- over the paint ----------

func _ready() -> void:
	dress(ship)

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or not is_instance_valid(ship):
		return
	_t = 1.0
	if _mats.is_empty():
		_make()
	# The soot behind the exhaust is made for the first helicopter, and this one's pipe is somewhere else.
	var soot := ship.get_node_or_null(^"Body/Body/GloveboxSandySoot") as MeshInstance3D
	if soot and soot.material_override is ShaderMaterial:
		(soot.material_override as ShaderMaterial).set_shader_parameter("pipe", ship.call("_sz", "pipe"))
	var level := 0
	var cond: Variant = ship.get("_cond")
	for s: Array in (cond as Dictionary).get("Body", []) if cond is Dictionary else []:
		if is_instance_valid(s[0]) and str((s[0] as Node).get_meta(&"wear_part", "Body")) == "Body":
			level = maxi(level, int(s[3]))
	for m in _mats:
		m.set_shader_parameter("much", 0.0 if level == 0 and ship.get("clean") == true else [0.18, 0.5, 0.75, 1.0, 1.15][clampi(level, 0, 4)])

func _make() -> void:
	var w := load("res://glovebox/mods/heli/wear.gd") as GDScript
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SKIN
	var inv := ship.global_transform.affine_inverse()
	for m: MeshInstance3D in ship.find_children("*", "MeshInstance3D", true, false):
		var n := str(m.name)
		if m.mesh == null or not (n in ["Body", "Body_band", "Body_low"] or n.begins_with("DoorSkin_") and not n.contains("rubber")) or m.has_node(^"GloveboxSandySheets"):
			continue
		if not _sheets.has(m.mesh):
			_sheets[m.mesh] = _over(m.mesh)
		if _sheets[m.mesh] == null:
			continue
		var mat := ShaderMaterial.new()
		mat.shader = _shader
		mat.set_shader_parameter("grime", w.call("grime") if w else null)
		mat.set_shader_parameter("matte", 1.0 if n.ends_with("_low") else 0.0)
		# Doors have their own middle. Shut or open, the seams on them stay where they are.
		var door := _door_of(m)
		mat.set_shader_parameter("off", (door.get("base") as Transform3D).origin if door and n.begins_with("DoorSkin_") and not n.contains("Hood") else (inv * m.global_transform).origin)
		if n.contains("Hood"):
			continue
		_mats.append(mat)
		var s := MeshInstance3D.new()
		s.name = "GloveboxSandySheets"           # by this name the sandy cars mod leaves it alone
		s.mesh = _sheets[m.mesh]
		s.material_override = mat
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s.visibility_range_end = 90.0
		s.set_meta(&"tld_no_wear", true)
		m.add_child(s)

func _door_of(m: Node) -> Node:
	var p := m.get_parent()
	while p != null and p != ship:
		if p is VehicleOpening:
			return p
		p = p.get_parent()
	return null

# The same piece, a hair further out.
static func _over(from: Mesh) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var some := false
	var a := from.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	for i: int in a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size())):
		some = true
		st.set_normal(nm[i])
		st.add_vertex(v[i] + nm[i] * 0.0012)
	return st.commit() if some else null
