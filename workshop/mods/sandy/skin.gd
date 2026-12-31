extends RefCounted
# How the sand looks. Every outside piece of a car is drawn a second time with this over it. It knows where on the car it is, so it's
# thick round the wheels and along the bottom, and it lies in the same places however the car is built.

const CAR := """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;
uniform sampler2D noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 much = vec4(0.0);          // wheels, sides, back, film
uniform vec4 wheels[6];                 // where they are and how big
uniform int count = 0;
uniform vec3 low = vec3(-1.0, -0.3, -2.0);
uniform vec3 high = vec3(1.0, 1.0, 2.0);
uniform float odd = 0.0;                // no two cars the same
uniform vec3 sand : source_color = vec3(0.79, 0.62, 0.43);
uniform vec3 damp : source_color = vec3(0.60, 0.44, 0.29);
instance uniform vec4 rx = vec4(1.0, 0.0, 0.0, 0.0);
instance uniform vec4 ry = vec4(0.0, 1.0, 0.0, 0.0);
instance uniform vec4 rz = vec4(0.0, 0.0, 1.0, 0.0);
varying vec3 p;
varying vec3 n;
void vertex() {
	vec4 v = vec4(VERTEX, 1.0);
	p = vec3(dot(rx, v), dot(ry, v), dot(rz, v));
	n = vec3(dot(rx.xyz, NORMAL), dot(ry.xyz, NORMAL), dot(rz.xyz, NORMAL));
	VERTEX += NORMAL * 0.0006 / max(length(rx.xyz), 0.001);
}
void fragment() {
	vec3 m = normalize(n);
	vec3 mid = (low + high) * 0.5;
	vec3 half_ = (high - low) * 0.5;
	float h = clamp((p.y - low.y) / min(high.y - low.y, 1.45), 0.0, 1.0);
	float side = smoothstep(0.35, 0.8, abs(m.x));
	float back = smoothstep(0.25, 0.75, m.z);
	// The picture of the sand: grains, blots, and streaks along the way the air goes past.
	vec2 at = side > 0.5 ? p.zy : (abs(m.z) > abs(m.y) ? p.xy : p.xz);
	at += odd;
	float blot = texture(noise, at * 0.42).r;
	float fine = texture(noise, at * 1.9 + 0.37).r;
	float grain = texture(noise, at * 23.0).r * 0.55 + texture(noise, at.yx * 6.3 + 0.21).r * 0.45;
	vec2 pull = side > 0.5 ? vec2(p.z * 0.16, p.y * 1.5) : vec2(p.x * 1.6, p.y * 0.22 + p.z * 0.2);
	float streak = texture(noise, pull + odd).r;
	float rough_ = blot * 0.42 + fine * 0.26 + streak * 0.32;
	// Round the wheels, and thrown back from them.
	float near = 0.0;
	float arch = 0.0;
	for (int i = 0; i < count; i++) {
		vec3 d = p - wheels[i].xyz;
		float r = wheels[i].w;
		float beside = smoothstep(r * 2.2, r * 1.2, abs(d.x));
		float far = length(d.yz) / r;
		float ring = smoothstep(2.05, 1.12, far);
		float tail = d.z > 0.0 ? smoothstep(r * 6.5, r * 0.8, d.z) * smoothstep(r * 1.5 - d.z * 0.12, -r * 0.7, d.y) : 0.0;
		float ahead = d.z <= 0.0 ? smoothstep(r * 2.6, r, -d.z) * smoothstep(r * 0.7, -r * 0.8, d.y) * 0.7 : 0.0;
		near = max(near, beside * max(ring, max(tail, ahead)));
		arch = max(arch, beside * smoothstep(2.0, 1.55, far));
	}
	float a = near * much.x * 1.25;
	// The sills and the bottom of the doors.
	float sill = smoothstep(0.62, 0.0, h) * (0.45 + 0.55 * max(side, 1.0 - m.y));
	a = max(a, 0.0) + sill * sill * much.y * 1.15;
	// What the car drags behind it settles on its back.
	float tail_end = smoothstep(high.z - half_.z * 0.42, high.z - 0.05, p.z);
	a += tail_end * (0.35 + 0.65 * back) * (1.0 - h * 0.62) * smoothstep(3.4, 1.0, p.y - low.y) * much.z * 1.1;
	// Some of what other wheels throw up lands on the nose.
	a += smoothstep(low.z + 0.5, low.z + 0.05, p.z) * (1.0 - h) * (1.0 - h) * much.y * 0.6;
	// And a thin film, most on what faces up.
	a += (0.30 + 0.45 * max(m.y, 0.0) + 0.15 * (1.0 - h)) * much.w;
	// Nothing on the inside of the car, except in the wheel arches.
	vec3 o = (p - mid) / half_;
	o = o * o * o * o * o;
	float inner = smoothstep(-0.05, -0.3, dot(m, normalize(o + vec3(0.0001))));
	a *= 1.0 - inner * (1.0 - arch);
	// It starts in blots and lines and grows together, never quite even.
	float cover = smoothstep(0.0, 0.75, a * 1.55 - rough_ * 0.86 + 0.05);
	float thin_ = clamp(a, 0.0, 1.0) * 0.34;
	float alpha = max(cover * (0.62 + 0.33 * smoothstep(0.3, 1.1, a)), thin_) * (0.94 + 0.16 * (grain - 0.5));
	alpha *= smoothstep(0.004, 0.05, a);
	float deep = smoothstep(0.55, 1.2, a) * (1.0 - h);
	vec3 c = mix(sand, damp, clamp(deep * 0.55 + (blot - 0.5) * 0.5, 0.0, 0.8));
	ALBEDO = c * (0.90 + 0.18 * grain);
	ROUGHNESS = 1.0;
	SPECULAR = 0.12;
	METALLIC = 0.0;
	ALPHA = clamp(alpha, 0.0, 0.94);
}
"""

# Wheels turn, so on them it's fixed to the wheel: dull tyres, and the rim full of it.
const WHEEL := """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;
uniform sampler2D noise : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float tyre = 0.0;
uniform float rim = 0.0;
uniform float odd = 0.0;
uniform vec3 sand : source_color = vec3(0.79, 0.62, 0.43);
uniform vec3 damp : source_color = vec3(0.60, 0.44, 0.29);
instance uniform vec4 rx = vec4(1.0, 0.0, 0.0, 0.0);
instance uniform vec4 ry = vec4(0.0, 1.0, 0.0, 0.0);
instance uniform vec4 rz = vec4(0.0, 0.0, 1.0, 0.0);
instance uniform float radius = 0.3;
instance uniform float rubber = 1.0;
varying vec3 p;
varying vec3 n;
void vertex() {
	vec4 v = vec4(VERTEX, 1.0);
	p = vec3(dot(rx, v), dot(ry, v), dot(rz, v));
	n = vec3(dot(rx.xyz, NORMAL), dot(ry.xyz, NORMAL), dot(rz.xyz, NORMAL));
	VERTEX += NORMAL * 0.0005 / max(length(rx.xyz), 0.001);
}
void fragment() {
	float r = length(p.yz) / radius;
	float turn = atan(p.y, p.z) / 6.2832;
	float blot = texture(noise, p.yz * 1.1 + odd).r;
	float ring = texture(noise, vec2(turn * 2.0, r * 1.7 + odd)).r;
	float grain = texture(noise, p.yz * 21.0 + p.x * 9.0).r * 0.6 + texture(noise, p.zy * 5.3).r * 0.4;
	float out_ = smoothstep(0.55, 1.0, r);
	float much = mix(rim * (0.75 + 0.35 * (1.0 - r)), tyre * (0.75 + 0.35 * out_), rubber);
	float cover = smoothstep(0.0, 0.7, much * 1.5 - (blot * 0.5 + ring * 0.4) * 0.85);
	float alpha = max(cover * mix(0.86, 0.72, rubber), much * 0.3) * (0.94 + 0.16 * (grain - 0.5));
	ALBEDO = mix(sand, damp, clamp((blot - 0.35) * 0.9, 0.0, 0.7)) * (0.88 + 0.2 * grain);
	ROUGHNESS = 1.0;
	SPECULAR = 0.12;
	METALLIC = 0.0;
	ALPHA = clamp(alpha * smoothstep(0.004, 0.05, much), 0.0, 0.9);
}
"""

static var _shaders := {}
static var _noise: Texture2D
static var _cut := {}         # meshes with only their outside surfaces

static func made(wheel: bool, odd: float) -> ShaderMaterial:
	if not _shaders.has(wheel):
		var s := Shader.new()
		s.code = WHEEL if wheel else CAR
		_shaders[wheel] = s
	if _noise == null:
		var f := FastNoiseLite.new()
		f.seed = 23
		f.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		f.frequency = 0.017
		f.fractal_octaves = 5
		f.fractal_gain = 0.55
		var i := f.get_seamless_image(256, 256)
		i.generate_mipmaps()
		_noise = ImageTexture.create_from_image(i)
	var m := ShaderMaterial.new()
	m.shader = _shaders[wheel]
	m.set_shader_parameter(&"noise", _noise)
	m.set_shader_parameter(&"odd", odd)
	m.render_priority = 1
	return m

# The same mesh with some of its surfaces. Made once and shared by every car of that kind.
static func only(mesh: Mesh, surfs: PackedInt32Array) -> Mesh:
	var key := "%d %s" % [mesh.get_instance_id(), surfs]
	if _cut.has(key) and is_instance_valid(_cut[key][0]):
		return _cut[key][1]
	var out := ArrayMesh.new()
	for s in surfs:
		var a := mesh.surface_get_arrays(s)
		for k in a.size():
			if not k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_INDEX]:
				a[k] = null
		if a[Mesh.ARRAY_NORMAL] != null and not (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	if mesh.has_meta(&"glovebox_dented"):
		return out if out.get_surface_count() > 0 else null      # only this one car has it
	_cut[key] = [mesh, out if out.get_surface_count() > 0 else null]
	return _cut[key][1]
