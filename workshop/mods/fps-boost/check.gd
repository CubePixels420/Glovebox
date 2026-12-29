extends Node
# Measures what the game spends its time on. "Check my FPS" switches one thing off at a time and sees how much faster that is.

const SETTLE := 8          # frames to wait after a change
const FRAMES := 14         # frames to measure

var boost: Node
var logging := true
var busy := false
var _t := 40.0
var _n := 0
var _sum := {}

func _ready() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)

func _now() -> Dictionary:
	var vp := get_viewport().get_viewport_rid()
	var glass := 0.0
	for g: Variant in boost.get("glass"):
		if is_instance_valid(g) and g.get("_vp") is SubViewport:
			var r: RID = (g.get("_vp") as SubViewport).get_viewport_rid()
			RenderingServer.viewport_set_measure_render_time(r, true)
			if g.call("is_rendering"):
				glass += RenderingServer.viewport_get_measured_render_time_gpu(r) + RenderingServer.viewport_get_measured_render_time_cpu(r)
	return { frame = 1000.0 * get_process_delta_time(), gpu = RenderingServer.viewport_get_measured_render_time_gpu(vp), draw = RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(),
			scripts = 1000.0 * Performance.get_monitor(Performance.TIME_PROCESS), physics = 1000.0 * Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS), mirrors = glass,
			calls = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), objects = Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME) }

static func _line(d: Dictionary) -> String:
	return "%.1f ms a frame (%.0f FPS): graphics card %.1f, sending work to it %.1f, scripts %.1f, physics %.1f, mirrors %.1f, %d draw calls, %d objects" % [d.frame, 1000.0 / maxf(d.frame, 0.01), d.gpu, d.draw, d.scripts, d.physics, d.mirrors, d.calls, d.objects]

# ---------- once a minute ----------

func _process(dt: float) -> void:
	if not logging or busy or get_tree().current_scene == null:
		return
	var d := _now()
	for k: String in d:
		_sum[k] = float(_sum.get(k, 0.0)) + float(d[k])
	_n += 1
	_t -= dt
	if _t <= 0.0:
		_t = 60.0
		for k: String in _sum:
			_sum[k] /= _n
		boost.glovebox.say("FPS, boost %s: %s. %s, %s, %s, %.0f MB of video memory" % [["off", "balanced", "most", "custom"][boost.level], _line(_sum), get_viewport().get_visible_rect().size, RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_method(), Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
		boost.glovebox.say("  " + str(boost.rest.words()))
		_sum = {}
		_n = 0

# ---------- the check ----------

func _measure() -> Dictionary:
	for i in SETTLE:
		await get_tree().process_frame
	var sum := {}
	for i in FRAMES:
		await get_tree().process_frame
		var d := _now()
		for k: String in d:
			sum[k] = float(sum.get(k, 0.0)) + float(d[k]) / FRAMES
	return sum

func start() -> void:
	if busy or get_tree().current_scene == null:
		return
	busy = true
	get_node(^"/root/Menu").call("close")
	get_node(^"/root/Core").call("toast", "Checking. Stand still for about a minute.")
	await get_tree().create_timer(1.0).timeout
	var vs := DisplayServer.window_get_vsync_mode()
	var cap := Engine.max_fps
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var base := await _measure()
	boost.glovebox.say("--- FPS check, boost %s ---" % ["off", "balanced", "most", "custom"][boost.level])
	boost.glovebox.say("Everything on: " + _line(base))
	var found := []
	for s: Array in _steps():
		(s[1] as Callable).call()
		var d := await _measure()
		(s[2] as Callable).call()
		var again := await _measure()
		var with := (float(base.frame) + float(again.frame)) * 0.5
		base = again
		found.append([with - float(d.frame), "%s: %.2f ms (graphics card %.2f, scripts %.2f, %d draw calls)" % [s[0], with - float(d.frame), float(again.gpu) - float(d.gpu), float(again.scripts) - float(d.scripts), float(again.calls) - float(d.calls)], s[0]])
	DisplayServer.window_set_vsync_mode(vs)
	Engine.max_fps = cap
	boost.later()
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for f: Array in found.slice(0, 25):
		boost.glovebox.say("  " + f[1])
	boost.glovebox.say("--- end ---")
	busy = false
	var top := found.slice(0, 3).filter(func(f: Array) -> bool: return f[0] > 0.1).map(func(f: Array) -> String: return "%s %.1f ms" % [f[2], f[0]])
	get_node(^"/root/Core").call("toast", "Costs the most: " + ", ".join(top) if not top.is_empty() else "Nothing stands out.")

# [name, switch it off, put it back]
func _steps() -> Array:
	var out := []
	var looks: Node = boost.get("looks")
	if is_instance_valid(looks):
		var env: Environment = looks.get("env")
		var sun: DirectionalLight3D = looks.get("sun")
		for e: Array in [["Reflections", "ssr_enabled"], ["Sun shafts and fog", "volumetric_fog_enabled"], ["Corner shading", "ssao_enabled"], ["Glow", "glow_enabled"]]:
			if env and env.get(e[1]):
				out.append([e[0], func() -> void: env.set(e[1], false), func() -> void: env.set(e[1], true)])
		if sun and sun.shadow_enabled:
			out.append(["Sun shadows", func() -> void: sun.shadow_enabled = false, func() -> void: sun.shadow_enabled = true])
	var mirrors: Array = (boost.get("glass") as Array).filter(func(g: Variant) -> bool: return is_instance_valid(g) and g.visible)
	if not mirrors.is_empty():
		out.append(["Mirrors", func() -> void: _show(mirrors, false), func() -> void: _show(mirrors, true)])
	var vp := get_viewport()
	if vp.msaa_3d != Viewport.MSAA_DISABLED:
		var was := vp.msaa_3d
		out.append(["Anti-aliasing", func() -> void: vp.msaa_3d = Viewport.MSAA_DISABLED, func() -> void: vp.msaa_3d = was])
	# Each big piece of the world: first what it costs to draw, then what its scripts cost.
	for c in get_tree().current_scene.get_children():
		if c.is_in_group(&"player") or c.is_in_group(&"net_players") or c is Camera3D or c is Light3D or c is WorldEnvironment:
			continue
		if c is Node3D and c.visible and (c is GeometryInstance3D or not c.find_children("*", "GeometryInstance3D", true, false).is_empty()):
			out.append(["Drawing " + str(c.name), func() -> void: _show([c], false), func() -> void: _show([c], true)])
		var run := ([c] + c.find_children("*", "", true, false)).filter(func(n: Node) -> bool: return n.is_processing())
		if not run.is_empty():
			out.append(["Scripts in " + str(c.name), func() -> void: _run(run, false), func() -> void: _run(run, true)])
	return out

static func _show(list: Array, on: bool) -> void:
	for n: Variant in list:
		if is_instance_valid(n):
			n.visible = on

static func _run(list: Array, on: bool) -> void:
	for n: Variant in list:
		if is_instance_valid(n):
			(n as Node).set_process(on)
