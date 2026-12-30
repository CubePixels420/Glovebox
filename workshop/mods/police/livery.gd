extends Node3D
# What makes a car a police car: the paint, the bar on the roof and the siren. One copy sits on every car of that model and does
# nothing until it's told to. Shared with the others and saved with the car. It's on the panels themselves,
# and a spray can or a panel that gets worse doesn't take it off.

const PAINT := "res://addons/tld_items/tld_paintwork.gd"
const SKIN := """shader_type spatial;
render_mode cull_back;
uniform mat4 to_car = mat4(1.0);
uniform sampler2D words : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 doors = vec4(-1.0, 1.0, 0.0, 1.0);   // from, to along the car, and bottom, top
uniform vec4 tail = vec4(0.0);                    // the trunk's lid: its middle along the car, how wide a word fits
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
float rnd(vec2 q) { return fract(sin(dot(q, vec2(12.9898, 78.233))) * 43758.5453); }
float cloud(vec2 q) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(rnd(i), rnd(i + vec2(1.0, 0.0)), f.x), mix(rnd(i + vec2(0.0, 1.0)), rnd(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec3 black = vec3(0.010, 0.010, 0.012);
	vec3 white = vec3(0.70, 0.70, 0.68);
	float high = doors.w - doors.z;
	bool mid = p.z > doors.x && p.z < doors.y;
	bool pale = mid || p.y > doors.w + 0.17;
	vec3 c = pale ? white : black;
	if (abs(n.x) > 0.5) {
		float way = n.x > 0.0 ? -1.0 : 1.0;           // so that it reads from both sides
		if (mid) {
			float tall = high * 0.40;
			float wide = tall * 4.4;
			vec2 uv = vec2((p.z - (doors.x + doors.y) * 0.5) / wide * way + 0.5, 0.5 - (p.y - doors.z - high * 0.50) / tall);
			c = mix(c, black, ink(uv, vec4(0.0, 0.0, 1.0, 0.5)));
		} else if (p.z > doors.y) {
			float tall = high * 0.20;
			vec2 uv = vec2((p.z - doors.y - 0.80) / (tall * 1.5) * way + 0.5, 0.5 - (p.y - doors.w + high * 0.40) / tall);
			c = mix(c, white, ink(uv, vec4(0.0, 0.5, 0.36, 0.5)));
		}
	}
	if (n.y > 0.7 && tail.y > 0.0 && p.z > doors.y) {
		vec2 uv = vec2(p.x / tail.y + 0.5, 0.5 + (p.z - tail.x) / (tail.y / 4.4));
		c = mix(c, white, ink(uv, vec4(0.0, 0.0, 1.0, 0.5)));
	}
	// A desert patrol car is dusty low down.
	vec2 q = abs(n.x) > 0.5 ? p.zy : p.xz;
	float dust = clamp((doors.z + high * 0.35 - p.y) / (high * 0.6), 0.0, 1.0) * 0.55 + 0.07;
	dust *= 0.45 + 0.8 * cloud(q * 5.0) * (0.5 + cloud(q * 23.0));
	ALBEDO = mix(c, vec3(0.36, 0.25, 0.15), clamp(dust, 0.0, 0.6));
	ROUGHNESS = mix(0.32, 0.85, clamp(dust * 1.6, 0.0, 1.0));
	SPECULAR = 0.5;
}
"""

var car: Node3D
var on := false
var siren := false
var bolt := true           # the bolt outside on the rear doors: with it on nobody in the back gets out by himself
var _until := 0
var _built := false
var _t := 0.0
var _clock := 0.0
var _coat: Array = []      # [mesh, surface, paint]
var _look := 0.0
var _bar: Node3D
var _lamps: Array = []
var _snd: AudioStreamPlayer3D
static var _shader: Shader
static var _word: Texture2D
static var _wail: AudioStream

# H turns the lights and the siren on, and off again. The horn is gone.
func _unhandled_input(e: InputEvent) -> void:
	if not on or e.is_echo() or not InputMap.has_action(&"vehicle_horn") or not e.is_action_pressed(&"vehicle_horn"):
		return
	var d: Variant = car.call("driver")
	if is_instance_valid(d) and d.is_in_group(&"player") and d.get("remote") != true:
		be(true, not siren)

func _no_horn() -> void:
	if not InputMap.has_action(&"glovebox_no_horn"):
		InputMap.add_action(&"glovebox_no_horn")
	if "action_horn" in car:
		car.set("action_horn", &"glovebox_no_horn")
	var h: Variant = car.get("_horn")
	if is_instance_valid(h) and h is AudioStreamPlayer3D:
		(h as AudioStreamPlayer3D).volume_db = -80.0
		(h as AudioStreamPlayer3D).max_db = -24.0

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func be(yes: bool, loud: bool) -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")
	on = yes
	siren = loud

func set_bolt(yes: bool) -> void:
	be(on, siren)
	bolt = yes

func get_net_state() -> Array:
	return [on, siren, bolt]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() >= 2 and Time.get_ticks_msec() >= _until:
		on = s[0] == true
		siren = s[1] == true
		if s.size() > 2:
			bolt = s[2] == true

func save_data() -> Dictionary:
	return { police = true, bolt = bolt } if on else {}

func load_data(d: Dictionary) -> void:
	on = d.get("police") == true
	bolt = d.get("bolt", true) == true
	siren = false

func _process(dt: float) -> void:
	if not on:
		return
	_t -= dt
	if not _built and _t <= 0.0:
		_t = 0.5
		_build()
	if not _built:
		return
	_clock += dt
	_look -= dt
	if _look <= 0.0:
		_look = 0.5
		_keep_on()
	var cam := get_viewport().get_camera_3d()
	var near := cam != null and cam.global_position.distance_to(car.global_position) < 260.0
	var beat := int(_clock * 7.0) % 8
	for i in _lamps.size():
		var lit: bool = siren and near and beat in ([0, 2] if i == 0 else [4, 6])
		var l: Array = _lamps[i]
		if (l[0] as OmniLight3D).visible != lit:
			(l[0] as OmniLight3D).visible = lit
			(l[1] as StandardMaterial3D).emission_energy_multiplier = 7.0 if lit else 0.25
	if siren and _snd == null and _sound():
		_snd = AudioStreamPlayer3D.new()
		_snd.stream = _wail
		_snd.unit_size = 14.0
		_snd.max_distance = 450.0
		_snd.volume_db = -4.0
		_snd.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
		if AudioServer.get_bus_index(&"Effects") >= 0:
			_snd.bus = &"Effects"
		_bar.add_child(_snd)
	if _snd and _snd.playing != siren:
		_snd.playing = siren

static func _file(n: String) -> String:
	return "res://glovebox/mods/police/" + n

static func _sound() -> bool:
	if _wail == null and FileAccess.file_exists(_file("siren.ogg")):
		_wail = AudioStreamOggVorbis.load_from_file(_file("siren.ogg"))
		_wail.set("loop", true)
	return _wail != null

# ---------- the look ----------

func _build() -> void:
	var cond: Variant = car.get("_cond")
	var P := load(PAINT) as GDScript
	if P == null or not cond is Dictionary or (cond as Dictionary).is_empty():
		return
	_built = true
	_no_horn()
	_cage()
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SKIN
		var im := Image.load_from_file(_file("word.png"))
		if im:
			im.generate_mipmaps()
			_word = ImageTexture.create_from_image(im)
	# From the front of the front doors to the back of the back ones.
	var z := Vector2(INF, -INF)
	var y := Vector2(INF, -INF)
	for o: Variant in car.get("openings"):
		if not is_instance_valid(o) or not o is VehicleOpening or not o.blocks_when_closed or o.handle == Vector3.ZERO or o.has_meta(&"lid"):
			continue
		for q: Array in o.boxes():
			var a: AABB = (o.base * (q[1] as Transform3D)) * AABB((q[0] as Vector3) * -0.5, q[0])
			z = Vector2(minf(z.x, a.position.z), maxf(z.y, a.end.z))
			y = Vector2(minf(y.x, a.position.y), maxf(y.y, a.position.y + a.size.y))
	if z.x > z.y:
		z = Vector2(-0.9, 1.1)
		y = Vector2(-0.3, 0.7)
	# The handles are at the height of the belt line.
	var belt := 0.0
	var n := 0
	for o: Variant in car.get("openings"):
		if is_instance_valid(o) and o is VehicleOpening and o.blocks_when_closed and o.handle != Vector3.ZERO and not o.has_meta(&"lid"):
			belt += (o.base * (o.handle as Vector3)).y
			n += 1
	y.y = belt / n + 0.05 if n > 0 else (y.x + y.y) * 0.5
	var roof := -INF
	var ends := -INF         # how high the roof is out where the bar's feet stand
	var inv := car.global_transform.affine_inverse()
	var back := Vector3.ZERO
	var seats: Array = car.get("seats")
	var over: float = (seats[0] as Node3D).position.z + 0.15 if not seats.is_empty() else 0.0
	for piece: String in cond:
		for s: Array in cond[piece]:
			if not is_instance_valid(s[0]) or not P.call("is_paint", s):
				continue
			var m := s[0] as MeshInstance3D
			if m.mesh == null or int(s[1]) >= m.mesh.get_surface_count():
				continue
			var x := inv * m.global_transform
			var o: Node = m
			while o and o != car:
				if o is VehicleOpening:
					x = (o as VehicleOpening).base * ((o as Node3D).global_transform.affine_inverse() * m.global_transform)
					break
				o = o.get_parent()
			var arr := m.mesh.surface_get_arrays(int(s[1]))
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix: Variant = arr[Mesh.ARRAY_INDEX]
			for k in range(0, (ix.size() if ix is PackedInt32Array and not ix.is_empty() else vs.size()) - 2, 3):
				var t: Array[Vector3] = []
				for j in 3:
					t.append(x * vs[ix[k + j] if ix is PackedInt32Array and not ix.is_empty() else k + j])
				for sx: float in [0.0, 0.42]:
					var on: Variant = Geometry3D.ray_intersects_triangle(Vector3(sx, 5, over), Vector3.DOWN, t[0], t[1], t[2])
					if on != null and sx == 0.0:
						roof = maxf(roof, on.y)
					elif on != null:
						ends = maxf(ends, on.y)
			if piece.begins_with("Trunk"):
				var bb := x * m.mesh.get_aabb()
				back = Vector3(bb.position.z, bb.end.z, bb.size.x)
			var mat := ShaderMaterial.new()
			mat.shader = _shader
			mat.set_shader_parameter("to_car", x)
			mat.set_shader_parameter("doors", Vector4(z.x, z.y, y.x, y.y))
			if _word:
				mat.set_shader_parameter("words", _word)
			_coat.append([m, int(s[1]), mat])
	for c: Array in _coat:
		(c[2] as ShaderMaterial).set_shader_parameter("tail", Vector4(lerpf(back.x, back.y, 0.52), back.z * 0.72, 0, 0))
	_keep_on()
	if roof == -INF:
		roof = 0.9
	_light_bar(Vector3(0, roof, over), clampf(roof - ends, 0.0, 0.12) if ends > -INF else 0.05)

# The partition behind the front seats and the bolt on the rear doors.
func _cage() -> void:
	var c := (load(_file("cage.gd")) as GDScript).new() as Node3D
	c.name = "GloveboxCage"
	c.set("car", car)
	c.set("badge", self)
	car.add_child(c)

func _keep_on() -> void:
	for c: Array in _coat:
		if is_instance_valid(c[0]) and (c[0] as MeshInstance3D).get_surface_override_material(c[1]) != c[2]:
			(c[0] as MeshInstance3D).set_surface_override_material(c[1], c[2])

func _mat(c: Color, rough: float, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m

func _piece(size: Vector3, at: Vector3, m: Material) -> void:
	var i := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	b.material = m
	i.mesh = b
	i.position = at
	i.set_meta(&"tld_no_wear", true)
	_bar.add_child(i)

func _light_bar(at: Vector3, drop: float) -> void:
	_bar = Node3D.new()
	_bar.name = "Bar"
	_bar.position = at
	add_child(_bar)
	var black := _mat(Color(0.02, 0.02, 0.022), 0.5)
	var grey := _mat(Color(0.55, 0.56, 0.58), 0.3)
	_piece(Vector3(1.02, 0.022, 0.17), Vector3(0, 0.052, 0), black)
	for x: float in [-0.42, 0.42]:
		_piece(Vector3(0.05, 0.06 + drop, 0.12), Vector3(x, 0.02 - drop * 0.5, 0), black)
	_piece(Vector3(0.20, 0.085, 0.15), Vector3(0, 0.105, 0), grey)
	_piece(Vector3(0.14, 0.045, 0.01), Vector3(0, 0.105, -0.08), black)
	for i in 2:
		var c := Color(0.9, 0.02, 0.02) if i == 0 else Color(0.02, 0.08, 0.95)
		var x := -0.305 if i == 0 else 0.305
		var m := _mat(c, 0.15, 0.25)
		_piece(Vector3(0.38, 0.095, 0.155), Vector3(x, 0.110, 0), m)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.15, 0.1) if i == 0 else Color(0.2, 0.35, 1.0)
		l.light_energy = 5.0
		l.omni_range = 16.0
		l.omni_attenuation = 1.2
		l.position = Vector3(x * 1.4, 0.32, 0)
		l.visible = false
		_bar.add_child(l)
		_lamps.append([l, m])
