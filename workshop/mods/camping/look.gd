extends RefCounted
# The furniture out of its files, and what the carpets are made of.

const DIR := "res://glovebox/mods/camping/"
const LONG := 3.4            # the awning is 3.43 m long and comes out 2.35 m
const WIDE := 2.35
const FOLDED := 1.2          # a carpet you carry is folded once, so the roll is half as long
const THICK := 0.078         # radius of the whole roll
const CORE := 0.015
const FRINGE := 0.055

# [name in the menu, picture, colour of the fringes (none: a border only), back side]
const RUGS := {
	desert = ["Outdoor carpet, desert", Color(0.80, 0.70, 0.52)],
	terracotta = ["Outdoor carpet, terracotta", Color(0.78, 0.66, 0.48)],
	blue = ["Outdoor carpet, blue stripes", Color(0, 0, 0, 0)],
	green = ["Outdoor carpet, green checks", Color(0, 0, 0, 0)],
	grey = ["Outdoor carpet, grey diamonds", Color(0.72, 0.71, 0.68)],
	black = ["Outdoor carpet, black and white", Color(0, 0, 0, 0)],
	sand = ["Outdoor carpet, sand", Color(0.70, 0.60, 0.43)],
	sunset = ["Outdoor carpet, sunset", Color(0, 0, 0, 0)],
	wrench = ["Outdoor carpet, crossed-out wrench", Color(0, 0, 0, 0)],
}

static var _parts := {}
static var _paints := {}

static func add(to: Node3D, n: String, tint := Color.WHITE) -> MeshInstance3D:
	if _parts.is_empty():
		_parts["none"] = null
		for f: String in ["wood.glb", "lawn.glb", "slat.glb", "camp.glb"]:
			var doc := GLTFDocument.new()
			var st := GLTFState.new()
			if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + f), "", st) != OK:
				continue
			var made := doc.generate_scene(st)
			for m: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
				_parts[str(m.name)] = m.mesh
			made.free()
	var m := MeshInstance3D.new()
	m.name = n
	m.mesh = _parts.get(n)
	if tint != Color.WHITE and m.mesh:
		var key := n + tint.to_html()
		if not _paints.has(key):
			var p := m.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
			p.albedo_color = tint
			_paints[key] = p
		m.material_override = _paints[key]
	m.visibility_range_end = 110.0
	m.set_meta(&"tld_no_wear", true)
	to.add_child(m)
	return m

# ---------- carpet ----------

# Where on the picture a spot on the carpet is. The border stays as wide as it is on the big one, and what's inside it gives. On a
# small mat the border gets narrower with it.
const PICK := """
const vec2 FULL = vec2(3.4, 2.35);
vec2 pick(vec2 m) {
	float b = 0.34 * clamp(min(size.x / FULL.x, size.y / FULL.y) * 1.25, 0.12, 1.0);
	vec2 in_ = clamp((m - b) / max(size - 2.0 * b, vec2(0.001)), 0.0, 1.0) * (FULL - 0.68) + 0.34;
	vec2 lo = m * 0.34 / b;
	vec2 hi = FULL - (size - m) * 0.34 / b;
	vec2 at_ = mix(mix(in_, lo, step(m, vec2(b))), hi, step(size - m, vec2(b)));
	return clamp(at_ / FULL, 0.0, 1.0);
}
"""

# One shader for the part that lies on the ground and for the roll. The pattern on the roll is worked out from how much is still
# rolled up, so it turns by itself and the pattern stays where it is on the cloth.
const CODE := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D pic : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 fringe : source_color = vec4(0.0);
uniform bool roll = false;
uniform float edge = 99.0;      // how far it is laid out, in metres
uniform float radius = 0.078;
uniform float folded = 0.0;     // 1: folded once, so the roll shows half of it
uniform vec2 size = vec2(3.4, 2.35);      // of this one, in metres
uniform float every = 0.0;      // a very long one has the pattern again and again, mirrored: this long each
%s
varying vec3 at;                // laid: metres along, metres across, which kind. roll: turn, along the roll, which kind

void vertex() {
	at = vec3(UV, UV2.x);
}

float weave(vec2 m, out float seen) {
	vec2 k = vec2(m.x / 0.0065, m.y / 0.011);
	seen = 1.0 - smoothstep(0.22, 0.55, max(fwidth(k.x), fwidth(k.y)));
	float over = 0.5 + 0.5 * cos(6.2832 * k.x);
	float along = 0.5 + 0.5 * cos(6.2832 * (k.y + 0.5 * floor(k.x)));
	return mix(1.0, 0.62 + 0.38 * over * (0.55 + 0.45 * along), seen);
}

void fragment() {
	float seen;
	vec3 c;
	ROUGHNESS = 0.92;
	SPECULAR = 0.22;
	if (roll) {
		if (at.z > 0.5) {           // the ends, where you see the layers
			float r = at.y;
			float turn = r * radius / 0.0072 + at.x;
			float f = fract(turn);
			float w = fwidth(r * radius / 0.0072);
			float line = mix(smoothstep(0.0, 0.25, f) * (1.0 - smoothstep(0.7, 1.0, f)), 0.55, smoothstep(0.3, 0.9, w));
			c = texture(pic, vec2(0.02 + r * 0.6, 0.5)).rgb * (0.12 + 0.5 * line);
			c *= smoothstep(0.10, 0.22, r);
		} else {
			float s = edge + at.x * 6.2832 * radius;
			float v = mix(at.y, 0.5 + 0.5 * at.y, folded);
			c = texture(pic, pick(vec2(clamp(s, 0.0, size.x), v * size.y))).rgb;
			c = mix(c, vec3(dot(c, vec3(0.34))), 0.25) * 0.62;      // the back: the same pattern, paler
			c *= weave(vec2(s, v * size.y), seen);
		}
	} else {
		if (at.x > edge) discard;
		vec2 on = at.xy;
		if (every > 0.0) on.x = abs(mod(at.x + every, 2.0 * every) - every);
		if (at.z > 0.5 && at.z < 1.5) {        // fringes: threads with nothing in between
			float k = at.y / 0.021;
			float w = fwidth(k);
			float d = abs(fract(k) - 0.5 + 0.10 * sin(at.y * 91.0 + at.x * 40.0));
			if (w < 0.5 && d > 0.30) discard;
			c = fringe.rgb * (0.75 + 0.25 * cos(d * 6.0)) * (0.9 + 0.1 * sin(floor(k) * 7.3));
		} else {
			c = texture(pic, pick(on)).rgb * weave(at.xy, seen);
			if (at.z > 1.5) c *= 0.45;           // the edge down to the ground
			if (!FRONT_FACING) c *= 0.55;
		}
	}
	ALBEDO = c;
}
"""
static var _shader: Shader
static var _pics := {}

static func cloth(style: String, roll: bool) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CODE % PICK
	if not _pics.has(style):
		var im := Image.new()
		if im.load_png_from_buffer(FileAccess.get_file_as_bytes(DIR + "rug_%s.png" % style)) == OK:
			im.generate_mipmaps()
			_pics[style] = ImageTexture.create_from_image(im)
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("pic", _pics.get(style))
	m.set_shader_parameter("fringe", RUGS[style][1])
	m.set_shader_parameter("roll", roll)
	return m

# What you see before it lies there: the carpet itself, see-through, also where the ground is in the way.
const GHOST := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D pic : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 size = vec2(1.0);
uniform bool fine = true;
%s
void fragment() {
	vec2 m = UV * size;
	vec2 rim = min(m, size - m);
	float line = 1.0 - step(0.02, min(rim.x, rim.y));
	vec3 c = texture(pic, pick(m)).rgb;
	vec3 edge = fine ? vec3(1.0) : vec3(1.0, 0.25, 0.15);
	ALBEDO = mix(fine ? c : mix(c, vec3(0.9, 0.1, 0.05), 0.5), edge, line);
	ALPHA = mix(0.62, 0.95, line);
}
"""
static var _ghost: Shader
static func ghost(style: String) -> ShaderMaterial:
	if _ghost == null:
		_ghost = Shader.new()
		_ghost.code = GHOST % PICK
	var m := ShaderMaterial.new()
	m.shader = _ghost
	m.render_priority = 20
	m.set_shader_parameter("pic", cloth(style, false).get_shader_parameter("pic"))
	return m

# How thick the roll still is with this many metres on it.
static func thick(metres: float) -> float:
	return sqrt(lerpf(CORE * CORE, THICK * THICK, clampf(metres / LONG, 0.0, 1.0)))

static var _roll: ArrayMesh
# A cylinder along X, 1 m long and 1 m in radius. The turn starts at the bottom and goes forward and up.
static func roll_mesh() -> ArrayMesh:
	if _roll:
		return _roll
	const N := 28
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in N:
		for q: Array in [[i, 0.0], [i + 1, 1.0], [i + 1, 0.0], [i, 0.0], [i, 1.0], [i + 1, 1.0]]:
			var a: float = TAU * q[0] / N
			st.set_uv(Vector2(float(q[0]) / N, q[1]))
			st.set_uv2(Vector2.ZERO)
			st.set_normal(Vector3(0, -cos(a), -sin(a)))
			st.add_vertex(Vector3(float(q[1]) - 0.5, -cos(a), -sin(a)))
		for side: float in [-0.5, 0.5]:
			for q: Array in ([[i, 1.0], [i + 1, 1.0], [i, 0.0]] if side < 0.0 else [[i + 1, 1.0], [i, 1.0], [i, 0.0]]):
				var a: float = TAU * q[0] / N
				st.set_uv(Vector2(float(q[0]) / N, q[1]))
				st.set_uv2(Vector2(1, 0))
				st.set_normal(Vector3(signf(side), 0, 0))
				st.add_vertex(Vector3(side, -cos(a) * q[1], -sin(a) * q[1]))
	_roll = st.commit()
	return _roll

static var _web: StandardMaterial3D
static var _steel: StandardMaterial3D
# The two straps around a carpet you carry.
static func straps(to: Node3D) -> Node3D:
	if _web == null:
		_web = StandardMaterial3D.new()
		_web.albedo_color = Color(0.035, 0.035, 0.04)
		_web.roughness = 0.85
		_steel = StandardMaterial3D.new()
		_steel.albedo_color = Color(0.55, 0.55, 0.57)
		_steel.metallic = 0.8
		_steel.roughness = 0.35
	var all := Node3D.new()
	all.name = "Straps"
	to.add_child(all)
	for x: float in [-0.34, 0.34]:
		var m := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = THICK + 0.0025
		c.bottom_radius = c.top_radius
		c.height = 0.032
		c.radial_segments = 28
		c.rings = 1
		c.cap_top = false
		c.cap_bottom = false
		m.mesh = c
		m.material_override = _web
		m.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(x, 0, 0))
		var b := MeshInstance3D.new()
		var q := BoxMesh.new()
		q.size = Vector3(0.042, 0.008, 0.030)
		b.mesh = q
		b.material_override = _steel
		b.position = Vector3(x, THICK + 0.005, 0)
		for n: MeshInstance3D in [m, b]:
			n.visibility_range_end = 45.0
			n.set_meta(&"tld_no_wear", true)
			all.add_child(n)
	return all
