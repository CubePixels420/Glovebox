extends Node
# The sticker on one car's rear window. Shared with the other players and saved with the car.

const Words := preload("words.gd")
const NOT := ["mirror", "tukor", "lamp", "light", "clock", "gauge", "lampa", "index", "kmh", "bodyin"]
const OUT := 0.0032          # in front of the glass, and of window film
const CODE := "shader_type spatial;
render_mode cull_disabled, depth_draw_never;
uniform sampler2D words : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 color : source_color = vec4(1.0);
uniform float steel = 0.0;
void fragment() {
	if (UV.x < 0.0 || UV.x > 1.0 || UV.y < 0.0 || UV.y > 1.0) discard;
	float a = texture(words, UV).a;
	float front = FRONT_FACING ? 1.0 : 0.0;
	// Steel: its edges are rounded off, so they catch the light, and what it mirrors runs across it.
	vec2 d = 5.0 / vec2(textureSize(words, 0));
	float l = textureLod(words, UV - vec2(d.x, 0.0), 2.6).a - textureLod(words, UV + vec2(d.x, 0.0), 2.6).a;
	float u = textureLod(words, UV - vec2(0.0, d.y), 2.6).a - textureLod(words, UV + vec2(0.0, d.y), 2.6).a;
	float way = clamp(0.5 - (l * 0.6 + u) * 1.5, 0.0, 1.0);
	float sky = 0.5 + 0.5 * sin(UV.y * 15.0 + way * 3.0 + dot(VIEW, NORMAL) * 7.0);
	float lit = mix(1.0, 0.10 + 0.95 * clamp(way * 0.7 + sky * 0.42, 0.0, 1.0), steel);
	ALBEDO = color.rgb * lit * mix(0.5, 1.0, front);
	EMISSION = color.rgb * lit * 0.05 * front;
	METALLIC = 0.55 * steel * front;
	ALPHA = a;
	ROUGHNESS = mix(0.38, 0.22, steel);
	SPECULAR = 0.4;
}"

static var _shader: Shader

var car: Node3D
var words := ""              # nothing: no sticker
var color := Color.WHITE
var size := 1.0
var steel := false
var _bits: Array = []        # [the glass, its number there, our sticker]
var _was := 0
var _until := 0
var _t := 0.0
var _panes := []
var _panes_t := -9999

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func choose(w: String, c: Color, s: float, m: bool) -> void:
	_until = Time.get_ticks_msec() + 1500
	for k in get_children():
		if k.has_method("take_control"):
			k.call("take_control")
	_take(w, c, s, m)

func is_like(w: String, c: Color, s: float, m: bool) -> bool:
	return words == w and steel == m and absf(size - s) < 0.005 and Vector3(color.r - c.r, color.g - c.g, color.b - c.b).length() < 0.01

func _take(w: String, c: Color, s: float, m: bool) -> void:
	if is_like(w, c, s, m):
		return
	words = Words.clean(w)
	color = Color(c.clamp(), 1.0)
	size = clampf(s, 0.3, 1.0)
	steel = m
	_clear()
	_was = 0
	_t = 0.0

func _clear() -> void:
	for e: Array in _bits:
		if is_instance_valid(e[2]):
			(e[2] as Node).queue_free()
	_bits.clear()

func _process(dt: float) -> void:
	if words == "":
		return
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.3
	var g := glass()
	if g == null or not is_instance_valid(car) or not car.is_inside_tree():
		return
	var now := 7
	for mi: MeshInstance3D in g.call("_glass_list", car):
		now = hash([now, mi.get_instance_id(), mi.is_visible_in_tree()])       # a convertible has another one with its roof up
	if now != _was or _bits.any(func(e: Array) -> bool: return not is_instance_valid(e[2])):
		_was = now
		_clear()
		_build(g)
	for e: Array in _bits:
		if is_instance_valid(e[0]) and is_instance_valid(e[2]):
			(e[2] as Node3D).visible = not gone(g, e[0], e[1])

func glass() -> Node:
	var sc := get_tree().current_scene
	var g := sc.get_node_or_null(^"Glass") if sc else null
	return g if g and g.has_method("_islands_of") and g.has_method("_arrays") and g.has_method("_glass_list") else null

static func gone(g: Node, mi: MeshInstance3D, i: int) -> bool:
	var key := str(g.call("_key_of", mi, i))
	return key != "" and int(((g.get("_state") as Dictionary).get(key, [0]) as Array)[0]) >= 2

# From a part of the car into the car, with everything shut: a tailgate that's up has its window there too.
func _to_car(n: Node) -> Transform3D:
	var xf := Transform3D()
	while n and n != car:
		if n is Node3D:
			xf = ((n as VehicleOpening).xform_at(0.0) if n is VehicleOpening else (n as Node3D).transform) * xf
		n = n.get_parent()
	return xf

# The rear window, or both halves of it: { mi, i, b } with its box in the car.
func panes() -> Array:
	if Time.get_ticks_msec() - _panes_t < 700 and _panes.all(func(e: Dictionary) -> bool: return is_instance_valid(e.mi)):
		return _panes
	_panes_t = Time.get_ticks_msec()
	_panes = []
	var g := glass()
	var seats: Variant = car.get("seats")
	if g == null or not seats is Array or (seats as Array).is_empty() or not is_instance_valid(seats[0]):
		return _panes
	var front: float = (seats[0] as Node3D).position.z
	var low: float = (seats[0] as Node3D).position.y - 0.3
	var all := []
	for mi: MeshInstance3D in g.call("_glass_list", car):
		var nm := str(mi.name).to_lower()
		if NOT.any(func(w: String) -> bool: return nm.contains(w)) or not _of(mi) or not mi.is_visible_in_tree():
			continue
		var to := _to_car(mi)
		var isl: Array = g.call("_islands_of", mi)
		for i in isl.size():
			var b: AABB = to * (isl[i].aabb as AABB)
			var n := (to.basis.inverse().transposed() * (isl[i].n as Vector3)).normalized()
			var c := b.get_center()
			var tall := Vector2(b.size.y, b.size.z).length()
			if absf(n.x) > 0.5 or absf(n.z) < 0.2 or c.z < front + 0.25 or c.y < low or b.size.x < 0.25 or tall < 0.15:
				continue
			var way := n if n.z > 0.0 else -n
			all.append({ mi = mi, i = i, b = b, big = b.size.x * tall, out = c.dot(Vector3(0, way.y, way.z).normalized()) })
	if all.is_empty():
		return _panes
	var most := 0.0
	for e: Dictionary in all:
		most = maxf(most, e.big)
	# The one furthest back: a limousine and a police car have glass behind the driver too.
	all = all.filter(func(e: Dictionary) -> bool: return e.big > most * 0.3)
	all.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return (p.b as AABB).get_center().z > (q.b as AABB).get_center().z)
	var main: AABB = all[0].b
	for e: Dictionary in all:
		var b: AABB = e.b
		if absf(b.get_center().z - main.get_center().z) > 0.3 or absf(b.get_center().y - main.get_center().y) > 0.2:
			continue
		# The same pane twice, its inside and its outside: only the one further out.
		var twin := -1
		for k in _panes.size():
			var o: AABB = _panes[k].b
			if minf(o.end.x, b.end.x) - maxf(o.position.x, b.position.x) > 0.3 * b.size.x:
				twin = k
		if twin < 0:
			_panes.append(e)
		elif float(e.out) > float(_panes[twin].out):
			_panes[twin] = e
	# In the middle, or two halves next to each other. Little windows at the sides are something else.
	var lo := INF
	var hi := -INF
	var wide := 0.0
	for e: Dictionary in _panes:
		lo = minf(lo, e.b.position.x)
		hi = maxf(hi, e.b.end.x)
		wide += e.b.size.x
	if absf(lo + hi) > 0.5 or hi - lo > wide + 0.45:
		_panes = []
	return _panes

func _of(mi: Node) -> bool:
	var n := mi.get_parent()
	while n and n != car:
		if n is CharacterController or n is RigidBody3D:
			return false
		n = n.get_parent()
	return n == car

func _build(g: Node) -> void:
	var pic := Words.picture(words)
	if pic == null:
		return
	# The outer side of every pane, in the car.
	var sets := []
	var n := Vector3.ZERO
	for e: Dictionary in panes():
		var p: Dictionary = (g.call("_islands_of", e.mi) as Array)[e.i]
		var a: Array = g.call("_arrays", e.mi, int(p.s))
		var v: PackedVector3Array = a[0]
		var ix: PackedInt32Array = a[1]
		var to := _to_car(e.mi)
		var sides := [[], []]
		var big := [0.0, 0.0]
		var deep := [0.0, 0.0]
		var way := (to.basis.inverse().transposed() * (p.n as Vector3)).normalized()
		if way.z < 0.0:
			way = -way
		for t: int in (p.tris as PackedInt32Array):
			var q: Array = [to * v[ix[t * 3]], to * v[ix[t * 3 + 1]], to * v[ix[t * 3 + 2]]]
			var c: Vector3 = (q[1] - q[0]).cross(q[2] - q[0])
			var l := c.length()
			if l < 1e-10 or absf(c.dot(way)) < 0.35 * l:
				continue
			var k := 0 if c.dot(way) > 0.0 else 1
			if k == 1:
				q.reverse()
			sides[k].append(q)
			big[k] += l
			deep[k] += l * ((q[0] + q[1] + q[2]) / 3.0).dot(way)
		var use: Array = sides[0] + sides[1]
		if minf(big[0], big[1]) > 0.3 * maxf(big[0], big[1]):
			use = sides[0] if deep[0] / big[0] >= deep[1] / big[1] else sides[1]
		for q: Array in use:
			n += (q[1] - q[0]).cross(q[2] - q[0])
		sets.append([e, to, use])
	n.x = 0.0
	n = n.normalized()
	if n == Vector3.ZERO:
		return
	var up := (Vector3.UP - n * n.y).normalized()
	var lo := INF
	var hi := -INF
	for s: Array in sets:
		for q: Array in s[2]:
			for w: Vector3 in q:
				lo = minf(lo, w.dot(up))
				hi = maxf(hi, w.dot(up))
	# As big as fits: the glass is narrower at the top, and its rubber covers the edge.
	var mid := lerpf(lo, hi, 0.5)
	var long := float(pic.get_width()) / pic.get_height()
	var h := (hi - lo) * 0.88
	var x := 0.0
	for k in 40:
		var a := _wide(sets, up, mid + h * 0.42)
		var b := _wide(sets, up, mid - h * 0.28)
		var c := Vector2(maxf(a.x, b.x), minf(a.y, b.y))
		x = (c.x + c.y) * 0.5
		if h * long <= (c.y - c.x) * 0.9:
			break
		h *= 0.95
	# Two short words in a wide window: wider letters fill it better.
	var l := _wide(sets, up, mid + h * 0.42)
	var r := _wide(sets, up, mid - h * 0.42)
	long *= clampf((minf(l.y, r.y) - maxf(l.x, r.x)) * 0.86 / (h * long), 1.0, 1.4)
	h *= size
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CODE
	for s: Array in sets:
		var back := (s[1] as Transform3D).affine_inverse()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var any := false
		for q: Array in s[2]:
			var face: Vector3 = ((q[1] - q[0]) as Vector3).cross(q[2] - q[0]).normalized()
			var uv: Array = q.map(func(w: Vector3) -> Vector2: return Vector2(0.5 + (w.x - x) / (h * long), 0.5 - (w.dot(up) - mid) / h))
			if [0, 1].any(func(i: int) -> bool: return uv.all(func(u: Vector2) -> bool: return u[i] < 0.0) or uv.all(func(u: Vector2) -> bool: return u[i] > 1.0)):
				continue
			any = true
			for i: int in [2, 1, 0]:         # the game's faces look at you with their corners the other way round
				st.set_normal((back.basis * face).normalized())
				st.set_uv(uv[i])
				st.add_vertex(back * (q[i] + n * OUT))
		if not any:
			continue
		var m := MeshInstance3D.new()
		m.name = "GloveboxRearSticker"
		m.mesh = st.commit()
		var mat := ShaderMaterial.new()
		mat.shader = _shader
		mat.render_priority = 2
		mat.set_shader_parameter("words", pic)
		mat.set_shader_parameter("color", color)
		mat.set_shader_parameter("steel", 1.0 if steel else 0.0)
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visibility_range_end = 220.0
		for k: StringName in [&"tld_no_wear", &"glass_seen", &"glass_overlay"]:
			m.set_meta(k, true)
		m.set_meta(&"glass_surfs", PackedInt32Array())
		(s[0].mi as Node).add_child(m)
		_bits.append([s[0].mi, s[0].i, m])

# From where to where there's glass at that height.
func _wide(sets: Array, up: Vector3, at: float) -> Vector2:
	var out := Vector2(INF, -INF)
	for s: Array in sets:
		for q: Array in s[2]:
			for i in 3:
				var a: Vector3 = q[i]
				var b: Vector3 = q[(i + 1) % 3]
				var da := a.dot(up) - at
				var db := b.dot(up) - at
				if da * db <= 0.0 and absf(da - db) > 1e-7:
					var x := lerpf(a.x, b.x, da / (da - db))
					out = Vector2(minf(out.x, x), maxf(out.y, x))
	return out if out.x < out.y else Vector2.ZERO

func save_data() -> Dictionary:
	return { words = words, color = color, size = size, steel = steel } if words != "" else {}

func load_data(d: Dictionary) -> void:
	_heard(d.get("words", ""), d.get("color", Color.WHITE), d.get("size", 1.0), d.get("steel", false))

func get_net_state() -> Array:
	return [words, color, snappedf(size, 0.01), steel]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() == 4 and Time.get_ticks_msec() >= _until:
		_heard(state[0], state[1], state[2], state[3])

func _heard(w: Variant, c: Variant, s: Variant, m: Variant) -> void:
	if w is String and (w as String).length() <= 64 and c is Color and m is bool and (s is float or s is int) and is_finite(float(s) + c.r + c.g + c.b):
		_take(Words.clean(w), c, float(s), m)
