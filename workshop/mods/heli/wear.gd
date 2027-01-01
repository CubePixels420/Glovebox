extends Node
# How the helicopter looks: which colours it was painted in, which door came off another one, and the dirt the game has nothing for,
# on the glass, on the ceiling and behind the exhaust. All of it follows from the number that also decides the game's own rust, so
# everybody sees the same. Repainting, cleaning and saving go through the game.

const BODY := "car07paint"
const BAND := "car10paint"
const LOW := "car11paint"
const SKIDS := "car06paint"
const COLOURS := [Color(0.04, 0.11, 0.52), Color(0.04, 0.11, 0.52), Color(0.04, 0.11, 0.52), Color(0.50, 0.05, 0.04), Color(0.74, 0.68, 0.52), Color(0.10, 0.25, 0.13), Color(0.76, 0.30, 0.05),
	Color(0.78, 0.76, 0.72), Color(0.76, 0.56, 0.08), Color(0.22, 0.45, 0.62), Color(0.27, 0.28, 0.14), Color(0.12, 0.13, 0.14)]
const LIGHT := [Color(0.80, 0.77, 0.68), Color(0.78, 0.60, 0.12), Color(0.72, 0.30, 0.08)]
const DEEP := [Color(0.10, 0.11, 0.12), Color(0.04, 0.11, 0.40), Color(0.40, 0.05, 0.05)]
const DOORS := ["Fldoor", "Frdoor", "Rldoor", "Rrdoor"]        # any of these can be from another one

static var _glass := {}      # how dirty: the material
static var _plain := {}
static var _sooty: Shader
static var _soot_mesh: ArrayMesh
static var _soot_from: Mesh
static var _grime: Texture2D
static var _grime_solid: Texture2D

var heli: Node3D
var _t := 0.0
var _now := -1
var _body := 0
var _lived := 0.0
var _soot: ShaderMaterial

static func pick(seed_: int, what: String, of: int) -> int:
	return absi(hash([seed_, "heli " + what])) % of

# [body, stripe, below the stripe, skids]
static func colours(seed_: int) -> Array:
	var c: Color = COLOURS[pick(seed_, "colour", COLOURS.size())]
	var other: Color = LIGHT[pick(seed_, "second", LIGHT.size())] if c.get_luminance() < 0.42 else DEEP[pick(seed_, "second", DEEP.size())]
	var skids := Color(0.10, 0.10, 0.11) if pick(seed_, "skids", 5) < 2 else c
	match [0, 0, 0, 0, 1, 1, 1, 2, 2, 3][pick(seed_, "scheme", 10)]:
		1:
			return [c, other, c, skids]
		2:
			return [c, other, other, skids]
		3:
			return [c, DEEP[0] if other.get_luminance() > 0.3 else LIGHT[0], other, skids]
	return [c, c, c, skids]

# Right after the game has given everything its rust. `kept` when that came out of a save.
static func style(h: Node, kept: bool) -> void:
	var cond: Dictionary = h.get("_cond")
	var seed_: int = h.get("paint_seed")
	if cond.is_empty():
		return
	var all: Dictionary = h.get("sprayed")
	var odd := pick(seed_, "door", DOORS.size() * 3)          # one in three has a door from another one
	if not all.is_empty() and h.has_meta(&"heli_styled") and int(h.get_meta(&"heli_styled")) != seed_ and h.get_meta(&"heli_colours", {}) == all:
		all.clear()                 # those were ours, from before the real number was known
	if not kept and odd < DOORS.size() and cond.has(DOORS[odd]):
		h.call("set_condition", DOORS[odd], (cond[DOORS[odd]] as Array).map(func(s: Array) -> int: return clampi(int(s[3]) + 1 + pick(seed_, "worse", 2), 0, 4)))
	if not all.is_empty():
		return
	var c: Array = h.call("colours", seed_)
	for piece: String in cond:
		var now := {}
		for s: Array in cond[piece]:
			var k := [BODY, BAND, LOW, SKIDS].find(str(s[2]))
			if k >= 0:
				now[str(s[2])] = c[k]
		if odd < DOORS.size() and piece == DOORS[odd] and not now.is_empty():
			var o: Color = COLOURS[pick(seed_, "door colour", COLOURS.size())]
			for k: String in now:
				now[k] = o
		if not now.is_empty():
			all[piece] = now
	h.set_meta(&"heli_styled", seed_)
	h.set_meta(&"heli_colours", all.duplicate(true))
	(load("res://addons/tld_items/tld_paintwork.gd") as GDScript).call("show_all", h)

# ---------- the dirt ----------

func _ready() -> void:
	_t = randf() * 0.5

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or not is_instance_valid(heli):
		return
	_t = 1.0
	var cond: Dictionary = heli.get("_cond")
	var how := {}
	for piece: String in cond:
		for s: Array in cond[piece]:
			var m := s[0] as Node if is_instance_valid(s[0]) else null
			if m == null:
				continue
			var k := piece if piece != "Body" else str(m.get_meta(&"wear_part", "Body"))
			how[k] = maxi(int(how.get(k, 0)), int(s[3]))
	# Once it's been cleaned (the button, or a brush), the dust and the scratches over the paint are gone too, until it gets old again.
	var body := int(how.get("Body", 0))
	_lived += 1.0
	if heli.get("_remote") != true:
		if body > 0:
			heli.set("clean", false)
		elif _body > 0 and _lived > 5.0:
			heli.set("clean", true)
	_body = body
	var now := [how, heli.get("clean")].hash()
	if now == _now:
		return
	_now = now
	_dirty(how)

func _dirty(how: Dictionary) -> void:
	for m: MeshInstance3D in heli.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.has_meta(&"glass_overlay") or m.mesh.get_surface_count() < 1:
			continue
		var n := str(m.name)
		if n.begins_with("Window_"):
			_look(m, int(how.get(str(m.get_parent().name) if str(m.get_parent().name) in DOORS else "Body", 0)), true)
		elif n == "Ceiling_white":
			_look(m, int(how.get("Cabin", 0)), false)
	_smoke(int(how.get("Body", 0)))

# Dull glass and yellowed plastic, one of each kind for all of them.
func _look(m: MeshInstance3D, level: int, glass: bool) -> void:
	var was := m.get_surface_override_material(0)
	if was != null and not was.has_meta(&"heli_dirt"):
		return                      # wound down, or another mod's
	if level <= 0:
		m.set_surface_override_material(0, null)
		return
	var from := m.mesh.surface_get_material(0) as BaseMaterial3D
	var all := _glass if glass else _plain
	var key := [level, from]         # green glass stays green
	if not all.has(key) and from:
		var c := from.duplicate() as BaseMaterial3D
		c.set_meta(&"heli_dirt", true)
		c.resource_name = "glass" if glass else "plastic"
		var k := level / 4.0
		c.albedo_texture = grime(not glass)
		c.uv1_scale = Vector3.ONE * 0.8
		if glass:
			# The film is what you see of it, so it's more solid where it's dirty.
			c.albedo_color = Color(0.62, 0.57, 0.46, lerpf(from.albedo_color.a, 0.62, k * k))
			c.roughness = lerpf(from.roughness, 0.55, k)
		else:
			c.albedo_color = from.albedo_color.lerp(Color(0.46, 0.38, 0.24), k * 0.8)
			c.roughness = 0.9
		all[key] = c
	m.set_surface_override_material(0, all.get(key))

# Blotches and streaks. For glass they're in how see-through it is, else in how dark.
static func grime(solid := false) -> Texture2D:
	if _grime == null:
		var a := FastNoiseLite.new()
		a.seed = 11
		a.frequency = 0.012
		a.fractal_octaves = 5
		var im := a.get_seamless_image(128, 128)
		var b := FastNoiseLite.new()
		b.seed = 4
		b.frequency = 0.05
		var im2 := b.get_seamless_image(128, 128)
		var o := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		var q := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		for y in 128:
			for x in 128:
				# The fine ones run down.
				var v := clampf(im.get_pixel(x, y).r * 0.75 + im2.get_pixel(x, absi(y - 64) / 4).r * 0.45 - 0.1, 0.0, 1.0)
				o.set_pixel(x, y, Color(1, 1, 1, clampf(0.25 + v * v * 1.5, 0.0, 1.0)))
				var d := 1.0 - 0.55 * smoothstep(0.45, 0.85, v)
				q.set_pixel(x, y, Color(d, d * 0.97, d * 0.92))
		o.generate_mipmaps()
		q.generate_mipmaps()
		_grime = ImageTexture.create_from_image(o)
		_grime_solid = ImageTexture.create_from_image(q)
	return _grime_solid if solid else _grime

const SOOT := "shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform sampler2D grime : filter_linear_mipmap, repeat_enable;
uniform vec3 pipe;
uniform float much;
varying vec3 at;
void vertex() { at = VERTEX; }
void fragment() {
	float back = at.z - pipe.z;
	float wide = 0.16 + max(back, 0.0) * 0.07;
	float side = length(vec2(at.x - pipe.x, (at.y - pipe.y + 0.25 + back * 0.02) * 0.55));
	float a = exp(-max(back, 0.0) / 1.5) * smoothstep(-0.25, 0.25, back) * (1.0 - smoothstep(wide * 0.5, wide * 1.7, side));
	float n = texture(grime, vec2(at.x * 1.3, at.z * 0.22)).a * 0.7 + texture(grime, at.xz * vec2(2.1, 0.9)).a * 0.6;
	ALBEDO = vec3(0.018, 0.016, 0.014);
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
	ALPHA = clamp(a * n * much, 0.0, 0.93);
}"

# The exhaust blackens the boom behind it.
func _smoke(level: int) -> void:
	var body := heli.get_node_or_null(^"Body/Body") as MeshInstance3D
	if body == null:
		return
	if _soot == null:
		if _soot_mesh == null or _soot_from != body.mesh:
			_soot_from = body.mesh
			_soot_mesh = _behind([body] + body.get_children())
		if _soot_mesh == null:
			return
		if _sooty == null:
			_sooty = Shader.new()
			_sooty.code = SOOT
		_soot = ShaderMaterial.new()
		_soot.shader = _sooty
		_soot.render_priority = 1
		_soot.set_shader_parameter("grime", grime())
		_soot.set_shader_parameter("pipe", _pipe())
		var m := MeshInstance3D.new()
		m.name = "GloveboxSandySoot"       # by this name the sandy cars mod leaves it alone
		m.mesh = _soot_mesh
		m.material_override = _soot
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visibility_range_end = 160.0
		m.set_meta(&"tld_no_wear", true)
		body.add_child(m)
	_soot.set_shader_parameter("much", 0.0 if level == 0 and heli.get("clean") == true else [0.25, 0.7, 1.1, 1.5, 1.9][clampi(level, 0, 4)])

# The end of the exhaust.
func _pipe() -> Vector3:
	return heli.call("_sz", "pipe") if heli and heli.has_method("_sz") and heli.call("_sz", "pipe") is Vector3 else Vector3(0, 2.35, 1.93)

static func _behind(from: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var some := false
	for n: Node in from:
		var m := n as MeshInstance3D
		if m == null or m.mesh == null or not str(m.name) in ["Body", "Body_band", "Body_low"]:
			continue
		var a := m.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var nm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		for i in range(0, ix.size() - 2, 3):
			var mid := (v[ix[i]] + v[ix[i + 1]] + v[ix[i + 2]]) / 3.0
			var end := maxf(v[ix[i]].z, maxf(v[ix[i + 1]].z, v[ix[i + 2]].z))
			if end < 1.75 or mid.z > 6.7 or mid.y < 1.5 or nm[ix[i]].y < -0.3:
				continue
			some = true
			for k in 3:
				st.set_normal(nm[ix[i + k]])
				st.add_vertex(v[ix[i + k]] + nm[ix[i + k]] * 0.002)
	return st.commit() if some else null
