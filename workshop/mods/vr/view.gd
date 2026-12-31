extends RefCounted
# Without a headset: the picture the headset would show, on the whole screen, and yourself from outside in the corner.

var mod: Node
var outside := true
var _layer: CanvasLayer
var _pic: TextureRect
var _self: SubViewport
var _cam: Camera3D
var _frame: PanelContainer

func start() -> void:
	if mod.track.sim == null or _layer:
		return
	_layer = CanvasLayer.new()
	_layer.layer = 126
	_layer.set_meta(&"vr_mirror", true)
	mod.add_child(_layer)
	_pic = TextureRect.new()
	_pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic.texture = (mod.xr.get("_vp") as SubViewport).get_texture()
	_layer.add_child(_pic)
	_self = SubViewport.new()
	_self.size = Vector2i(480, 360)
	_self.audio_listener_enable_3d = false
	mod.add_child(_self)
	_self.world_3d = mod.get_tree().root.find_world_3d()
	_cam = Camera3D.new()
	_cam.fov = 60.0
	_cam.near = 0.05
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_self.add_child(_cam)
	_cam.current = true
	_frame = PanelContainer.new()
	_frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_frame.position = Vector2(18, 18)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := TextureRect.new()
	t.texture = _self.get_texture()
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(t)
	_layer.add_child(_frame)

func stop() -> void:
	for n: Node in [_layer, _self]:
		if is_instance_valid(n):
			n.queue_free()
	_layer = null
	_self = null

func update(h: Transform3D) -> void:
	if _layer == null:
		return
	# In a menu you use the mouse as always, on the usual picture of it. The world stays behind it.
	_layer.layer = -100 if mod.ui.menu() else 126
	var see: bool = outside and mod.running() and not mod.ui.menu() and not mod.ui.board_on
	_frame.visible = see
	_self.render_target_update_mode = SubViewport.UPDATE_ALWAYS if see else SubViewport.UPDATE_DISABLED
	if not see:
		return
	var f: Transform3D = mod.frame()
	var yaw := Basis(Vector3.UP, mod.body.look((f.affine_inverse() * h).basis).x)
	var seated: bool = mod.body.seated()
	var from := h.origin + f.basis * ((Vector3(-0.72 * _side(), 0.06, -0.42) if seated else yaw * Vector3(0.7, -0.15, -1.75)))
	var to := h.origin + f.basis * Vector3(0, -0.20 if seated else -0.42, -0.12 if seated else 0.0)
	_cam.global_transform = Transform3D(Basis.looking_at(to - from, f.basis.y), from)
	var src := mod.get_tree().root.get_camera_3d()
	if src:
		_cam.cull_mask = (src.cull_mask | Layers.R_OWN_BODY) & ~Layers.R_MAIN_ONLY & ~Layers.R_SCREEN_PASS
		_cam.environment = src.environment
		_cam.attributes = src.attributes

# From the seat next to yours.
func _side() -> float:
	var s := mod.hands.pl.get("seat") as Node3D
	return 1.0 if s and s.position.x > 0.05 else -1.0
