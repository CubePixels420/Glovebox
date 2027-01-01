extends Node3D
# The jet engine. It's in the helicopter from the start, and it goes into any car like every other engine does. The game takes it for the
# big V8, so a save or a friend without Glovebox still gets something that runs. One copy of this sits on everything with an engine: it
# turns the fan, blows fire out of the pipe (only hot gas in something that flies) and makes the sound.

const SELF := "res://glovebox/mods/fast-parts/jet.gd"
const PARTS := "res://glovebox/mods/fast-parts/parts.gd"
const ENGINES := "res://addons/tld_items/tld_engines.gd"
const FAST := "car07_full:car07engine1"
const V8 := "car07engine1"
const MARK := "|make_engine:jet"
const LONG := 0.92           # metres
const PULL := 5.0            # what the wheels get, m/s2. The rest it pushes itself, so they don't dig in
const PUSH := 9.0            # m/s2 out of the pipe at full gas
const TOP := 120.0           # m/s
const NEAR := 60.0
const CAPS := Vector3(0.10, 0.02, -0.12)
const MADE_OF := { "g_case": "metal2_3_old", "g_steel": "metal2_1_used", "g_rust": "metal4_rusty", "g_burnt": "metal2_3_old", "g_dark": "darkmetal3_old", "g_hose": "darkrubber" }
const SOUNDS := "res://glovebox/mods/heli/"

static var _model: Node3D
static var _tried := false
static var _files := {}
static var _flame: ArrayMesh

var car: Node
var spool := 0.0
var fire := 0.0
var _mount: Node
var _look: Node3D
var _t := 0.0
var _jet: MeshInstance3D
var _glow: OmniLight3D
var _whine: AudioStreamPlayer3D
var _roar: AudioStreamPlayer3D
var _theirs: Node

static func data() -> Dictionary:
	var E: GDScript = load(ENGINES)
	var c: Vector3 = (E.call("spec", V8).box as AABB).get_center()
	return { type = "tld_" + V8, title = "Jet engine", mass = 60.0, engine = true, engine_kind = FAST,
			engine_load = { oil = float(E.call("oil_cap_of", FAST)), caps = {} }, source = "maker:" + PARTS + MARK, boxes = [[Vector3(0.38, 0.42, LONG), Transform3D(Basis(), c)]] }

static func is_jet(src: String) -> bool:
	return src.contains(MARK)

static func model() -> Node3D:
	if not _tried:
		_tried = true
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(SELF.get_base_dir().path_join("jet.glb")), "", st) == OK:
			_model = doc.generate_scene(st) as Node3D
			for m: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
				var own := ArrayMesh.new()
				for i in m.mesh.get_surface_count():
					var tool := SurfaceTool.new()
					tool.create_from(m.mesh, i)
					tool.generate_tangents()             # for the bumps in the rust
					tool.commit(own)
					var was := m.mesh.surface_get_material(i)
					own.surface_set_material(i, _metal(was))
				m.mesh = own
	return _model

# The same old metal the game's own engines and cars are made of.
static func _metal(was: Material) -> Material:
	var p := "res://assets/shared/materials/%s.tres" % MADE_OF.get(was.resource_name if was else "", "-")
	return load(p) as Material if ResourceLoader.exists(p) else was

static func make(into: Node3D) -> void:
	var m := model()
	if m == null:
		return
	var c := m.duplicate() as Node3D
	c.name = "JetEngine"
	into.add_child(c)
	for x: Node in c.find_children("*", "MeshInstance3D", true, false):
		x.set_meta(&"tld_no_wear", true)
	var sp: Dictionary = (load(ENGINES) as GDScript).call("spec", V8)
	c.position = (sp.box as AABB).get_center()
	c.scale = Vector3.ONE * LONG
	# The game looks for one of the V8's own pieces to know where its oil caps go. It gets one you can't see, in the place where the
	# caps end up on our oil tank and under the gearbox.
	for e: Dictionary in sp.meshes:
		if str(e.name) == "carburettors":
			var g := MeshInstance3D.new()
			g.name = "CapsGoHere"
			g.mesh = e.mesh
			g.transform = Transform3D(Basis(), CAPS) * (e.rest as Transform3D)
			g.visible = false
			g.set_meta(&"tld_no_wear", true)
			into.add_child(g)

func _ready() -> void:
	car = get_parent()
	process_priority = 20

func _heli() -> bool:
	return "collective" in car        # the plane too: its propeller does the pulling

func _find() -> void:
	_mount = null
	_look = null
	for m: Node in car.get("mounts"):
		if m.has_meta(&"engine") and m.get("mounted") == true and is_jet(str(m.get("look_src"))):
			_mount = m
			_look = (m as Node).find_child("JetEngine", true, false) as Node3D
			break
	if _theirs == null:
		for c in car.get_children():
			if c.get("_idle") is AudioStreamPlayer3D and c.get("_rev") is AudioStreamPlayer3D:
				_theirs = c

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.5
		_find()
	if _look == null or not is_instance_valid(_look) or not _look.is_inside_tree():
		if _jet and _jet.visible or _haze and _haze.visible or spool > 0.0:
			_quiet()
		return
	var on: bool = car.get("engine_on") == true
	var gas := clampf(absf(float(car.get("_net_pedal" if car.get("_remote") == true and "_net_pedal" in car else "throttle_input"))), 0.0, 1.0) if on else 0.0
	if _heli():
		var s := car.get_node_or_null(^"HeliSound")
		spool = float(s.get("spool")) if s else float(car.get("rotor"))
		fire = clampf(float(s.get("fire")) - 0.55, 0.0, 1.0) * 0.6 if s else 0.0
	else:
		var want := (0.36 + 0.64 * gas) if on else 0.0
		spool = move_toward(spool, want, dt * (0.55 if want > spool else 0.40))
		fire = lerpf(fire, clampf((spool - 0.45) * 1.7, 0.0, 1.0) * (0.35 + 0.65 * gas), 1.0 - exp(-dt * 6.0))
		_sing(dt, on)
	var cam := get_viewport().get_camera_3d()
	var far := cam == null or cam.global_position.distance_squared_to(_look.global_position) > NEAR * NEAR
	var fan := _look.get_node_or_null(^"JetSpin") as Node3D
	if fan and not far and spool > 0.01:
		fan.rotate_object_local(Vector3.BACK, minf(spool * 95.0, 0.9 / maxf(dt, 0.004)) * dt)
	if _heli():
		_shimmer(dt, far)
	else:
		_burn(far)

# It pushes the car along, whatever the wheels stand on.
func _physics_process(_dt: float) -> void:
	var body := car as RigidBody3D
	if _look == null or fire < 0.05 or body == null or body.freeze or car.get("_remote") == true or _heli() or float(car.get("throttle_input")) < 0.05 or car.get("engine_on") != true:
		return
	var way := -body.global_basis.z.normalized()
	var v := body.linear_velocity.dot(way)
	body.apply_central_force(way * body.mass * PUSH * clampf(fire, 0.0, 1.0) * (1.0 - smoothstep(TOP * 0.55, TOP, v)))

func _quiet() -> void:
	spool = 0.0
	fire = 0.0
	if _jet:
		_jet.visible = false
		_glow.visible = false
	if _haze:
		_haze.visible = false
	for p: AudioStreamPlayer3D in [_whine, _roar]:
		if p:
			p.stop()

# ---------- hot gas, in something that flies ----------

# What comes out of the pipe there is no fire, only hot air that makes everything behind it swim, with a trace of soot in it.
const REACH := 3.6           # metres of it at full power
const HAZE := """shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D seen : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D deep : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D puffs : repeat_enable, filter_linear_mipmap;
uniform float much = 0.0;
uniform float run = 0.0;
varying float along;
varying vec3 at;
float far_at(vec2 uv, mat4 inv) {
	float d = texture(deep, uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 p = inv * vec4(vec3(uv, d) * 2.0 - 1.0, 1.0);
#else
	vec4 p = inv * vec4(uv * 2.0 - 1.0, d, 1.0);
#endif
	return -p.z / p.w;
}
void vertex() {
	along = UV.y;
	at = VERTEX;
	VERTEX.xy *= 1.0 + 0.16 * along * sin(along * 9.0 - run * 7.0 + UV.x * 6.2832);
	VERTEX.y += along * along * 0.22;      // hot air goes up
}
void fragment() {
	vec2 p = vec2(at.x + at.y * 0.7, at.z * 0.55);
	vec2 n = vec2(texture(puffs, p * 0.9 + vec2(0.13, -run * 1.3)).r, texture(puffs, p * 1.1 + vec2(0.61, -run * 1.05)).r) - 0.5;
	vec2 m = vec2(texture(puffs, p * 2.7 + vec2(0.37, -run * 2.6)).r, texture(puffs, p * 2.3 + vec2(0.83, -run * 2.2)).r) - 0.5;
	float side = smoothstep(0.04, 0.75, abs(dot(normalize(NORMAL), normalize(VIEW))));
	float fade = side * smoothstep(0.0, 0.05, along) * pow(1.0 - along, 1.25) * much;
	float near = clamp(3.0 / max(-VERTEX.z, 0.5), 0.10, 1.6);
	vec2 uv = SCREEN_UV + (n * 0.055 + m * 0.030) * fade * near;
	if (far_at(uv, INV_PROJECTION_MATRIX) < -VERTEX.z) {
		uv = SCREEN_UV;            // never anything that's in front of it
	}
	vec3 c = textureLod(seen, uv, 0.0).rgb;
	float soot = clamp(0.5 + n.x * 1.4 + m.y * 0.8, 0.0, 1.0);
	float grey = dot(c, vec3(0.3, 0.55, 0.15));
	c = mix(c, vec3(grey) * vec3(0.98, 0.93, 0.86), 0.52 * soot * fade);
	ALBEDO = c * (1.0 - 0.30 * soot * fade);
	ALPHA = clamp(fade * 3.0, 0.0, 1.0);
}
"""
static var _plume: ArrayMesh
static var _puffs: ImageTexture
var _haze: MeshInstance3D
var _run := 0.0

func _shimmer(dt: float, far: bool) -> void:
	var much := clampf(smoothstep(0.06, 0.9, spool) * 0.75 + fire * 0.7, 0.0, 1.0)
	if _haze == null:
		if much < 0.03 or far:
			return
		_haze = MeshInstance3D.new()
		_haze.name = "HotGas"
		_haze.mesh = _trail()
		_haze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_haze.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_haze.set_meta(&"tld_no_wear", true)
		var sh := Shader.new()
		sh.code = HAZE
		var m := ShaderMaterial.new()
		m.shader = sh
		m.render_priority = -20           # before the rotor, glass and smoke, or it would wipe them out
		if _puffs == null:
			var n := FastNoiseLite.new()
			n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			n.seed = 5
			n.frequency = 0.03
			n.fractal_octaves = 3
			var img := n.get_seamless_image(128, 128)
			img.generate_mipmaps()
			_puffs = ImageTexture.create_from_image(img)
		m.set_shader_parameter(&"puffs", _puffs)
		_haze.material_override = m
		add_child(_haze)
	_haze.visible = much > 0.03 and not far
	if not _haze.visible:
		return
	_run = fmod(_run + dt * lerpf(0.5, 1.5, much), 1000.0)
	var k := _look.global_basis.get_scale().x
	_haze.global_transform = Transform3D(_look.global_basis.orthonormalized() * Basis.from_scale(Vector3(k, k, lerpf(0.45, 1.0, much) * REACH)), _out_of())
	var mat := _haze.material_override as ShaderMaterial
	mat.set_shader_parameter(&"much", much)
	mat.set_shader_parameter(&"run", _run)

# Narrow at the pipe and wider further on. One long, it's stretched to what it needs.
static func _trail() -> ArrayMesh:
	if _plume == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rows := 14
		var round_ := 24
		for i in rows + 1:
			var t := float(i) / rows
			var wide := lerpf(0.105, 0.46, pow(t, 0.8))
			for j in round_ + 1:
				var a := TAU * j / round_
				st.set_uv(Vector2(float(j) / round_, t))
				st.set_normal(Vector3(cos(a), sin(a), 0.0))
				st.add_vertex(Vector3(cos(a) * wide, sin(a) * wide, t))
		for i in rows:
			for j in round_:
				var q := i * (round_ + 1) + j
				for x: int in [q, q + 1, q + round_ + 1, q + 1, q + round_ + 2, q + round_ + 1]:
					st.add_index(x)
		_plume = st.commit()
		_plume.custom_aabb = AABB(Vector3(-0.9, -0.9, -0.1), Vector3(1.8, 2.0, 1.2))
	return _plume

# The end of the pipe. In the helicopter that's a long one.
func _out_of() -> Vector3:
	return _look.global_transform * (Vector3(0, 0.01, 0.98) if _heli() and car.has_method("break_rotor") and "adrift" in car else Vector3(0, 0, 0.42))

# ---------- fire ----------

func _burn(far: bool) -> void:
	if _jet == null:
		if fire < 0.05:
			return
		_jet = MeshInstance3D.new()
		_jet.mesh = _cone()
		_jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_jet.visibility_range_end = 400.0
		_jet.set_meta(&"tld_no_wear", true)
		add_child(_jet)
		_glow = OmniLight3D.new()
		_glow.light_color = Color(1.0, 0.55, 0.22)
		_glow.omni_range = 5.0
		add_child(_glow)
	_jet.visible = fire > 0.05
	_glow.visible = fire > 0.12 and not far
	if not _jet.visible:
		return
	var at := _out_of()
	var b := _look.global_basis.orthonormalized()
	var k := _look.global_basis.get_scale().x
	var wave := 1.0 + 0.13 * sin(Time.get_ticks_msec() * 0.071) + 0.08 * sin(Time.get_ticks_msec() * 0.043)
	_jet.global_transform = Transform3D(b * Basis.from_scale(Vector3(k, k, k * (0.35 + 1.5 * fire) * wave)), at)
	_glow.global_position = at + b.z * 0.6
	_glow.light_energy = 1.8 * fire * wave

static func _cone() -> ArrayMesh:
	if _flame == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for part: Array in [[0.112, 1.0, Color(1.0, 0.42, 0.10), 0.55], [0.062, 0.62, Color(0.55, 0.62, 1.0), 0.8]]:
			var rings := [[1.0, 0.0, 0.7], [1.06, 0.18, 1.0], [0.72, 0.55, 0.6], [0.06, 1.0, 0.0]]
			for i in rings.size() - 1:
				for s in 12:
					for q: Array in [[i, s], [i + 1, s], [i + 1, s + 1], [i, s], [i + 1, s + 1], [i, s + 1]]:
						var r: Array = rings[q[0]]
						var a: float = TAU * q[1] / 12.0
						st.set_color(Color(part[2], part[3] * r[2]))
						st.add_vertex(Vector3(cos(a) * part[0] * r[0], sin(a) * part[0] * r[0], part[1] * r[1]))
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.vertex_color_use_as_albedo = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		st.set_material(m)
		_flame = st.commit()
	return _flame

# ---------- sound ----------

static func _file(n: String) -> AudioStream:
	if not _files.has(n):
		var s: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_file(SOUNDS + n) if FileAccess.file_exists(SOUNDS + n) else null
		if s:
			s.loop = true
		_files[n] = s
	return _files[n]

func _sing(_dt: float, on: bool) -> void:
	# The V8 the game thinks it is keeps quiet.
	if _theirs and is_instance_valid(_theirs):
		for n: String in ["_idle", "_rev", "_layer", "_starter"]:
			var p: Variant = _theirs.get(n)
			if is_instance_valid(p) and p is AudioStreamPlayer3D:
				p.volume_db = -80.0
	if _whine == null:
		_whine = _voice(_file("whine.ogg"), 9.0, 320.0)
		_roar = _voice(_file("roar.ogg"), 12.0, 700.0)
	var at := _look.global_position
	_loud(_whine, at, linear_to_db(maxf(smoothstep(0.02, 0.5, spool), 0.0001)) - 9.0 - 3.0 * fire, 0.45 + 0.75 * spool)
	_loud(_roar, at, linear_to_db(maxf(smoothstep(0.15, 1.0, spool) * 0.75 + fire * 0.9, 0.0001)) - 2.0, 0.60 + 0.50 * spool)
	if not on and spool < 0.02:
		_whine.stop()
		_roar.stop()

func _voice(s: AudioStream, near: float, far: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.unit_size = near
	p.max_distance = far
	p.attenuation_filter_cutoff_hz = 20500.0
	p.max_db = 4.0
	p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	add_child(p)
	return p

func _loud(p: AudioStreamPlayer3D, at: Vector3, db: float, pitch: float) -> void:
	if p.stream == null:
		return
	p.global_position = at
	p.volume_db = clampf(db, -60.0, 5.0)
	p.pitch_scale = clampf(pitch, 0.1, 3.0)
	if not p.playing and spool > 0.02:
		p.play(randf() * maxf(p.stream.get_length() - 0.1, 0.0))
