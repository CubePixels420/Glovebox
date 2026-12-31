extends Node3D
# Turns the two rotors. When they're fast you see a blur with the blades hardly showing in it, like the eye does.

const RPM := 390.0
const TAIL_RPM := 2085.0
const HINGE := 0.34          # metres from the middle, where a blade bends up and down
const DROOP := -0.042        # standing still they hang
const CONE := 0.045          # and lifting they rise
const CODE := "shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled;
uniform vec3 color : source_color = vec3(0.10, 0.10, 0.105);
uniform vec3 tip : source_color = vec3(0.75, 0.55, 0.12);
uniform float much = 0.0;
uniform float blades = 3.0;
uniform float turned = 0.0;
uniform float cone = 0.0;
uniform float inner = 0.08;
varying float out_;
varying vec2 dir;
void vertex() {
	out_ = length(VERTEX.xz);
	dir = VERTEX.xz;
	VERTEX.y += out_ * cone;
	out_ = UV.x;
}
void fragment() {
	float a = turned - atan(dir.y, dir.x);
	float behind = fract(a / 6.2831853 * blades);
	// Each blade drags a smear behind it, the next one is there before it's gone.
	float smear = exp(-behind * 5.5) * smoothstep(0.0, 0.05, behind) + 0.28;
	float r = smoothstep(inner, inner + 0.10, out_) * (1.0 - smoothstep(0.985, 1.0, out_));
	float at_tip = smoothstep(0.925, 0.945, out_);
	ALBEDO = mix(color, tip, at_tip * 0.75);
	ROUGHNESS = 0.75;
	SPECULAR = 0.25;
	ALPHA = clamp(much * r * smear * mix(0.34, 0.20, out_) * (1.0 + at_tip * 0.6), 0.0, 1.0);
}"

static var _shader: Shader

var heli: Node3D
var _sets: Array = []        # { pivot, home, axis, n, rpm, disc, mat, blades: [[node, home, direction]], angle, seen, up }
var _dt := 1.0 / 60.0
var _look := 0.0
var _pull := 0.0
var _simple := RenderingServer.get_current_rendering_method() == "gl_compatibility"      # can't draw things half see-through

func _ready() -> void:
	process_priority = 40
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CODE

# They may come a moment after the helicopter does.
func _find() -> void:
	_sets.clear()
	for q: Array in [["Rotor", "Blade_", Vector3.UP, RPM], ["TailRotor", "TailBlade_", Vector3.RIGHT, TAIL_RPM]]:
		var p := heli.find_child(q[0], true, false) as Node3D
		if p == null:
			continue
		var list := []
		var far := 0.5
		for c in p.find_children(str(q[1]) + "*", "Node3D", true, false):
			if not str(c.name).trim_prefix(q[1]).is_valid_int():       # something that hangs on a blade
				continue
			var box := AABB()
			for m: Node in [c] + c.find_children("*", "MeshInstance3D", true, false):
				if m is MeshInstance3D and (m as MeshInstance3D).mesh:
					var x := _under(m as Node3D, p)
					var b := x * (m as MeshInstance3D).get_aabb()
					box = b if box.size == Vector3.ZERO else box.merge(b)
					for v: Vector3 in (m as MeshInstance3D).mesh.get_faces():
						var w := x * v
						far = maxf(far, (w - w.dot(q[2]) * (q[2] as Vector3)).length())
			var to := box.get_center()
			to = (to - to.dot(q[2]) * (q[2] as Vector3)).normalized()
			list.append([c, c.get_meta(&"whole", (c as Node3D).transform), to])
		var s := { pivot = p, home = p.transform, axis = q[2], n = maxi(list.size(), 1), rpm = q[3], blades = list, angle = randf() * TAU, seen = 0.0, up = -9.0, far = far }
		s.disc = _disc(far, s.n, q[0] == "Rotor")
		p.get_parent().add_child(s.disc)
		s.disc.transform = Transform3D((p.transform.basis * _onto(q[2])).orthonormalized(), p.transform.origin)
		_sets.append(s)

static func _onto(axis: Vector3) -> Basis:
	return Basis() if axis == Vector3.UP else Basis(Vector3.BACK, -PI * 0.5)

static func _under(n: Node3D, top: Node) -> Transform3D:
	var t := Transform3D()
	var p: Node = n
	while p and p != top:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t

func _disc(far: float, n: int, main: bool) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const ROUND := 48
	var rings := [0.0, 0.35, 0.7, 1.0]
	for i in ROUND:
		for j in 3:
			var q := []
			for e: Array in [[i, j], [i + 1, j], [i + 1, j + 1], [i, j], [i + 1, j + 1], [i, j + 1]]:
				var a: float = TAU * e[0] / ROUND
				q.append([Vector3(cos(a), 0, sin(a)) * far * float(rings[e[1]]), float(rings[e[1]])])
			for e: Array in q:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(e[1], 0))
				st.add_vertex(e[0])
	var m := MeshInstance3D.new()
	m.name = "GloveboxDisc"
	m.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("blades", float(n))
	mat.set_shader_parameter("inner", 0.07 if main else 0.12)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visible = false
	m.extra_cull_margin = 1.0
	m.set_meta(&"tld_no_wear", true)
	return m

func _process(dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree() or dt <= 0.0:
		return
	if _sets.is_empty() or _sets.any(func(s: Dictionary) -> bool: return not is_instance_valid(s.pivot)):
		_look -= dt
		if _look <= 0.0:
			_look = 1.0
			_find()
		return
	_dt = lerpf(_dt, clampf(dt, 0.002, 0.1), 0.08)
	var rotor := clampf(float(heli.get("rotor")), 0.0, 1.2)
	var pull := clampf(float(heli.get("collective")), -1.0, 1.0) if heli.get("landed") != true else -0.6
	_pull = lerpf(_pull, pull, 1.0 - exp(-dt * 4.0))
	var broken: bool = heli.get("broken") == true          # then heli.gd says what's left of them
	for s: Dictionary in _sets:
		# Faster than a third of the way to the next blade in one picture, and it would seem to stand still or turn backwards.
		var most: float = TAU / float(s.n) * 0.27 / _dt
		var w: float = minf(rotor * float(s.rpm) / 60.0 * TAU, most)
		s.seen = lerpf(float(s.seen), w, 1.0 - exp(-dt * 6.0)) if w > 0.02 else w
		s.angle = fposmod(float(s.angle) + float(s.seen) * dt, TAU)
		var main: bool = s.axis == Vector3.UP
		# Seen from above it turns clockwise.
		(s.pivot as Node3D).transform = (s.home as Transform3D) * Transform3D(Basis(s.axis, -float(s.angle)), Vector3.ZERO)
		var fast: float = smoothstep(0.45, 0.80, rotor) if main else smoothstep(0.12, 0.35, rotor)
		var up: float = (DROOP * (1.0 - smoothstep(0.1, 0.6, rotor)) + CONE * smoothstep(0.35, 0.95, rotor) * (0.75 + 0.45 * _pull)) if main else 0.0
		if main and broken:
			s.up = -9.0
			fast = 0.0
		elif main and absf(up - float(s.up)) > 0.0008:
			s.up = up
			for b: Array in s.blades:
				if is_instance_valid(b[0]) and (b[2] as Vector3) != Vector3.ZERO:
					var way: Vector3 = b[2]
					var at := way * HINGE
					var bend := Basis(way.cross(Vector3.UP).normalized(), up)
					(b[0] as Node3D).transform = Transform3D(bend, at - bend * at) * (b[1] as Transform3D)
			(s.disc.material_override as ShaderMaterial).set_shader_parameter("cone", tan(maxf(up, 0.0)))
		var disc := s.disc as MeshInstance3D
		disc.visible = fast > 0.01
		if disc.visible:
			var m := disc.material_override as ShaderMaterial
			m.set_shader_parameter("much", fast)
			m.set_shader_parameter("turned", _first(s))
		if absf(fast - float(s.get("faint", -1.0))) > 0.004:
			s.faint = fast
			for b: Array in s.blades:
				if is_instance_valid(b[0]):
					for g: Node in [b[0]] + (b[0] as Node).find_children("*", "GeometryInstance3D", true, false):
						if g is GeometryInstance3D:
							(g as GeometryInstance3D).transparency = 0.80 * fast
							if _simple:
								(g as GeometryInstance3D).visible = fast < 0.75
							(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if fast > 0.5 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

# Where the first blade is in the disc, so that every smear hangs on a blade.
func _first(s: Dictionary) -> float:
	if (s.blades as Array).is_empty():
		return float(s.angle)
	var v := (s.disc as Node3D).transform.basis.inverse() * ((s.pivot as Node3D).transform.basis * (s.blades[0][2] as Vector3))
	return atan2(v.z, v.x)
