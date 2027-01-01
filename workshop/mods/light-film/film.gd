extends Node
# The film on one car's lights, every light by itself. Shared with the other players and saved with the car.

const NAMES := ["Clear", "Smoked", "Yellow", "Red", "Blue"]
const COLORS := [Color(0.86, 0.88, 0.9), Color(0.02, 0.02, 0.023), Color(1.0, 0.72, 0.05), Color(0.75, 0.02, 0.02), Color(0.06, 0.2, 0.85)]
# How much it covers on a tail light and on a headlight, and how much is left of that with the light on and with the brakes on.
const COVERS := [[0.9, 0.3, 0.34, 0.14], [0.8, 0.68, 0.42, 0.22], [0.72, 0.5, 0.45, 0.25], [0.62, 0.55, 0.3, 0.14], [0.66, 0.5, 0.45, 0.25]]
const TAILS := "res://addons/tld_items/tld_taillamps.gd"
const HEADS := "res://addons/tld_items/tld_headlamps.gd"
const CODE := "shader_type spatial;
render_mode cull_back, depth_draw_never;
uniform vec4 color : source_color = vec4(1.0);
uniform float ribs = 0.0;
uniform float shine = 0.0;
varying vec3 at;
void vertex() {
	vec3 big = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	at = VERTEX * big;
	VERTEX += normalize(NORMAL) * 0.0012 / max(big, vec3(0.00001));
}
void fragment() {
	// Clear glass has fine ribs in it, with the silver bowl of the lamp behind.
	float fine = clamp(1.6 - fwidth(at.x) / 0.0045, 0.0, 1.0);
	float r = (0.5 + 0.5 * cos(at.x * 6.2831853 / 0.009)) * fine + 0.5 * (1.0 - fine);
	float far = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = color.rgb * mix(1.0, mix(0.62, 1.06, r), ribs);
	ALPHA = clamp(color.a + far * far * 0.2 * (1.0 - color.a), 0.0, 1.0);
	EMISSION = color.rgb * shine;
	ROUGHNESS = 0.1;
	METALLIC = 0.25 * ribs;
	SPECULAR = 0.7;
}"

static var _shader: Shader
static var _mats := {}

var car: Node3D
var on := {}                 # the light's name: which film
var _films := {}             # the light's name: [[its glass, our film], ...]
var _was := {}
var _seen := {}              # was there a lamp under it
var _beams := {}             # the beam: the color it had
var _until := 0
var _t := 0.0

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _exit_tree() -> void:
	_wash()

static func lights(of: Node) -> Array:
	return of.get_children().filter(func(c: Node) -> bool: return c is VehicleMount and (c.has_meta(&"lamp_place") or c.has_meta(&"tail_place")))

# The light you look at and how far it is.
func aim(from: Vector3, dir: Vector3, most: float) -> Array:
	var inv := car.global_transform.affine_inverse()
	var best := [null, INF]
	for m: VehicleMount in lights(car):
		if m.mounted:
			var d := m.ray_hit(inv * from, (inv.basis * dir).normalized())
			if d < minf(best[1], most):
				best = [m, d]
	return best

func choose(light: String, film: int) -> void:
	_until = Time.get_ticks_msec() + 1500
	for k in get_children():
		if k.has_method("take_control"):
			k.call("take_control")
	var now := on.duplicate()
	now.erase(light)
	if film >= 0:
		now[light] = film
	_take(now)

func _take(now: Dictionary) -> void:
	if now == on:
		return
	on = now
	_seen.clear()
	for n: String in _films.keys():
		if not on.has(n):
			_peel(n)
	_t = 0.0

func _peel(n: String) -> void:
	for e: Array in _films.get(n, []):
		if is_instance_valid(e[1]):
			(e[1] as Node).queue_free()
	_films.erase(n)
	_was.erase(n)

func _process(dt: float) -> void:
	if on.is_empty() and _beams.is_empty():
		return
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.1
	if not is_instance_valid(car) or not car.is_inside_tree():
		return
	for n: String in on.keys():
		var m := car.get_node_or_null(NodePath(n)) as VehicleMount
		if m == null:
			continue
		if not m.mounted:
			if _seen.has(n):         # it went along with the lamp
				on.erase(n)
				_seen.erase(n)
			_peel(n)
			continue
		_seen[n] = true
		_wrap(n, m)
	_shine()

func _wrap(n: String, m: VehicleMount) -> void:
	var look: Node = m._look if m.look_src != "" and is_instance_valid(m._look) else m
	var lit := 0
	var glass := []
	for g: GeometryInstance3D in VehicleMount._own_geometry(look):
		if g is MeshInstance3D and not g.has_meta(&"glovebox_film") and (g as MeshInstance3D).mesh and (g.has_meta(&"tail_glow") or str(g.name).begins_with("tail glass") or (load(HEADS) as GDScript).call("is_glass", g)):
			glass.append(g)
			var o := (g as MeshInstance3D).material_override as StandardMaterial3D
			if o and o.emission_enabled:
				lit = maxi(lit, 2 if o.emission_energy_multiplier > 2.0 else 1)
	var tail: bool = m.has_meta(&"tail_place") and not (load(HEADS) as GDScript).call("is_one", m.worn_type())
	var now := [on[n], lit, tail, glass.map(func(g: Node) -> int: return g.get_instance_id())]
	if _was.get(n) == now and (_films[n] as Array).all(func(e: Array) -> bool: return is_instance_valid(e[1])):
		return
	if not _was.has(n) or (_was[n] as Array)[3] != now[3]:
		_peel(n)
		_films[n] = []
		for g: MeshInstance3D in glass:
			var f := MeshInstance3D.new()
			f.name = "GloveboxFilm"
			f.mesh = g.mesh
			f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			f.visibility_range_end = 200.0
			for k: StringName in [&"glovebox_film", &"tld_no_wear", &"glass_seen", &"glass_overlay"]:
				f.set_meta(k, true)
			f.set_meta(&"glass_surfs", PackedInt32Array())
			g.add_child(f)
			_films[n].append([g, f])
	_was[n] = now
	for e: Array in _films[n]:
		(e[1] as MeshInstance3D).material_override = _mat(on[n], tail, lit)

static func _mat(film: int, tail: bool, lit: int) -> ShaderMaterial:
	var key := [film, tail, lit]
	if not _mats.has(key):
		if _shader == null:
			_shader = Shader.new()
			_shader.code = CODE
		var s := ShaderMaterial.new()
		s.shader = _shader
		s.render_priority = 1
		var c: Color = COLORS[film]
		var much: Array = COVERS[film]
		c.a = much[1 + lit] if lit > 0 else much[0] if tail else much[1]
		s.set_shader_parameter("color", c)
		s.set_shader_parameter("ribs", 1.0 if film == 0 else 0.25)
		_mats[key] = s
	return _mats[key]

# What a headlight throws on the road takes the film's color.
func _shine() -> void:
	var heads := load(HEADS) as GDScript
	var now := {}
	for s in car.get_children():
		if not s is SpotLight3D or not str(s.name).begins_with("HeadLamp"):
			continue
		var all: Array = (heads.call("of_beam", car, (s as Node3D).position) as Array).filter(func(m: Node) -> bool: return on.has(str(m.name)))
		var film: int = on[str(all[0].name)] if not all.is_empty() else 0
		if film > 0:
			now[s] = true
			if not _beams.has(s):
				_beams[s] = [s.get_meta(&"own_color", s.light_color), -1]
			var b: Array = _beams[s]
			if b[1] != film:
				b[1] = film
				var own: Color = b[0]
				var c: Color = own * 0.45 if film == 1 else own.lerp(Color(own.r * COLORS[film].r, own.g * COLORS[film].g, own.b * COLORS[film].b), 0.85)
				s.set_meta(&"own_color", c)
				s.light_color = c
	for s: Variant in _beams.keys():
		if not is_instance_valid(s):
			_beams.erase(s)
		elif not now.has(s):
			_clean(s)

func _clean(s: SpotLight3D) -> void:
	s.set_meta(&"own_color", _beams[s][0])
	s.light_color = _beams[s][0]
	_beams.erase(s)

func _wash() -> void:
	for s: Variant in _beams.keys():
		if is_instance_valid(s):
			_clean(s)

func save_data() -> Dictionary:
	return { on = on.duplicate() } if not on.is_empty() else {}

func load_data(d: Dictionary) -> void:
	_heard(d.get("on", {}))

func get_net_state() -> Array:
	return [on.duplicate()]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() == 1 and Time.get_ticks_msec() >= _until:
		_heard(state[0])

func _heard(v: Variant) -> void:
	if not v is Dictionary or (v as Dictionary).size() > 32:
		return
	var now := {}
	for n: Variant in v:
		if (n is String or n is StringName) and (v[n] is int or v[n] is float and is_finite(v[n])):
			var k := int(v[n])
			if k >= 0 and k < NAMES.size():
				now[str(n)] = k
	_take(now)
