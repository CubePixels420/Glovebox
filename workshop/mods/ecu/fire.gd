extends Node3D
# What you see of a backfire: a tongue of fire that leaves the exhaust, a little different every time.

const LOOK := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float power = 0.0;
uniform float seed = 0.0;
uniform float round = 0.0;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1.0, 0.0)), f.x), mix(h(i + vec2(0.0, 1.0)), h(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);      // across, and along from the pipe
	float rough = n(vec2(p.x * 2.5 + seed * 17.0, p.y * 4.0 - seed * 9.0)) * 0.65 + n(vec2(p.x * 6.0, p.y * 9.0) + seed * 31.0) * 0.35;
	float body;
	float deep;
	if (round > 0.5) {
		vec2 q = UV * 2.0 - 1.0;
		float a = atan(q.y, q.x);
		float r = length(q) * (0.75 + 0.7 * n(vec2(a * 1.6 + seed * 20.0, seed * 7.0)));
		body = smoothstep(1.0, 0.25, r + rough * 0.25);
		deep = 1.0 - r;
	} else {
		float wide = mix(0.26, 0.85, smoothstep(0.0, 0.45, p.y)) * (1.0 - smoothstep(0.45, 1.0, p.y) * 0.85);
		body = smoothstep(wide, wide * 0.25, abs(p.x) + (rough - 0.45) * 0.55 * p.y) * smoothstep(1.0, 0.62, p.y + rough * 0.3) * smoothstep(0.0, 0.03, p.y);
		deep = (1.0 - p.y) * (1.0 - abs(p.x) / max(wide, 0.05) * 0.6);
	}
	vec3 c = mix(vec3(1.0, 0.22, 0.03), vec3(1.0, 0.62, 0.16), smoothstep(0.15, 0.6, deep));
	c = mix(c, vec3(1.0, 0.93, 0.75), smoothstep(0.68, 0.98, deep));
	c += vec3(0.10, 0.22, 1.0) * smoothstep(0.22, 0.0, p.y) * (1.0 - round) * 0.8;      // blue where it leaves the pipe
	ALBEDO = c * body * power * 1.7;
	ALPHA = clamp(body * power, 0.0, 1.0);
}
"""

static var _shader: Shader
static var _two: Array = []      # the cars with two pipes

var car: Node3D
var _planes: Array[MeshInstance3D] = []
var _light: OmniLight3D
var _age := INF
var _burns := 0.08
var _size := 1.0
var _pipes: Array = []
var _turn := 0

func _ready() -> void:
	set_as_top_level(true)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if _shader == null:
		_shader = Shader.new()
		_shader.code = LOOK
	for i in 3:
		var m := MeshInstance3D.new()
		m.mesh = QuadMesh.new()
		var s := ShaderMaterial.new()
		s.shader = _shader
		s.render_priority = 126
		s.set_shader_parameter("round", float(i == 2))
		m.material_override = s
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visible = false
		add_child(m)
		_planes.append(m)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.omni_range = 5.0
	_light.visible = false
	add_child(_light)
	set_process(false)

# The end of the exhaust, looking the way it blows (-Z). Cars without one have it under the back bumper.
func pipe() -> Transform3D:
	_pipes = _pipes.filter(func(p: Variant) -> bool: return is_instance_valid(p) and (p as Node).is_inside_tree())
	if _pipes.is_empty():
		for n: String in ["Smoke", "Smoke (1)"] if _has_two() else ["Smoke"]:
			var p := car.find_child(n, true, false) as Node3D
			if p:
				_pipes.append(p)
	var c := car.get_global_transform_interpolated().orthonormalized()
	if not _pipes.is_empty():
		var at := (_pipes[_turn % _pipes.size()] as Node3D).get_global_transform_interpolated()
		var out := -at.basis.z.normalized()
		if out.dot(c.basis.z) < -0.2:
			out = c.basis.z
		return Transform3D(Basis.looking_at(out, c.basis.y if absf(out.dot(c.basis.y)) < 0.95 else c.basis.z), at.origin)
	var b: AABB = car.get("_body_box") if car.get("_body_box") is AABB else AABB(Vector3(-0.8, -0.4, -2), Vector3(1.6, 1, 4))
	return Transform3D(Basis.looking_at(c.basis.z, c.basis.y), c * Vector3(b.get_center().x - b.size.x * 0.28, b.position.y + 0.12, b.end.z))

func _has_two() -> bool:
	if _two.is_empty():
		var s := load("res://addons/tld_items/tld_exhaust.gd") as GDScript if ResourceLoader.exists("res://addons/tld_items/tld_exhaust.gd") else null
		_two = [""] + Array(s.get_script_constant_map().get("TWO_PIPES", [])) if s else [""]
	var k := str(car.get("kind")).trim_suffix("_full").trim_suffix("full").replace("_", "")
	return k in _two

func burn(size: float, long: float) -> void:
	_turn += 1
	_age = 0.0
	_size = size
	_burns = long
	for i in 3:
		(_planes[i].material_override as ShaderMaterial).set_shader_parameter("seed", randf())
		_planes[i].set_meta(&"turn", randf() * TAU + i * PI * 0.5)
	set_process(true)

func _process(dt: float) -> void:
	var on := _age < _burns and is_instance_valid(car) and car.is_inside_tree()
	_light.visible = on
	for m in _planes:
		m.visible = on
	if not on:
		set_process(false)
		return
	var k := _age / _burns
	_age += dt
	global_transform = pipe()
	for i in 3:
		var turn := Basis(Vector3.BACK, float(_planes[i].get_meta(&"turn")))
		(_planes[i].material_override as ShaderMaterial).set_shader_parameter("power", 1.0 - k * 0.75)
		if i == 2:
			var s := 0.62 * _size * (0.75 + 0.5 * k)
			_planes[i].transform = Transform3D(turn * Basis.from_scale(Vector3(s, s, s)), Vector3(0, 0, -0.10 * _size))
		else:
			var l := 1.25 * _size * (0.7 + 0.45 * k)
			_planes[i].transform = Transform3D(turn * Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP) * Basis.from_scale(Vector3(0.50 * _size, l, 1.0)), Vector3(0, 0, -l * 0.5 + 0.01))
	_light.position = Vector3(0, 0, -0.3)
	_light.light_energy = 1.6 * _size * (1.0 - k)
