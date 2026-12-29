extends Node
# Makes the costly parts of drawing cheaper where it's hard to see. It never changes your video settings: it only lowers what
# they ask for while it's on, and puts everything back when it's off.

const PAGE := "FPS boost"
const Check := preload("check.gd")

# What each level allows. The first is Balanced, the second is Most FPS.
const SHADOW_FAR := [110.0, 75.0]
const LOD := [1.6, 3.0]
const SMALL := [300.0, 150.0]      # a part disappears this many times its own size away; at 300 it's about 3 pixels
const SMALL_MOST := 0.6            # metres; bigger things are left alone

# These stay as they are in a mirror's own copy of the world's look.
const NOT_IN_MIRRORS := ["ssr_enabled", "ssao_enabled", "ssil_enabled", "volumetric_fog_enabled", "glow_enabled", "sdfgi_enabled"]

var glovebox: Node
var level := 1                     # 0 off, 1 balanced, 2 most
var on := { mirrors = true, effects = true, shadows = true, small = true }
var looks: Node                    # the game's own graphics script
var plain: Environment             # the world's look without the costly effects, for mirrors
var copied: PackedStringArray = []
var glass: Array = []
var waiting: Array = []            # new meshes, looked at a few at a time
var trimmed := {}                  # mesh instance id -> the range we gave it
var _t := 0.0
var _again := false

func _ready() -> void:
	glovebox.add_choice("fps/level", "FPS boost", "Balanced is made to look the same. Most FPS also turns off reflections and sun shafts.", ["Off", "Balanced", "Most FPS"], 1, func(v: int) -> void: _pick("level", v), PAGE)
	for e: Array in [["mirrors", "Cheaper mirrors", "Mirrors skip reflections, fog and shading effects. You can't tell at that size."],
			["effects", "Cheaper effects", "Reflections, sun shafts and shading in corners are worked out more roughly."],
			["shadows", "Shorter shadows", "Shadows stop a little sooner in the distance."],
			["small", "Skip tiny far parts", "Bolts, handles and other small parts aren't drawn once they're only a few pixels big."]]:
		glovebox.add_switch("fps/" + e[0], e[1], e[2], true, func(v: bool) -> void: _pick(e[0], v), PAGE)
	var check := Check.new()
	check.name = "Check"
	check.boost = self
	add_child(check)
	glovebox.add_tool("Check my FPS", check.start, "Finds out what costs the most on your PC. Stand still. It takes about a minute, and the picture flickers.")
	glovebox.add_switch("fps/log", "Write FPS to the log", "Once a minute, for finding out what's slow.", true, func(v: bool) -> void: check.logging = v, PAGE)
	get_tree().node_added.connect(_added)
	var st := get_node_or_null(^"/root/Settings")
	if st:
		st.connect(&"changed", func(key: String, _v: Variant) -> void:
			if key.begins_with("video/"):
				later())

func _pick(what: String, v: Variant) -> void:
	if what == "level":
		level = v
	else:
		on[what] = v
	later()

func doing(what: String) -> bool:
	return level > 0 and bool(on[what])

# The game sets its own values first. Ours go on top.
func later() -> void:
	if not _again:
		_again = true
		_apply.call_deferred()

func _added(n: Node) -> void:
	if n is MeshInstance3D:
		waiting.append(n)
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
		var i := clampi(level - 1, 0, 1)
		var e := doing("effects")
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW if e else RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50.0, 300.0)
		RenderingServer.environment_set_volumetric_fog_volume_size(48 if e else 64, 48 if e else 64)
		RenderingServer.environment_set_ssr_half_size(true)
		if env and e:
			env.ssr_max_steps = mini(env.ssr_max_steps, 24)
			if level == 2:
				env.ssr_enabled = false
				env.volumetric_fog_enabled = false
		if sun and doing("shadows"):
			_shorten(sun, SHADOW_FAR[i])
		if level > 0:
			get_viewport().mesh_lod_threshold = maxf(get_viewport().mesh_lod_threshold, LOD[i])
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
		waiting = waiting.slice(n)
	_t -= dt
	if _t <= 0.0:
		_t = 0.5
		_mirrors(0.5)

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
	var far := maxf(size * float(SMALL[clampi(level - 1, 0, 1)]), 10.0)
	mi.visibility_range_end = far
	mi.visibility_range_end_margin = far * 0.08
	trimmed[mi.get_instance_id()] = far

func _retrim() -> void:
	var was := trimmed.keys()
	for id: int in was:
		var mi := instance_from_id(id) as MeshInstance3D
		if mi and is_equal_approx(mi.visibility_range_end, trimmed[id]):   # the game hasn't changed it since
			mi.visibility_range_end = 0.0
			mi.visibility_range_end_margin = 0.0
			waiting.append(mi)
	trimmed.clear()
	if doing("small") and was.is_empty() and get_tree().current_scene:
		waiting.append_array(get_tree().current_scene.find_children("*", "MeshInstance3D", true, false))
