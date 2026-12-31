extends Node
# The tint of one car: a film on every window. Shared with the other players and saved with the car.

const FILM := &"GloveboxTintFilm"
const PANES := "res://glovebox/mods/window-banner/pane.gd"
const LEAST := 0.012         # square metres. Smaller bits of glass are lamps and gauges
const NOT := ["mirror", "tukor", "lamp", "light", "clock", "gauge", "lampa", "index", "kmh", "bodyin"]
const CODE := "shader_type spatial;
render_mode cull_disabled, depth_draw_never;
uniform vec4 color : source_color;
uniform vec4 edge = vec4(0.0, 0.0, 0.0, -1.0);
varying vec3 at;
varying vec3 out_;
void vertex() {
	at = VERTEX;
	out_ = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
}
void fragment() {
	if (dot(at, edge.xyz) < edge.w) discard;
	// From inside it's lighter than from outside.
	float inside = step(dot(out_, VIEW), 0.0);
	ALBEDO = color.rgb;
	EMISSION = color.rgb * 0.06;
	ALPHA = mix(color.a, color.a * mix(0.55, 0.8, color.a * color.a), inside);
	ROUGHNESS = 0.08;
	SPECULAR = mix(0.6, 0.0, inside);
}"

static var _shader: Shader
static var _shapes := {}     # the film for a pane is the same on every car of its kind

var car: Node3D
var dark := 0.0              # 0 none, 1 nothing gets through
var color := Color.BLACK
var front := false           # the windshield too
var _films: Array = []       # [the glass, its number there, our film]
var _was := 0                # which glass there was
var _until := 0
var _t := 0.0

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func choose(d: float, c: Color, f: bool) -> void:
	_until = Time.get_ticks_msec() + 1500
	for k in get_children():
		if k.has_method("take_control"):
			k.call("take_control")
	_take(d, c, f)

func has_windows() -> bool:
	var g := glass()
	return g != null and not windows(car, g).is_empty()

func is_like(d: float, c: Color, f: bool) -> bool:
	return absf(dark - d) < 0.005 and Vector3(color.r - c.r, color.g - c.g, color.b - c.b).length() < 0.01 and front == f

func _take(d: float, c: Color, f: bool) -> void:
	if is_like(d, c, f):
		return
	var again := front != f or _films.is_empty() or d <= 0.0
	dark = clampf(d, 0.0, 0.98)
	color = Color(c.clamp(), 1.0)
	front = f
	if again:
		_clear()
		_was = 0
		_t = 0.0
	for e: Array in _films:
		if is_instance_valid(e[2]):
			_paint(e[2])

func _paint(m: MeshInstance3D) -> void:
	# Light adds up before the screen makes it brighter, so half the light still looks like three quarters. Not on the simple renderer.
	var a := dark if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 1.0 - pow(1.0 - dark, 1.9)
	(m.material_override as ShaderMaterial).set_shader_parameter("color", Color(color, a))

func _clear() -> void:
	for e: Array in _films:
		if is_instance_valid(e[2]):
			(e[2] as Node).get_parent().remove_child(e[2])
			(e[2] as Node).queue_free()
	_films.clear()

func _process(dt: float) -> void:
	if dark <= 0.0:
		return
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.3
	var g := glass()
	if g == null or not car.is_inside_tree():
		return
	# A door taken off or put on: do it again.
	var now := 7
	for mi: MeshInstance3D in g.call("_glass_list", car):
		now = hash([now, mi.get_instance_id()])
	if now != _was or _films.any(func(e: Array) -> bool: return not is_instance_valid(e[2])):
		_was = now
		_clear()
		_build(g)
	for e: Array in _films:
		if is_instance_valid(e[0]) and is_instance_valid(e[2]):
			(e[2] as Node3D).visible = not gone(g, e[0], e[1])
			_edge(e[0], e[2])

# Where a wound down window is cut off, so is its film. See interiors/sill.gd.
static func _edge(mi: MeshInstance3D, film: MeshInstance3D) -> void:
	var m := mi.get_surface_override_material(0) as ShaderMaterial if mi.get_surface_override_material_count() > 0 else null
	var e: Variant = m.get_shader_parameter("edge") if m else null
	(film.material_override as ShaderMaterial).set_shader_parameter("edge", e if e is Vector4 else Vector4(0, 0, 0, -1))

func glass() -> Node:
	var sc := get_tree().current_scene
	var g := sc.get_node_or_null(^"Glass") if sc else null
	return g if g and g.has_method("_islands_of") and g.has_method("_arrays") and g.has_method("_glass_list") else null

static func gone(g: Node, mi: MeshInstance3D, i: int) -> bool:
	var key := str(g.call("_key_of", mi, i))
	return key != "" and int(((g.get("_state") as Dictionary).get(key, [0]) as Array)[0]) >= 2

# Every window: { mi, i, b } with its box in the car. The same window twice, its inside and its outside, counts once.
static func windows(car: Node3D, g: Node) -> Array:
	var seats: Variant = car.get("seats")
	var low := (seats[0] as Node3D).position.y - 0.3 if seats is Array and not (seats as Array).is_empty() and is_instance_valid(seats[0]) else -INF
	var inv := car.global_transform.affine_inverse()
	var out := []
	for mi: MeshInstance3D in g.call("_glass_list", car):
		var n := str(mi.name).to_lower()
		if NOT.any(func(w: String) -> bool: return n.contains(w)) or not _of(mi, car):
			continue
		var isl: Array = g.call("_islands_of", mi)
		var to := inv * mi.global_transform
		for i in isl.size():
			var b: AABB = to * (isl[i].aabb as AABB)
			if float(isl[i].area) < LEAST or b.get_center().y < low or b.size.length() < 0.2:
				continue
			var far := b.get_center().length()
			var twin := -1
			for k in out.size():
				var o: AABB = out[k].b
				if o.get_center().distance_to(b.get_center()) < 0.05 and (o.size - b.size).length() < 0.12:
					twin = k
			if twin < 0:
				out.append({ mi = mi, i = i, b = b, far = far })
			elif far > float(out[twin].far):
				out[twin] = { mi = mi, i = i, b = b, far = far }
	return out

static func _of(mi: Node, car: Node) -> bool:
	var n := mi.get_parent()
	while n and n != car:
		if n is CharacterController or n is RigidBody3D:
			return false
		n = n.get_parent()
	return n == car

func _build(g: Node) -> void:
	var shield := {}
	if not front and ResourceLoader.exists(PANES):
		for e: Dictionary in (load(PANES) as GDScript).call("find", car, g):
			shield["%d.%d" % [e.mi.get_instance_id(), e.i]] = e.b
	for e: Dictionary in windows(car, g):
		var hide := false
		for k: String in shield:
			var b: AABB = shield[k]
			hide = hide or k == "%d.%d" % [e.mi.get_instance_id(), e.i] or b.get_center().distance_to((e.b as AABB).get_center()) < 0.08
		if hide:
			continue
		var m := MeshInstance3D.new()
		m.name = FILM
		m.mesh = _shape(g, e.mi, e.i)
		if m.mesh == null:
			m.free()
			continue
		if _shader == null:
			_shader = Shader.new()
			_shader.code = CODE
		var s := ShaderMaterial.new()
		s.shader = _shader
		s.render_priority = 1
		m.material_override = s
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visibility_range_end = 250.0
		m.set_meta(&"tld_no_wear", true)
		m.set_meta(&"glass_seen", true)
		m.set_meta(&"glass_overlay", true)
		m.set_meta(&"glass_surfs", PackedInt32Array())
		(e.mi as Node).add_child(m)
		_films.append([e.mi, e.i, m])
		_paint(m)

# The pane's own shape, a hair outside of it, looking outwards.
func _shape(g: Node, mi: MeshInstance3D, i: int) -> ArrayMesh:
	var p: Dictionary = (g.call("_islands_of", mi) as Array)[i]
	var a: Array = g.call("_arrays", mi, int(p.s))
	var mesh: Mesh = mi.get_meta(&"glass_orig", mi.mesh)
	var to := car.global_transform.affine_inverse() * mi.global_transform
	var key := [mesh, i]
	if _shapes.has(key) and mi.skin == null:
		return _shapes[key]
	var v: PackedVector3Array = a[0]
	var ix: PackedInt32Array = a[1]
	var mid: Vector3 = to * (p.aabb as AABB).get_center()
	var out := (to.basis.inverse() * Vector3(mid.x, mid.y * 0.5, mid.z)).normalized()
	var n := (p.n as Vector3).normalized()
	if n.dot(out) < 0.0:
		n = -n
	# A thick pane has two sides. Only the outer one gets film, or it would be twice as dark.
	var sides := [[], []]
	var big := [0.0, 0.0]
	var deep := [0.0, 0.0]
	for t: int in (p.tris as PackedInt32Array):
		var q: Array[Vector3] = [v[ix[t * 3]], v[ix[t * 3 + 1]], v[ix[t * 3 + 2]]]
		var c := (q[1] - q[0]).cross(q[2] - q[0])
		var size := c.length()
		if size < 1e-13:
			continue
		c /= size
		if absf(c.dot(n)) < 0.35:          # its rim
			continue
		var k := 0 if c.dot(n) > 0.0 else 1
		sides[k].append([q, c if k == 0 else -c])
		big[k] += size
		deep[k] += size * ((q[0] + q[1] + q[2]) / 3.0).dot(n)
	var use: Array = sides[0] + sides[1]
	if minf(big[0], big[1]) > 0.3 * maxf(big[0], big[1]):
		use = sides[0] if deep[0] / big[0] >= deep[1] / big[1] else sides[1]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for e: Array in use:
		for w: Vector3 in e[0]:
			st.set_normal(e[1])
			st.add_vertex(w + n * 0.0015 / maxf(to.basis.get_scale().x, 0.0001))
	var made := st.commit()
	if made == null or made.get_surface_count() == 0:
		return null
	if _shapes.size() > 400:
		_shapes.clear()
	_shapes[key] = made
	return made

func save_data() -> Dictionary:
	return { dark = dark, color = color, front = front } if dark > 0.0 else {}

func load_data(d: Dictionary) -> void:
	_heard(d.get("dark", 0.0), d.get("color", Color.BLACK), d.get("front", false))

func get_net_state() -> Array:
	return [snappedf(dark, 0.001), color, front]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() == 3 and Time.get_ticks_msec() >= _until:
		_heard(state[0], state[1], state[2])

func _heard(d: Variant, c: Variant, f: Variant) -> void:
	if (d is float or d is int) and c is Color and f is bool and is_finite(float(d) + c.r + c.g + c.b):
		_take(clampf(float(d), 0.0, 0.98), c, f)
