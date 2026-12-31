extends Node
# Police paint for anything with paint on it: cars, buses, the RV, the Peel, the helicopter and the plane. It knows by itself where the
# doors, the hood and the roof are. Shared with the others and saved. A spray can or a panel that gets worse doesn't take it off.

const DIR := "res://glovebox/mods/police/"
const PAINT := "res://addons/tld_items/tld_paintwork.gd"
const STYLES := ["Off", "Black and white", "White with a blue band"]
# Sheet metal the game doesn't count as painted, by the name of what it's made of.
const MORE := { "bus02_full": "Material_01722", "targonca_full": "Material.002" }
const SKIN := """shader_type spatial;
render_mode cull_back;
uniform mat4 to_car = mat4(1.0);
uniform sampler2D words : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform int style = 1;
uniform vec4 doors = vec4(-1.0, 1.0, 0.0, 1.0);   // from, to along the car, and bottom, belt line
uniform vec4 band = vec4(0.4, 0.6, 0.0, 0.0);     // the band's bottom and top
uniform vec4 word = vec4(0.0, 1.0, 0.0, 1.0);     // on the right: where its middle is and how long it may be. Then the left
uniform vec4 hood = vec4(0.0);                    // middle along the car, how wide the word is, how high it lies at least, and at most
uniform vec4 tail = vec4(0.0);                    // the same for the trunk's lid
uniform vec4 back = vec4(0.0);                    // the back: middle height, how wide the word is, from where along the car, on the side (m)
uniform vec4 roof = vec4(0.0);                    // middle along the car, how wide the number is, from which height, its turn
uniform vec4 front_ = vec4(0.0);                  // the fender: middle along the car, height of the letters, middle height, on or off
uniform vec4 num = vec4(1.0, 2.0, 3.0, 4.0);
varying vec3 p;
varying vec3 n;
void vertex() {
	p = (to_car * vec4(VERTEX, 1.0)).xyz;
	n = normalize(mat3(to_car) * NORMAL);
}
float ink(vec2 uv, vec4 part) {
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) return 0.0;
	return 1.0 - texture(words, part.xy + uv * part.zw).r;
}
float police(vec2 at, float tall, float serif) {      // the letters' middle is at 0, x to the right
	return ink(vec2(at.x / (tall * 3.6) + 0.5, 0.5 - at.y / tall), serif > 0.5 ? vec4(0.518, 0.028, 0.464, 0.257) : vec4(0.018, 0.028, 0.472, 0.266));
}
float number(vec2 at, float tall) {
	vec2 uv = vec2(at.x / (tall * 2.45) + 0.5, 0.5 - at.y / tall);
	if (uv.x < 0.0 || uv.x >= 1.0) return 0.0;
	float i = floor(uv.x * 5.0);
	float d = i < 0.5 ? num.x : i < 1.5 ? num.y : i < 2.5 ? 10.0 : i < 3.5 ? num.z : num.w;
	return ink(vec2(fract(uv.x * 5.0), uv.y), vec4(d / 11.0, 0.562, 1.0 / 11.0, 0.400));
}
float rnd(vec2 q) { return fract(sin(dot(q, vec2(12.9898, 78.233))) * 43758.5453); }
float cloud(vec2 q) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(rnd(i), rnd(i + vec2(1.0, 0.0)), f.x), mix(rnd(i + vec2(0.0, 1.0)), rnd(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec3 black = vec3(0.010, 0.010, 0.012);
	vec3 white = style == 1 ? vec3(0.70, 0.70, 0.68) : vec3(0.76, 0.77, 0.77);
	vec3 blue = vec3(0.012, 0.055, 0.30);
	float high = doors.w - doors.z;
	bool mid = p.z > doors.x && p.z < doors.y;
	bool side = abs(n.x) > 0.5;
	float way = n.x > 0.0 ? -1.0 : 1.0;               // so that it reads from both sides
	vec3 c = white;
	vec3 letters = black;
	float e = fwidth(p.y) + 0.0005;
	vec2 here = n.x > 0.0 ? word.xy : word.zw;
	if (style == 1) {
		c = mid || p.y > doors.w + 0.17 ? white : black;
		if (side) c = mix(c, mid ? black : white, police(vec2((p.z - here.x) * way, p.y - doors.z - high * 0.50), min(high * 0.40, here.y / 3.6), 0.0));
		if (side && !mid && p.z > doors.y && abs(p.z - here.x) > here.y * 0.5) c = mix(c, white, number(vec2((p.z - doors.y - high * 0.75) * way, p.y - doors.w + high * 0.35), high * 0.16));
		letters = mid || p.y > doors.w + 0.17 ? black : white;
	} else {
		letters = blue;
		float wide = band.y - band.x;
		// The band goes all the way round the sides and the back, and a thin line runs along under it.
		if (abs(n.y) < 0.75 && n.z > -0.75 && abs(p.x) < band.z) {
			float in_ = smoothstep(band.x - e, band.x + e, p.y) * (1.0 - smoothstep(band.y - e, band.y + e, p.y));
			float line = smoothstep(band.x - wide * 0.30 - e, band.x - wide * 0.30 + e, p.y) * (1.0 - smoothstep(band.x - wide * 0.17 - e, band.x - wide * 0.17 + e, p.y));
			c = mix(c, blue, max(in_, line));
		}
		if (side) {
			c = mix(c, white, police(vec2((p.z - here.x) * way, p.y - (band.x + band.y) * 0.5), min(wide * 0.70, here.y / 3.6), 1.0));
			if (front_.w > 0.5) {
				c = mix(c, blue, police(vec2((p.z - front_.x) * way, p.y - front_.z), front_.y, 0.0));
			}
			if (!mid && p.z > doors.y && abs(p.z - here.x) > here.y * 0.5) c = mix(c, white, number(vec2((p.z - doors.y - wide * 1.6) * way, p.y - (band.x + band.y) * 0.5), wide * 0.55));
		}
	}
	if (n.y > 0.5 && hood.y > 0.0 && p.z < doors.x && p.y > hood.z && p.y < hood.w)
		c = mix(c, letters, police(vec2(-p.x, p.z - hood.x), hood.y / 3.6, 0.0));       // for whoever stands in front of it
	if (n.y > 0.7 && tail.y > 0.0 && p.z > doors.y && p.y > tail.z && p.y < tail.w)
		c = mix(c, letters, police(vec2(p.x, tail.x - p.z), tail.y / 3.6, 0.0));
	if (n.z > 0.6 && back.y > 0.0 && p.z > back.z)
		c = mix(c, style == 1 ? letters : white, police(vec2(p.x, p.y - back.x), back.y / 3.6, 0.0));
	if (n.y > 0.7 && roof.y > 0.0 && p.y > roof.z)
		c = mix(c, black, number(vec2(p.x, roof.x - p.z), roof.y / 2.45));
	// A desert patrol car is dusty low down.
	vec2 q = side ? p.zy : p.xz;
	float dust = clamp((doors.z + high * 0.35 - p.y) / (high * 0.6), 0.0, 1.0) * 0.55 + 0.05;
	dust *= 0.45 + 0.8 * cloud(q * 5.0) * (0.5 + cloud(q * 23.0));
	ALBEDO = mix(c, vec3(0.36, 0.25, 0.15), clamp(dust, 0.0, 0.6));
	ROUGHNESS = mix(0.32, 0.85, clamp(dust * 1.6, 0.0, 1.0));
	SPECULAR = 0.5;
}
"""

var car: Node3D
var style := 0
var _until := 0
var _shown := 0
var _coat: Array = []        # [mesh, surface, paint, what was on it]
var _t := 0.0
var _count := 0
static var _shader: Shader
static var _words: Texture2D

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func be(s: int) -> void:
	style = clampi(s, 0, STYLES.size() - 1)
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")
	_t = 0.0

func get_net_state() -> Array:
	return [style]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() >= 1 and Time.get_ticks_msec() >= _until:
		style = clampi(int(s[0]), 0, STYLES.size() - 1)

func save_data() -> Dictionary:
	return { style = style } if style > 0 else {}

func load_data(d: Dictionary) -> void:
	style = clampi(int(d.get("style", 0)), 0, STYLES.size() - 1)

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.5
	var p := car.get_node_or_null(^"GloveboxPolice")
	var want := style if style > 0 else 1 if p and p.get("on") == true else 0
	if want == 0 and _shown == 0:
		return
	var cond: Variant = car.get("_cond")
	if not cond is Dictionary or (cond as Dictionary).is_empty():
		return
	if want != _shown or want > 0 and _pieces(cond) != _count:       # a door from another car too
		_off()
		_shown = want
		_count = _pieces(cond)
		if want > 0:
			_dress(want)
	for c: Array in _coat:
		if is_instance_valid(c[0]) and (c[0] as MeshInstance3D).get_surface_override_material(c[1]) != c[2]:
			c[3] = (c[0] as MeshInstance3D).get_surface_override_material(c[1])
			(c[0] as MeshInstance3D).set_surface_override_material(c[1], c[2])

static func _pieces(cond: Dictionary) -> int:
	var n := 0
	for k: String in cond:
		for s: Array in cond[k]:
			n += int((s[0] as Object).get_instance_id() % 100003) if is_instance_valid(s[0]) else 0
	return n

func _off() -> void:
	for c: Array in _coat:
		if is_instance_valid(c[0]) and (c[0] as MeshInstance3D).get_surface_override_material(c[1]) == c[2]:
			(c[0] as MeshInstance3D).set_surface_override_material(c[1], c[3] if is_instance_valid(c[3]) else null)
	_coat.clear()

# ---------- what goes where ----------

func _dress(how: int) -> void:
	var P := load(PAINT) as GDScript
	if P == null:
		return
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SKIN
		var im := Image.load_from_file(DIR + "words.png")
		if im:
			im.generate_mipmaps()
			_words = ImageTexture.create_from_image(im)
	var cond: Dictionary = car.get("_cond")
	var inv := car.global_transform.affine_inverse()
	var all := []            # [mesh, surface, to the car's space, piece]
	var box := AABB()
	var tris: Array = []
	for piece: String in cond:
		for s: Array in cond[piece]:
			if not is_instance_valid(s[0]) or not P.call("is_paint", s):
				continue
			var m := s[0] as MeshInstance3D
			if m == null or m.mesh == null or int(s[1]) >= m.mesh.get_surface_count():
				continue
			var x := inv * m.global_transform
			var o: Node = m
			while o and o != car:
				if o is VehicleOpening:       # as if it was closed
					x = (o as VehicleOpening).base * ((o as Node3D).global_transform.affine_inverse() * m.global_transform)
					break
				o = o.get_parent()
			all.append([m, int(s[1]), x, piece])
			var arr := m.mesh.surface_get_arrays(int(s[1]))
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix: Variant = arr[Mesh.ARRAY_INDEX]
			var has: bool = ix is PackedInt32Array and not (ix as PackedInt32Array).is_empty()
			for k in range(0, (ix.size() if has else vs.size()) - 2, 3):
				var t := [x * vs[ix[k] if has else k], x * vs[ix[k + 1] if has else k + 1], x * vs[ix[k + 2] if has else k + 2]]
				tris.append(t)
				for v: Vector3 in t:
					box = AABB(v, Vector3.ZERO) if box.size == Vector3.ZERO and box.position == Vector3.ZERO else box.expand(v)
	var more := str(MORE.get(car.scene_file_path.get_file().get_basename(), ""))
	if more != "":
		for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
			for i in m.mesh.get_surface_count() if m.mesh else 0:
				var on := m.mesh.surface_get_material(i)
				if on and on.resource_name == more:
					var x := inv * m.global_transform
					all.append([m, i, x, ""])
					var f := m.mesh.get_faces()
					for k in range(0, f.size() - 2, 3):
						tris.append([x * f[k], x * f[k + 1], x * f[k + 2]])
						for q in 3:
							box = AABB(x * f[k + q], Vector3.ZERO) if box.size == Vector3.ZERO and box.position == Vector3.ZERO else box.expand(x * f[k + q])
	if all.is_empty():
		return
	var set_ := fit(car, box, tris, how)
	var id := absi(hash(str(car.scene_file_path) + str(car.get("paint_seed")) + str(car.get("color_seed"))))
	for a: Array in all:
		var mat := ShaderMaterial.new()
		mat.shader = _shader
		mat.set_shader_parameter("to_car", a[2])
		mat.set_shader_parameter("style", how)
		mat.set_shader_parameter("num", Vector4(1 + id % 4, id / 7 % 10, id / 71 % 10, id / 713 % 10))
		if _words:
			mat.set_shader_parameter("words", _words)
		for k: String in set_:
			mat.set_shader_parameter(k, set_[k])
		_coat.append([a[0], a[1], mat, (a[0] as MeshInstance3D).get_surface_override_material(a[1])])

static func fit(car_: Node3D, box: AABB, tris: Array, how: int) -> Dictionary:
	var z := Vector2(INF, -INF)
	var y := Vector2(INF, -INF)
	var belt := 0.0
	var n := 0
	for o: Variant in car_.get("openings") if car_.get("openings") is Array else []:
		if not is_instance_valid(o) or not o is VehicleOpening or not o.blocks_when_closed or o.handle == Vector3.ZERO or o.has_meta(&"lid"):
			continue
		for q: Array in o.boxes():
			var a: AABB = (o.base * (q[1] as Transform3D)) * AABB((q[0] as Vector3) * -0.5, q[0])
			z = Vector2(minf(z.x, a.position.z), maxf(z.y, a.end.z))
			y = Vector2(minf(y.x, a.position.y), maxf(y.y, a.end.y))
		belt += (o.base * (o.handle as Vector3)).y
		n += 1
	var long := box.size.z
	if n == 0 or z.x > z.y:
		z = Vector2(box.position.z + long * 0.3, box.end.z - long * 0.3)
		y.x = box.position.y + box.size.y * 0.08
		y.y = box.position.y + box.size.y * 0.55
	else:
		y.x = maxf(y.x, box.position.y)
		y.y = belt / n + 0.05
	# On something long, like a bus, the doors are all over the place.
	if z.y - z.x > long * 0.62 or long > 6.0:
		z = Vector2(box.position.z + long * 0.28, box.end.z - long * 0.28)
	var plane := car_.has_method("tail_dead")
	if plane:
		z = Vector2(-0.88, 0.05)
		y = Vector2(0.66, 1.34)
	var high := y.y - y.x
	var out := { doors = Vector4(z.x, z.y, y.x, y.y) }
	# The band sits just under the windows, and the word goes where the side is flat for long enough. How far up there's sheet metal, that's
	# looked up on the model from the side.
	var flank := tris.filter(func(t: Array) -> bool: return minf(t[0].x, minf(t[1].x, t[2].x)) > box.size.x * 0.22 and maxf(t[0].z, maxf(t[1].z, t[2].z)) > z.x and minf(t[0].z, minf(t[1].z, t[2].z)) < z.y)
	var glass := INF
	for q in 7:
		var at := lerpf(z.x, z.y, 0.14 + q * 0.12)
		var up := y.x + 0.18
		var gap := 0
		var last := -INF
		while up < box.end.y and gap < 3:
			if _hit(flank, up, at):
				last = up
				gap = 0
			else:
				gap += 1
			up += 0.025
		if last > y.x + 0.25:
			glass = minf(glass, last)
	var b1 := y.y + high * 0.03
	if not plane and glass < INF:
		b1 = clampf(glass - 0.025, y.x + high * 0.45, y.x + maxf(high * 1.15, 0.5))
	var b0 := b1 - clampf(high * 0.36, 0.09, 0.42)
	var room := (z.y - z.x) * (0.80 if how == 2 else 0.78)
	out["band"] = Vector4(b0, b1, 0.9 if plane else 99.0, 0.0)      # not along the wings
	var word := Vector4((z.x + z.y) * 0.5, room, (z.x + z.y) * 0.5, room)
	if plane:
		word = Vector4(1.55, 1.05, 1.55, 1.05)
	elif long > 5.2:
		# A bus has doors in the way, on one side more than on the other: the longest bit without any.
		for i in 2:
			var side := 1.0 if i == 0 else -1.0
			var gone := []
			for o: Variant in car_.get("openings") if car_.get("openings") is Array else []:
				if is_instance_valid(o) and o is VehicleOpening:
					for q: Array in o.boxes():
						var a: AABB = (o.base * (q[1] as Transform3D)) * AABB((q[0] as Vector3) * -0.5, q[0])
						if a.get_center().x * side > 0.4:
							gone.append(Vector2(a.position.z - 0.05, a.end.z + 0.05))
			var there := tris.filter(func(t: Array) -> bool: return minf(t[0].x * side, minf(t[1].x * side, t[2].x * side)) > 0.12)
			var from := NAN
			var best := Vector2.ZERO
			var at := box.position.z + 0.4
			while at < box.end.z - 0.3:
				var ok: bool = not gone.any(func(g: Vector2) -> bool: return at > g.x and at < g.y) and _hit(there, lerpf(b0, b1, 0.3), at) and _hit(there, lerpf(b0, b1, 0.8), at)
				if ok and is_nan(from):
					from = at
				elif not ok:
					from = NAN
				if ok and at - from > best.y - best.x:
					best = Vector2(from, at)
				at += 0.12
			if best.y - best.x > 0.6:
				word[i * 2] = (best.x + best.y) * 0.5
				word[i * 2 + 1] = (best.y - best.x) * 0.82
	out["word"] = word
	# What you'd hit straight from above, along the middle and a bit beside it.
	var strip := []
	for t: Array in tris:
		var lo: float = minf(t[0].x, minf(t[1].x, t[2].x))
		var hi: float = maxf(t[0].x, maxf(t[1].x, t[2].x))
		if lo < 0.52 and hi > -0.02:
			strip.append(t)
	var tops := []
	var step := 0.08
	var k := box.position.z + 0.04
	while k < box.end.z:
		tops.append([k, _top(strip, 0.0, k), _top(strip, 0.40, k)])
		k += step
	var top := box.end.y
	var high_ := -INF
	for t: Array in tops:
		if t[0] > z.x and t[0] < z.y:
			high_ = maxf(high_, t[1])
	if high_ > -INF:
		top = high_
	# A lid is flat for a while and lower than the roof: in front of the windshield, and behind the rear window.
	var h := _flat(tops.filter(func(t: Array) -> bool: return t[0] < z.x - 0.05), top - 0.22)
	if h.x > 0.35:
		out["hood"] = Vector4(h.y, minf(_half(tris, h.y, h.z) * 1.55, h.x * 2.2), h.z - 0.14, h.z + 0.14)
	var t_ := _flat(tops.filter(func(t: Array) -> bool: return t[0] > z.y + 0.05), top - 0.22)
	if t_.x > 0.25:
		out["tail"] = Vector4(t_.y, minf(_half(tris, t_.y, t_.z) * 1.5, t_.x * 2.6), t_.z - 0.10, t_.z + 0.10)
	var r := _flat(tops.filter(func(t: Array) -> bool: return t[1] > top - 0.10), INF)
	if r.x > 0.4:
		out["roof"] = Vector4(r.y + minf(r.x * 0.18, 0.5), clampf(r.x * 0.55, 0.45, 1.5), top - 0.16, 0.0)
	out["back"] = Vector4((b0 + b1) * 0.5, box.size.x * 0.40, box.end.z - 1.0, 0.0)
	# The fender in front of the doors: POLICE again, over the band.
	var fender := z.x - box.position.z
	if how == 2 and fender > 0.7 and long < 5.6:
		var tall := clampf(high * 0.13, 0.05, 0.16)
		out["front_"] = Vector4(z.x - tall * 1.8 - 0.10, tall, b1 + tall * 0.95, 1.0)
	return out

# [how long, middle, height] of the longest flat bit.
static func _flat(tops: Array, below: float) -> Vector3:
	var best := Vector3.ZERO
	var from := -1
	for i in range(tops.size() + 1):
		var ok: bool = i < tops.size() and tops[i][1] > -INF and tops[i][2] > -INF and tops[i][1] < below and absf(tops[i][1] - tops[i][2]) < 0.09 and (from < 0 or absf(tops[i][1] - tops[i - 1][1]) < 0.034)
		if ok and from < 0:
			from = i
		elif not ok and from >= 0:
			var long: float = tops[i - 1][0] - tops[from][0]
			if long > best.x:
				best = Vector3(long, (tops[i - 1][0] + tops[from][0]) * 0.5, tops[(i - 1 + from) / 2][1])
			from = -1
	return best

# How far it stays flat to the side.
static func _half(tris: Array, z: float, y: float) -> float:
	var near := tris.filter(func(t: Array) -> bool: return minf(t[0].z, minf(t[1].z, t[2].z)) <= z and maxf(t[0].z, maxf(t[1].z, t[2].z)) >= z)
	var x := 0.1
	while x < 1.0 and absf(_top(near, x + 0.04, z) - y) < 0.12:
		x += 0.04
	return x

static func _hit(tris: Array, y: float, z: float) -> bool:
	for q: Array in tris:
		var a: Vector3 = q[0]
		var b: Vector3 = q[1]
		var c: Vector3 = q[2]
		if y < minf(a.y, minf(b.y, c.y)) or y > maxf(a.y, maxf(b.y, c.y)) or z < minf(a.z, minf(b.z, c.z)) or z > maxf(a.z, maxf(b.z, c.z)):
			continue
		if Geometry2D.point_is_inside_triangle(Vector2(y, z), Vector2(a.y, a.z), Vector2(b.y, b.z), Vector2(c.y, c.z)):
			return true
	return false

static func _top(tris: Array, x: float, z: float) -> float:
	var best := -INF
	for q: Array in tris:
		var a: Vector3 = q[0]
		var b: Vector3 = q[1]
		var c: Vector3 = q[2]
		if x < minf(a.x, minf(b.x, c.x)) or x > maxf(a.x, maxf(b.x, c.x)) or z < minf(a.z, minf(b.z, c.z)) or z > maxf(a.z, maxf(b.z, c.z)):
			continue
		var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
		if absf(d) < 1e-9:
			continue
		var u := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / d
		var v := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / d
		if u >= -0.001 and v >= -0.001 and u + v <= 1.001:
			best = maxf(best, a.y * u + b.y * v + c.y * (1.0 - u - v))
	return best
