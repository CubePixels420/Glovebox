extends RefCounted
# Everything that's usually flat on your screen, floating in front of you: the game's menus, its texts and the needs. You point at a
# menu with either hand and pull the trigger. Holding X opens a board with every other key there is, those of the mods too.

const PANEL := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;
uniform sampler2D pic : source_color, filter_linear;
uniform float hole = 0.0;
uniform float much = 1.0;
uniform float game = 0.0;
void fragment() {
	vec4 c = texture(pic, UV);
	vec2 d = (UV - 0.5) * vec2(1.7778, 1.0);
	ALBEDO = c.rgb / max(c.a, 0.001);
	// While you play, solid black is a layer that belongs over a screen and not in front of your eyes.
	float black = step(0.97, c.a) * step(max(c.r, max(c.g, c.b)), 0.004) * game;
	ALPHA = c.a * much * step(hole, length(d)) * (1.0 - black);
}"""
const EDGE := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;
uniform float much = 0.0;
void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = much * smoothstep(0.16, 0.34, length(UV - 0.5));
}"""
const BOARD := Vector2i(1120, 760)
const NOT := ["move_", "look_", "scroll", "menu_prev", "menu_next", "menu_reset", "fullscreen", "screenshot", "xr_", "ui_", "camera_toggle", "second_view", "mouse_drive", "vehicle_steer", "vehicle_throttle", "vehicle_brake", "interact", "noclip", "zoom"]

var mod: Node
var wrist := false           # the game's texts on your left wrist
var edges := false
var board_on := false
var lost := 0.0              # how much the edges are dark now
var _vp: SubViewport         # a copy of what's on the screen, without a background
var _flat: MeshInstance3D
var _mat: ShaderMaterial
var _board: MeshInstance3D
var _board_vp: SubViewport
var _edge: MeshInstance3D
var _ray: MeshInstance3D
var _known := {}             # canvas: layer
var _t := 0.0
var _yaw := 0.0
var _set := false            # the menu stands still once it's open
var _stand := Transform3D()
var _at := [Vector2.INF, Vector2.INF]
var _down := [false, false]
var _who := 1
var _last := Vector2.INF
var _pressing: StringName
var _veils := {}             # things that cover the whole screen: they'd be a dark box in the room
var _passes := {}            # the same in the world: pictures laid over everything the camera sees
var _pass_t := 0.0
var _dot: MeshInstance3D     # the exact spot you point at
var _held := Vector2.INF     # pulling the trigger moves the hand a bit, so the spot stays where it was

func start() -> void:
	if _vp:
		return
	_vp = SubViewport.new()
	_vp.name = "Screen"
	_vp.transparent_bg = true
	_vp.disable_3d = true
	_vp.gui_disable_input = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	mod.add_child(_vp)
	_mat = _material(PANEL, 90)
	_mat.set_shader_parameter("pic", _vp.get_texture())
	_flat = _quad(_mat)
	_board_vp = SubViewport.new()
	_board_vp.name = "Board"
	_board_vp.size = BOARD
	_board_vp.transparent_bg = true
	_board_vp.disable_3d = true
	_board_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	mod.add_child(_board_vp)
	var bm := _material(PANEL, 95)
	bm.set_shader_parameter("pic", _board_vp.get_texture())
	_board = _quad(bm)
	(_board.mesh as QuadMesh).size = Vector2(1.12, 0.76)
	_board.visible = false
	_edge = _quad(_material(EDGE, 120))
	(_edge.mesh as QuadMesh).size = Vector2(1.2, 1.2)
	_edge.visible = false
	_ray = MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.0012
	c.bottom_radius = 0.0022
	c.height = 1.0
	c.radial_segments = 6
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1.0, 0.82, 0.35, 0.8)
	m.no_depth_test = true
	m.render_priority = 100
	c.material = m
	_ray.mesh = c
	_dress(_ray)
	_ray.visible = false
	_dot = MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.009
	s.height = 0.018
	s.radial_segments = 12
	s.rings = 6
	var dm := m.duplicate() as StandardMaterial3D
	dm.albedo_color = Color(1.0, 0.86, 0.45, 1.0)
	dm.render_priority = 101
	s.material = dm
	_dot.mesh = s
	_dress(_dot)
	_dot.visible = false
	_pass_t = 0.0

func stop() -> void:
	if _vp == null:
		return
	board(false)
	for n: Node in [_vp, _board_vp, _flat, _board, _edge, _ray, _dot]:
		n.queue_free()
	_vp = null
	for c: Variant in _veils:
		if is_instance_valid(c):
			_veil(c, false)
	_veils.clear()
	for q: Variant in _passes:
		if is_instance_valid(q):
			(q as VisualInstance3D).layers = _passes[q]
	_passes.clear()
	_known.clear()
	_down = [false, false]

static func _material(code: String, order: int) -> ShaderMaterial:
	var s := Shader.new()
	s.code = code
	var m := ShaderMaterial.new()
	m.shader = s
	m.render_priority = order
	return m

func _quad(m: Material) -> MeshInstance3D:
	var q := MeshInstance3D.new()
	q.mesh = QuadMesh.new()
	q.material_override = m
	_dress(q)
	return q

func _dress(q: MeshInstance3D) -> void:
	q.layers = Layers.R_MAIN_ONLY
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.top_level = true
	q.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	q.extra_cull_margin = 10.0
	mod.add_child(q)

# All the layers of the screen also get drawn into my copy of it. The picture of the headset itself stays out.
func _layers() -> void:
	var root: Window = mod.get_tree().root
	var size := root.size.max(Vector2i(64, 64))
	if _vp.size != size:
		_vp.size = size
	var to := _vp.get_viewport_rid()
	RenderingServer.viewport_set_global_canvas_transform(to, root.get_final_transform() * root.global_canvas_transform)
	var now := {}
	now[root.find_world_2d().canvas] = [0, 0, root.canvas_transform]
	for l: CanvasLayer in root.find_children("*", "CanvasLayer", true, false):
		if l.get_viewport() == root and l.visible and not l.has_meta(&"vr_mirror") and l.name != &"LensFlare":
			_cover(l, root.get_visible_rect().size * 0.8, 0)
			now[l.get_canvas()] = [l.layer, l.get_index(), l.get_final_transform()]
	for c: RID in _known.keys():
		if not now.has(c):
			RenderingServer.viewport_remove_canvas(to, c)
			_known.erase(c)
	for c: RID in now:
		var n: Array = now[c]
		if not _known.has(c):
			RenderingServer.viewport_attach_canvas(to, c)
		if _known.get(c) != n:
			RenderingServer.viewport_set_canvas_stacking(to, c, n[0], n[1])
			RenderingServer.viewport_set_canvas_transform(to, c, n[2])
			_known[c] = n

# Darkness behind a menu, brightness, sunglasses: made to lie over the whole screen. Here they'd hang in front of you as a black box.
func _cover(n: Node, big: Vector2, deep: int) -> void:
	for c in n.get_children():
		if not c is CanvasItem or not (c as CanvasItem).visible:
			continue
		if c is Control and (c as Control).size.x >= big.x and (c as Control).size.y >= big.y and not _veils.has(c):
			var m := (c as Control).material as ShaderMaterial
			if m and m.shader and m.shader.code.contains("screen_texture"):
				_veils[c] = 1
				_veil(c, true)
			elif c is ColorRect:
				_veils[c] = 0
				_veil(c, true)
		if deep < 2:
			_cover(c, big, deep + 1)

func _veil(c: CanvasItem, on: bool) -> void:
	if _veils[c] == 1:
		RenderingServer.canvas_item_set_visible(c.get_canvas_item(), c.visible and not on)
	else:
		RenderingServer.canvas_item_set_self_modulate(c.get_canvas_item(), Color(1, 1, 1, 0) if on else c.self_modulate)

# The game lays some effects over the finished picture: cloud shadows, heat haze, the view under water. They're made for one flat picture.
# In a headset they turn into a black box that stays in front of your eyes. The headset leaves out this layer, so that's where they go.
func _screens() -> void:
	for q: Variant in _passes.keys():
		if not is_instance_valid(q):
			_passes.erase(q)
	for m: MeshInstance3D in mod.get_tree().root.find_children("*", "MeshInstance3D", true, false):
		if m.mesh is QuadMesh and m.layers & Layers.R_MAIN_ONLY and (m.custom_aabb.size.x > 90.0 or m.extra_cull_margin > 1000.0) and not _passes.has(m):
			_passes[m] = m.layers
			m.layers = Layers.R_SCREEN_PASS

static func menu() -> bool:
	return not Core.mouse_should_be_captured()

# This hand points at something here, so its grip doesn't grab.
func wants(i: int) -> bool:
	return (menu() or board_on) and (_at[i] as Vector2).is_finite()

func update(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.25
		_layers()
	_pass_t -= dt
	if _pass_t <= 0.0:
		_pass_t = 3.0
		_screens()
	var head: Transform3D = mod.head()
	var m := menu()
	var aspect := float(_vp.size.x) / maxf(_vp.size.y, 1.0)
	var wide := 2.0 if m else 1.3
	_mat.set_shader_parameter("hole", 0.0 if m else 0.012)
	(_flat.mesh as QuadMesh).size = Vector2(wide, wide / aspect)
	var f: Transform3D = mod.frame()
	if m or board_on:
		if not _set:
			_set = true
			_stand = _ahead(f.affine_inverse() * head, 1.6 if m else 0.95)
		_flat.global_transform = f * _stand
	else:
		_set = false
		if wrist and mod.track.hands[0].on and mod.running():
			var g: Transform3D = mod.hands.grip(0)
			# On the back of the wrist, like a watch, to be read with the arm across.
			var up := -g.basis.x
			_flat.global_transform = Transform3D(Basis(g.basis.y, -g.basis.z, up).orthonormalized().scaled(Vector3.ONE * 0.30), g.origin + g.basis.y * 0.10 + up * 0.09)
		else:
			# It hangs in front of you and comes along slowly when you turn.
			var h := f.affine_inverse() * head
			var l: Vector2 = mod.body.look(h.basis)
			var off := wrapf(l.x - _yaw, -PI, PI)
			if absf(off) > 0.35:
				_yaw = wrapf(_yaw + (off - signf(off) * 0.35) * (1.0 - exp(-dt * 8.0)), -PI, PI)
			var b := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, clampf(l.y, -0.9, 0.9) * 0.75)
			_flat.global_transform = f * Transform3D(b, h.origin - b.z * 1.15)
	_mat.set_shader_parameter("much", 1.0 if m else 0.9)
	_mat.set_shader_parameter("game", 0.0 if m else 1.0)
	_board.visible = board_on
	if board_on:
		_board.global_transform = f * _stand
	_flat.visible = not (board_on and not m) and not (m and mod.track.sim)      # without a headset you use the menu on your screen, with the mouse
	_point(m)
	_edge.visible = edges and lost > 0.01
	if _edge.visible:
		(_edge.material_override as ShaderMaterial).set_shader_parameter("much", lost)
		_edge.global_transform = head * Transform3D(Basis(), Vector3(0, 0, -0.35))

func _ahead(h: Transform3D, far: float) -> Transform3D:
	var l: Vector2 = mod.body.look(h.basis)
	var b := Basis(Vector3.UP, l.x)
	return Transform3D(b * Basis(Vector3.RIGHT, -0.06), h.origin - b.z * far + Vector3.DOWN * 0.08)

# ---------- pointing at it ----------

func _point(m: bool) -> void:
	_ray.visible = false
	_dot.visible = false
	if m and mod.track.sim or not m and not board_on:
		if _down[_who]:
			_click(false, false)
			_down[_who] = false
		_at = [Vector2.INF, Vector2.INF]
		return
	var on_board := board_on and not m
	var quad := _board if on_board else _flat
	var size := (quad.mesh as QuadMesh).size
	for i in 2:
		_at[i] = Vector2.INF
		if not mod.track.hands[i].on:
			continue
		var a: Transform3D = mod.aim(i)
		var x := quad.global_transform.affine_inverse()
		var o := x * a.origin
		var d := x.basis * -a.basis.z
		if absf(d.z) < 0.001:
			continue
		var t := -o.z / d.z
		var p := o + d * t
		if t > 0.0 and absf(p.x) < size.x * 0.5 and absf(p.y) < size.y * 0.5:
			_at[i] = Vector2(p.x / size.x + 0.5, 0.5 - p.y / size.y)
	for i in 2:
		if mod.track.hands[i].trigger > 0.3 and (_at[i] as Vector2).is_finite() and not _down[_who]:
			_who = i
	if not (_at[_who] as Vector2).is_finite() and (_at[1 - _who] as Vector2).is_finite() and not _down[_who]:
		_who = 1 - _who
	var at: Vector2 = _at[_who]
	# From the moment you start pulling the trigger until you really move, it stays on what you aimed at.
	var part: float = mod.track.hands[_who].trigger
	if part < 0.12 or not at.is_finite():
		_held = Vector2.INF
	elif not _held.is_finite():
		_held = at
	elif _held.x > -1.0 and (at - _held).length() > 0.045:
		_held = Vector2(-2.0, -2.0)        # you're dragging something
	if _held.is_finite() and _held.x > -1.0:
		at = _held
		_at[_who] = at
	if at.is_finite():
		var a: Transform3D = mod.aim(_who)
		var hit := quad.global_transform * Vector3((at.x - 0.5) * size.x, (0.5 - at.y) * size.y, 0.0)
		var way := hit - a.origin
		_ray.visible = way.length() > 0.02
		_dot.visible = true
		_dot.global_position = hit
		if _ray.visible:
			var up := way.normalized()
			var side := up.cross(Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT).normalized()
			_ray.global_transform = Transform3D(Basis(side, way, side.cross(up)), a.origin + way * 0.5)
		var px := at * Vector2(BOARD if on_board else mod.get_tree().root.size)
		if px != _last:
			var e := InputEventMouseMotion.new()
			e.device = InputEvent.DEVICE_ID_MOUSE
			e.position = px
			e.global_position = px
			e.relative = px - _last if _last.is_finite() else Vector2.ZERO
			e.screen_relative = e.relative
			e.button_mask = MOUSE_BUTTON_MASK_LEFT if _down[_who] else 0
			_last = px
			if not on_board and mod.track.sim == null:
				Input.warp_mouse(px)          # parts of the game ask where the mouse is, and that has to be the same spot
			_send(e, on_board)
	var h: Object = mod.track.hands[_who]
	var pull: bool = float(h.get("trigger")) > (0.35 if _down[_who] else 0.6)
	if pull != _down[_who] and (at.is_finite() or not pull):
		_down[_who] = pull
		_click(pull, on_board)
		if pull:
			mod.track.buzz(_who, 0.3, 0.02)
	var s: Vector2 = h.get("stick")
	if absf(s.y) > 0.5 and at.is_finite() and Engine.get_process_frames() % 6 == 0:
		var w := InputEventMouseButton.new()
		w.device = InputEvent.DEVICE_ID_MOUSE
		w.button_index = MOUSE_BUTTON_WHEEL_UP if s.y > 0.0 else MOUSE_BUTTON_WHEEL_DOWN
		for on: bool in [true, false]:
			var e := w.duplicate() as InputEventMouseButton
			e.pressed = on
			e.factor = 1.0
			e.position = _last
			e.global_position = _last
			_send(e, on_board)

func _click(on: bool, to_board: bool) -> void:
	var e := InputEventMouseButton.new()
	e.device = InputEvent.DEVICE_ID_MOUSE
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = on
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if on else 0
	e.position = _last if _last.is_finite() else Vector2.ZERO
	e.global_position = e.position
	_send(e, to_board)

func _send(e: InputEvent, to_board: bool) -> void:
	if to_board:
		_board_vp.push_input(e, true)
	else:
		Input.parse_input_event(e)

# ---------- the board with all the keys ----------

func board(on: bool) -> void:
	if on == board_on:
		return
	board_on = on
	_set = false
	if _pressing != &"":
		mod.keys.lift(_pressing)
		_pressing = &""
	for c in _board_vp.get_children():
		c.queue_free()
	_board_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if not on:
		return
	var back := PanelContainer.new()
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var menu_node := mod.get_node_or_null(^"/root/Menu")
	if menu_node and menu_node.get("theme") is Theme:
		back.theme = menu_node.get("theme")
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.09, 0.08, 0.07, 0.94)
	box.set_corner_radius_all(14)
	box.set_content_margin_all(18)
	back.add_theme_stylebox_override("panel", box)
	_board_vp.add_child(back)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	back.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	var top := _row(list, "VR")
	_plain(top, "Center the view", func() -> void: mod.recenter())
	if mod.running() and mod.body.seated():
		_plain(top, "Get out", func() -> void:
			board(false)
			mod.hands.get_out())
	_plain(top, "Close", func() -> void: board(false))
	var driving: bool = mod.cockpit.car != null
	var done := {}
	var parts: Array = InputSetup.layout().duplicate()
	parts.sort_custom(func(a: Array, b: Array) -> bool: return driving and str(a[0]) in ["Driving", "Gears"] and not str(b[0]) in ["Driving", "Gears"])
	for s: Array in parts:
		var row: Control
		for a: StringName in s[2]:
			done[a] = true
			if _skip(a):
				continue
			if row == null:
				row = _row(list, str(s[0]))
			_key(row, a)
	var row: Control
	for a: StringName in InputMap.get_actions():
		if done.has(a) or _skip(a) or InputSetup.label_of(a) == "" or InputMap.action_get_events(a).is_empty() or InputSetup.category_of(a) == InputSetup.CATEGORY_DEV:
			continue
		if row == null:
			row = _row(list, "Mods and more")
			list.move_child(row, 3)
			list.move_child(list.get_child(-1), 3)
		_key(row, a)

static func _skip(a: StringName) -> bool:
	return not InputMap.has_action(a) or NOT.any(func(n: String) -> bool: return str(a).begins_with(n))

func _row(list: Control, title: String) -> Control:
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color(1.0, 0.82, 0.45))
	list.add_child(l)
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 8)
	f.add_theme_constant_override("v_separation", 8)
	list.add_child(f)
	return f

func _button(row: Control, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 52)
	b.add_theme_font_size_override("font_size", 22)
	b.focus_mode = Control.FOCUS_NONE
	row.add_child(b)
	return b

func _plain(row: Control, text: String, run: Callable) -> void:
	_button(row, text).pressed.connect(run)

# It's pressed for as long as you hold the trigger.
func _key(row: Control, a: StringName) -> void:
	var b := _button(row, InputSetup.label_of(a))
	b.button_down.connect(func() -> void:
		_pressing = a
		mod.keys.press(a))
	b.button_up.connect(func() -> void:
		mod.keys.lift(a)
		_pressing = &"")
