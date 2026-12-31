extends Node
# F with a speaker box at an open trunk puts it in there, and F or a click with a loose speaker puts it in a box. A click with either
# puts it down in the car where you look, instead of throwing it. Finding the place is the subwoofer's work: its script is on the
# game's own Attach node. This hangs under that node, so that it hears the keys before the game does.

const GROUP := &"glovebox_speaker"
const Controls := preload("res://addons/tld_items/tld_controls.gd")
const REACH := 3.2

var _tip: Label
var _t := 0.0

func _ready() -> void:
	var l := CanvasLayer.new()
	l.layer = 5
	add_child(l)
	_tip = Label.new()
	_tip.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_tip.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_tip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_tip.offset_bottom = -120.0
	_tip.offset_top = -120.0
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip.add_theme_font_size_override("font_size", 22)
	_tip.add_theme_constant_override("outline_size", 8)
	_tip.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.visible = false
	l.add_child(_tip)

func _attach() -> Node:
	return get_parent()

func _me() -> Node:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			return p
	return null

func held() -> RigidBody3D:
	var me := _me()
	var it := me.get_node_or_null(^"Interactor") if me else null
	var h: Variant = it.get("held") if it else null
	return h as RigidBody3D if is_instance_valid(h) and (h as Node).is_in_group(GROUP) else null

func _input(event: InputEvent) -> void:
	var f := event.is_action_pressed(&"pick_up", false)
	if not f and not event.is_action_pressed(&"throw", false) or not Core.mouse_should_be_captured():
		return
	var h := held()
	if h and (_insert(h) or f and (_leave_in(h) or _put_in(h)) or not f and _put_down(h)):
		get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.15
	var h := held()
	var s := ""
	if h and not Core.ui_hidden:
		if h.get("kind") == "spk" and free_box():
			s = Controls.hint("{pick_up}  ") + tr("Put it in the box")
		elif _attach() and _attach().has_method("inside") and _attach().call("inside", h):
			s = Controls.hint("{pick_up}  ") + tr("Leave it here")
		else:
			var t := _trunk()
			if not t.is_empty():
				s = Controls.hint("{pick_up}  ") + tr("Put it in the trunk") if t.open else tr("Open the trunk to put it in")
	_tip.text = s
	_tip.visible = s != ""

func _let_go() -> void:
	var a := _attach()
	if a and a.has_method("_let_go"):
		a.call("_let_go")
	else:
		_me().get_node(^"Interactor").call("drop")

# The box in front of you that has room for another speaker.
func free_box() -> Node3D:
	var cam := get_viewport().get_camera_3d()
	var best: Node3D = null
	var near := 0.9             # how far beside it you may look
	for b: Node in get_tree().get_nodes_in_group(GROUP):
		if cam == null or b.get("kind") != "spk_box" or int(b.get("loaded")) >= 2:
			continue
		var at := (b as Node3D).to_global(Vector3(0, 0.15, 0)) - cam.global_position
		var ahead := at.dot(-cam.global_basis.z)
		var off := (at + cam.global_basis.z * ahead).length()
		if ahead > 0.0 and ahead < REACH and off < near:
			near = off
			best = b
	return best

func _insert(h: RigidBody3D) -> bool:
	var b := free_box() if h.get("kind") == "spk" else null
	if b == null:
		return false
	_let_go()
	h.get_node(^"Attachable").call("attach_to", b, b.to_global(Vector3(-0.158 if int(b.get("loaded")) == 0 else 0.158, 0.15, 0.075)), b.global_basis.z)
	return true

func _leave_in(h: RigidBody3D) -> bool:
	var a := _attach()
	return a != null and a.has_method("_leave_in") and is_instance_valid(a.get("player")) and bool(a.call("_leave_in", h))

func _trunk() -> Dictionary:
	var a := _attach()
	return a.call("_trunk") if a and a.has_method("_trunk") and a.has_method("spot") and is_instance_valid(a.get("player")) else {}

func _put_in(h: RigidBody3D) -> bool:
	var t := _trunk()
	if t.is_empty() or not t.open:
		return false
	var at: Dictionary = _attach().call("spot", h, t.car, t.lid, t.box)
	if at.is_empty():
		get_node(^"/root/Core").call("toast", "It doesn't fit in this trunk. Put it on the back seat with G.")
		return false
	_let_go()
	var on: Node3D = at.on
	h.global_transform = (t.car as Node3D).global_transform * (at.xf as Transform3D)
	h.get_node(^"Attachable").call("attach_to", on, h.global_position, on.global_basis.y.normalized(), 2)       # exactly there
	get_node(^"/root/Glovebox/speakers").call("noise", h)
	return true

func _put_down(h: RigidBody3D) -> bool:
	var a := _attach()
	return a != null and a.has_method("_aimed_at_car") and is_instance_valid(a.get("player")) and bool(a.call("_aimed_at_car", h))
