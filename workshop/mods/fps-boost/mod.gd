extends Node
# Makes the costly parts of drawing cheaper where it's hard to see. It never changes your video settings: it only lowers what
# they ask for while it's on, and puts everything back when it's off.

const PAGE := "FPS boost"
const Check := preload("check.gd")
const Rest := preload("rest.gd")

# What the presets set the sliders to.
const PRESETS := {
	1: { car_shadows = 1, shadow_far = 110.0, far_car = 25.0, fx = 1, mirrors = true, tiny = 3.0, detail = 1.6 },
	2: { car_shadows = 1, shadow_far = 75.0, far_car = 15.0, fx = 2, mirrors = true, tiny = 6.0, detail = 3.0 } }
const CUSTOM := 3
const SMALL_MOST := 0.6            # metres; bigger things never disappear
const SHADOW_FULL := 250.0         # the top of the slider: as far as the game wants

# The biggest cost: a car is 150 to 220 separate pieces, and the game draws nearly all of them again for each ring of sun
# shadow, about 500 more drawings for every car in view. Bolts and handles don't make a shadow anyone sees, and from far
# away only the big panels do.
const NO_SHADOW := 0.35            # metres; smaller car parts cast none

# These stay as they are in a mirror's own copy of the world's look.
const NOT_IN_MIRRORS := ["ssr_enabled", "ssao_enabled", "ssil_enabled", "volumetric_fog_enabled", "glow_enabled", "sdfgi_enabled"]

var glovebox: Node
var rest: Node                     # puts things to sleep that nobody is near
var level := 1                     # 0 off, 1 balanced, 2 most, 3 your own
var set_to := { car_shadows = 1, shadow_far = 110.0, far_car = 25.0, fx = 1, mirrors = true, tiny = 3.0, detail = 1.6 }
var _filling := true               # the sliders are being set by a preset, not by you
var looks: Node                    # the game's own graphics script
var plain: Environment             # the world's look without the costly effects, for mirrors
var copied: PackedStringArray = []
var glass: Array = []
var waiting: Array = []            # new meshes, looked at a few at a time
var glows: Array = []              # new smoke, sparks, lamps and stains, looked at once they've been set up
var dimmed := {}                   # their id -> true: we decided how far you see them
var trimmed := {}                  # mesh instance id -> the range we gave it
var shaded := {}                   # mesh instance id -> how it cast its shadow before
var unseen := {}                   # mesh instance id -> its layers; shapes that are only there to cast a shadow
var cars := {}                     # car id -> { far, big: the ids of its biggest pieces }
var _t := 0.0
var _again := false

func _ready() -> void:
	glovebox.add_choice("fps/level", "FPS boost", "Balanced is made to look the same. Most FPS also turns off reflections and sun shafts. Change anything below and it becomes Custom.", ["Off", "Balanced", "Most FPS", "Custom"], 1, _level, PAGE)
	glovebox.add_choice("fps/car_shadows", "Car shadows", "Full: the game's own. Simple: small parts and far cars cast less. Off: cars cast no shadow at all, which is the fastest.", ["Full", "Simple", "Off"], 1, func(v: int) -> void: _pick("car_shadows", v), PAGE)
	_slider("far_car", "Simple car shadows from", "In metres. Cars farther away than this only cast the shadow of their biggest panels. Needs Car shadows on Simple.", 5.0, 100.0, 5.0)
	_slider("shadow_far", "Shadow distance", "In metres. Nothing casts a shadow beyond this. All the way up is the game's own distance.", 20.0, SHADOW_FULL, 5.0)
	glovebox.add_choice("fps/fx", "Effects", "Reflections, sun shafts and shading in corners. Cheaper works them out more roughly. Off turns reflections and sun shafts off.", ["Full", "Cheaper", "Off"], 1, func(v: int) -> void: _pick("fx", v), PAGE)
	glovebox.add_switch("fps/mirrors", "Cheaper mirrors", "Mirrors skip reflections, fog and shading effects. You can't tell at that size.", true, func(v: bool) -> void: _pick("mirrors", v), PAGE)
	_slider("tiny", "Skip tiny far parts", "In pixels. Bolts, handles and other small parts aren't drawn once they look smaller than this, and smoke, sparks, stains and lamps go out far away. 0 draws them all.", 0.0, 12.0, 0.5)
	_slider("detail", "Simpler far models", "Higher uses simpler shapes for things far away. 1 is the game's own.", 1.0, 8.0, 0.2)
	_filling = false
	_level(level)
	rest = Rest.new()
	rest.name = "Rest"
	add_child(rest)
	glovebox.add_switch("fps/rest", "Rest things far away", "Cars and items more than 250 metres from everybody are put to sleep when they keep moving about for no reason. They wake up when you come back.", true, func(v: bool) -> void: rest.on = v, PAGE)
	var check := Check.new()
	check.name = "Check"
	check.boost = self
	add_child(check)
	glovebox.add_tool("Check my FPS", check.start, "Finds out what costs the most on your PC. Stand still. It takes about a minute, and the picture flickers.")
	glovebox.add_switch("fps/log", "Write FPS to the log", "Once a minute, for finding out what's slow.", true, func(v: bool) -> void: check.logging = v, PAGE)
	glovebox.add_switch("fps/monitor", "Performance monitor on Shift + P", "The game's own green numbers at the top right, in developer mode. Off: running and peeing at the same time doesn't bring them up.", false, func(v: bool) -> void:
		_wanted = v
		_monitor(), PAGE)
	get_tree().node_added.connect(_added)
	var st := get_node_or_null(^"/root/Settings")
	if st:
		st.connect(&"changed", func(key: String, _v: Variant) -> void:
			if key.begins_with("video/"):
				later())

# ---------- the game's performance monitor ----------

const MONITOR := "res://addons/tld_items/tld_perf.gd"
var _wanted := false
var _numbers: Node

# It only loses its key. What it writes to the log stays.
func _monitor() -> void:
	if is_instance_valid(_numbers):
		_numbers.set_process_input(_wanted)
		if not _wanted and _numbers.has_method("_stop"):
			_numbers.call("_stop")

func _slider(key: String, label: String, about: String, low: float, high: float, step: float) -> void:
	if glovebox.has_method("add_slider"):
		glovebox.add_slider("fps/" + key, label, about, low, high, step, set_to[key], func(v: float) -> void: _pick(key, v), PAGE)

func _pick(what: String, v: Variant) -> void:
	var same: bool = is_equal_approx(v, set_to[what]) if v is float else v == set_to[what]
	set_to[what] = v
	if not _filling and not same and level != CUSTOM:
		_store("level", CUSTOM)
	later()

func _level(v: int) -> void:
	level = v
	if PRESETS.has(v) and not _filling:
		_filling = true
		for k: String in PRESETS[v]:
			set_to[k] = PRESETS[v][k]
			_store(k, PRESETS[v][k])
		_filling = false
	later()

func _store(key: String, v: Variant) -> void:
	var st := get_node_or_null(^"/root/Settings")
	if st:
		st.call("set_value", "glovebox/fps/" + key, v)

func doing(what: String) -> bool:
	if level == 0:
		return false
	match what:
		"shadows":
			return int(set_to.car_shadows) > 0
		"effects":
			return int(set_to.fx) > 0
		"small":
			return float(set_to.tiny) > 0.0
	return bool(set_to[what])

func none() -> bool:
	return level > 0 and int(set_to.car_shadows) == 2

# The game sets its own values first. Ours go on top.
func later() -> void:
	if not _again:
		_again = true
		_apply.call_deferred()

func _added(n: Node) -> void:
	if n is MeshInstance3D:
		waiting.append(n)
	elif n is GPUParticles3D or n is CPUParticles3D or n is OmniLight3D or n is SpotLight3D or n is Decal:
		glows.append(n)
	elif n.has_method("_apply_all") and "env" in n and "sun" in n:
		looks = n
		n.ready.connect(later, CONNECT_ONE_SHOT)
	elif n.has_method("set_angles") and "_cam" in n and "_vp" in n:
		n.ready.connect(func() -> void: glass.append(n), CONNECT_ONE_SHOT)

func _apply() -> void:
	_again = false
	if is_instance_valid(looks) and looks.is_node_ready():
		looks.call("_apply_all")
		var env: Environment = looks.get("env")
		var sun: DirectionalLight3D = looks.get("sun")
		var e := doing("effects")
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW if e else RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50.0, 300.0)
		RenderingServer.environment_set_volumetric_fog_volume_size(48 if e else 64, 48 if e else 64)
		RenderingServer.environment_set_ssr_half_size(true)
		if env and e:
			env.ssr_max_steps = mini(env.ssr_max_steps, 24)
			if int(set_to.fx) == 2:
				env.ssr_enabled = false
				env.volumetric_fog_enabled = false
		if sun and level > 0 and float(set_to.shadow_far) < SHADOW_FULL:
			_shorten(sun, set_to.shadow_far)
		if level > 0:
			get_viewport().mesh_lod_threshold = maxf(get_viewport().mesh_lod_threshold, set_to.detail)
	_mirrors(0.0)
	_retrim()

# Keeps the near cascades exactly as sharp as they were.
static func _shorten(sun: DirectionalLight3D, far: float) -> void:
	var was := sun.directional_shadow_max_distance
	if was <= far:
		return
	var k := was / far
	sun.directional_shadow_split_1 = minf(sun.directional_shadow_split_1 * k, 0.5)
	sun.directional_shadow_split_2 = minf(sun.directional_shadow_split_2 * k, 0.7)
	sun.directional_shadow_split_3 = minf(maxf(sun.directional_shadow_split_3, 0.8), 0.9)
	sun.directional_shadow_max_distance = far

func _process(dt: float) -> void:
	if not waiting.is_empty():
		var n := mini(waiting.size(), 150)
		for i in n:
			_trim(waiting[i])
			_shade(waiting[i])
		waiting = waiting.slice(n)
	_t -= dt
	if _t <= 0.0:
		_t = 0.5
		if not is_instance_valid(_numbers) and get_tree().current_scene:
			for n in get_tree().current_scene.get_children():
				if n.get_script() and (n.get_script() as Script).resource_path == MONITOR:
					_numbers = n
					_monitor()
		var list := glows
		glows = []
		for n: Variant in list:
			_dim(n)
		_mirrors(0.5)
		_far_cars()

# ---------- mirrors ----------

func _mirrors(_dt: float) -> void:
	glass = glass.filter(func(g: Variant) -> bool: return is_instance_valid(g))
	var env: Environment = looks.get("env") if is_instance_valid(looks) else null
	var use := doing("mirrors") and env != null
	if use and not glass.is_empty():
		if plain == null:
			plain = Environment.new()
			for p: Dictionary in env.get_property_list():
				if int(p.usage) & PROPERTY_USAGE_STORAGE and not str(p.name) in NOT_IN_MIRRORS and not str(p.name).begins_with("resource") and p.name != "script":
					copied.append(p.name)
		# The day goes on, so the copy has to follow the world's colours.
		for p in copied:
			var v: Variant = env.get(p)
			if plain.get(p) != v:
				plain.set(p, v)
	for g: Node in glass:
		for c: String in ["_cam", "_cam2", "_cam3"]:
			var cam: Variant = g.get(c)
			if cam is Camera3D:
				(cam as Camera3D).environment = plain if use else null
		for v: String in ["_vp", "_vp2", "_vp3"]:
			var vp: Variant = g.get(v)
			if vp is SubViewport:
				(vp as SubViewport).mesh_lod_threshold = 4.0 if use else 1.0

# ---------- small parts ----------

func _trim(m: Variant) -> void:
	if not is_instance_valid(m) or not doing("small"):
		return
	var mi := m as MeshInstance3D
	if not mi.is_inside_tree() or mi.mesh == null or mi.skin != null or mi.visibility_range_end > 0.0 or mi.get_viewport() != get_viewport():
		return
	var size := (mi.global_transform.basis.get_scale() * mi.get_aabb().size).length()
	if size <= 0.001 or size > SMALL_MOST:
		return
	var far := maxf(size * 900.0 / maxf(set_to.tiny, 0.1), 10.0)
	mi.visibility_range_end = far
	mi.visibility_range_end_margin = far * 0.08
	trimmed[mi.get_instance_id()] = far

# ---------- effects far away ----------

# Smoke, sparks, stains and small lamps go on working at any distance, even when they're less than a pixel. The game sets a distance
# for some of them itself, and those are left alone. What's big or bright is seen from further off.
func _dim(n: Variant) -> void:
	if not is_instance_valid(n) or not n.is_inside_tree() or not doing("small") or n.get_viewport() != get_viewport():
		return
	var k := 1.0 if float(set_to.tiny) < 5.0 else 0.6
	if n is Light3D:
		var l := n as Light3D
		if l.distance_fade_enabled:
			return
		var reach: float = (l as OmniLight3D).omni_range if l is OmniLight3D else (l as SpotLight3D).spot_range
		l.distance_fade_begin = clampf(reach * 9.0, 70.0, 450.0) * k
		l.distance_fade_length = l.distance_fade_begin * 0.25
		l.distance_fade_shadow = l.distance_fade_begin * 0.4
		l.distance_fade_enabled = true
	elif n is Decal:
		var d := n as Decal
		if d.distance_fade_enabled:
			return
		d.distance_fade_begin = clampf(d.size.length() * 45.0, 25.0, 160.0) * k
		d.distance_fade_length = d.distance_fade_begin * 0.2
		d.distance_fade_enabled = true
	else:
		var g := n as GeometryInstance3D
		if g.visibility_range_end > 0.0 or _on_the_camera(g):
			return
		var size := maxf(g.get_aabb().size.length(), (g as GPUParticles3D).visibility_aabb.size.length() if g is GPUParticles3D else 0.0)
		if size > 30.0:
			return                   # rain, sandstorms, a column of smoke
		g.visibility_range_end = clampf(size * 40.0, 90.0, 400.0) * k
		g.visibility_range_end_margin = g.visibility_range_end * 0.1
	dimmed[(n as Node).get_instance_id()] = true

static func _on_the_camera(n: Node) -> bool:
	for i in 6:
		n = n.get_parent()
		if n == null:
			return false
		if n is Camera3D or n.is_in_group(&"player"):
			return true
	return false

func _undim() -> void:
	for id: int in dimmed:
		var n := instance_from_id(id)
		if n is Light3D or n is Decal:
			n.set("distance_fade_enabled", false)
		elif n is GeometryInstance3D:
			n.set("visibility_range_end", 0.0)
			n.set("visibility_range_end_margin", 0.0)
	dimmed.clear()

# ---------- car shadows ----------

static func _car_of(n: Node) -> Node3D:
	for i in 9:
		n = n.get_parent()
		if n == null:
			return null
		if n is RigidBody3D:
			return n if n.is_in_group(&"vehicle") else null
	return null

static func _size(mi: MeshInstance3D) -> float:
	return (mi.global_transform.basis.get_scale() * mi.get_aabb().size).length()

func _no_shadow(mi: MeshInstance3D) -> void:
	if none() and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and mi.layers != 0:
		unseen[mi.get_instance_id()] = mi.layers       # it's only there for its shadow
		mi.layers = 0
	if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED:
		shaded[mi.get_instance_id()] = mi.cast_shadow
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _shadow_back(id: int) -> void:
	var mi := instance_from_id(id) as MeshInstance3D
	if mi and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		mi.cast_shadow = shaded[id]
	shaded.erase(id)

func _shade(m: Variant) -> void:
	if not is_instance_valid(m) or not doing("shadows"):
		return
	var mi := m as MeshInstance3D
	if mi.is_inside_tree() and mi.mesh and (none() or (mi.skin == null and _size(mi) < NO_SHADOW)) and _car_of(mi):
		_no_shadow(mi)

func _far_cars() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or not doing("shadows") or none():
		return
	for id: int in cars.keys():
		if not is_instance_id_valid(id):
			cars.erase(id)
	for car: Node3D in get_tree().get_nodes_in_group(&"vehicle"):
		if not car.is_inside_tree():
			continue
		var id := car.get_instance_id()
		var was: bool = cars.has(id)
		var d := car.global_position.distance_to(cam.global_position)
		var far := d > float(set_to.far_car) * (0.85 if was else 1.0)    # some slack, so it doesn't flicker at the edge
		if far == was:
			continue
		var pieces: Array = car.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.mesh != null and m.skin == null)
		if far:
			pieces.sort_custom(func(a: MeshInstance3D, b: MeshInstance3D) -> bool: return _size(a) > _size(b))
			for m: MeshInstance3D in pieces.slice(8 if float(set_to.far_car) < 20.0 else 14):
				_no_shadow(m)
			cars[id] = true
		else:
			for m: MeshInstance3D in pieces:
				if shaded.has(m.get_instance_id()) and _size(m) >= NO_SHADOW:
					_shadow_back(m.get_instance_id())
			cars.erase(id)

func _retrim() -> void:
	for id: int in shaded.keys():
		_shadow_back(id)
	for id: int in unseen:
		var u := instance_from_id(id) as MeshInstance3D
		if u and u.layers == 0:
			u.layers = unseen[id]
	unseen.clear()
	cars.clear()
	var was := trimmed.keys()
	for id: int in was:
		var mi := instance_from_id(id) as MeshInstance3D
		if mi and is_equal_approx(mi.visibility_range_end, trimmed[id]):   # the game hasn't changed it since
			mi.visibility_range_end = 0.0
			mi.visibility_range_end_margin = 0.0
	trimmed.clear()
	_undim()
	glows = []
	if level > 0 and get_tree().current_scene:
		for c: String in ["GPUParticles3D", "CPUParticles3D", "OmniLight3D", "SpotLight3D", "Decal"]:
			glows.append_array(get_tree().current_scene.find_children("*", c, true, false))
		waiting = []
		waiting.append_array(get_tree().current_scene.find_children("*", "MeshInstance3D", true, false))
