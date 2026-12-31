extends Node
# A switch, off at first: how far you've traveled in this world, in the top right corner. Walking, driving, riding along and flying all
# count. It's saved with the world. A world from before starts with what the game itself had counted.

const Meter := preload("meter.gd")

var glovebox: Node
var on := false
var _meter: Node
var _label: Label
var _layer: CanvasLayer
var _text := ""

func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 78
	_layer.add_to_group(&"hide_with_ui")
	add_child(_layer)
	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.offset_right = -14.0
	_label.offset_top = 30.0
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_label.add_theme_constant_override("outline_size", 5)
	_label.visible = false
	_layer.add_child(_label)
	glovebox.add_switch("trip", "Show how far you've traveled", "In the top right corner of the screen. Walking, driving, riding along and flying all count, and it's saved with the world.", false, func(v: bool) -> void: on = v)

func _process(_dt: float) -> void:
	var sc := get_tree().current_scene
	var needs := sc.get_node_or_null(^"Needs") if sc else null
	if needs == null:
		_label.visible = false
		return
	if not is_instance_valid(_meter):         # it always counts, so it's right when you turn it on later
		_meter = Meter.new()
		_meter.name = "GloveboxTrip"
		sc.add_child(_meter)
	_label.visible = on
	if not on:
		return
	var core := get_node_or_null(^"/root/Core")
	var used: Variant = core.get("top_right_used") if core else 0.0
	_label.offset_top = 30.0 + (float(used) if used is float else 0.0)       # under the list of players
	var m: float = _meter.get("metres")
	var s := "%d m" % int(m) if m < 1000.0 else "%.1f km" % (m / 1000.0)
	if s != _text:
		_text = s
		_label.text = s
