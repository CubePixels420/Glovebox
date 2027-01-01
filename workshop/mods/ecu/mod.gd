extends Node
# An ECU for every car: the board, its place in the engine bay, and the menu you open on it with G.

const DIR := "res://glovebox/mods/ecu/"
const PART := "res://addons/tld_items/car01_part.tscn"
const Place := preload("place.gd")
const Ecu := preload("ecu.gd")
const Panel_ := preload("panel.gd")

var glovebox: Node
var copied := {}
var _panel: CanvasLayer
var _label: Label
var _t := 0.0

func _ready() -> void:
	glovebox.add_item("ECU", func() -> Dictionary: return { scene = PART, data = Place.data() }, "Bolts into the engine bay of any car: hold it there and press F. Then look at it and press G to tune the car: backfire, sound, gears, shift points, rev limiter, launch control and more.", "Vehicle parts")
	glovebox.items[-1]["picture"] = DIR + "ecu.png"
	glovebox.items[-1]["found"] = { chance = 0.5 }
	process_priority = 20

func car_added(car: Node) -> void:
	if str(car.get("vclass")) in ["bike", "trailer"] or car.has_node(^"GloveboxEcu") or "collective" in car or "air_speed" in car or not car.get("mounts") is Array:
		return
	var m := car.get_node_or_null(^"EcuPlace") as VehicleMount      # some cars come with one
	if m == null:
		m = Place.put_on(car)
	var e := Ecu.new()
	e.name = "GloveboxEcu"
	e.car = car
	e.mount = m
	m.set_meta(&"ecu", e)
	car.add_child(e)

func _me() -> Node:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			return p
	return null

# The ECU you look at: [the car's ecu node, or null for a loose one]. Empty if it's something else.
func aimed() -> Array:
	var me := _me()
	var it := me.get_node_or_null(^"Interactor") if me else null
	if it == null:
		return []
	var t: Variant = it.get("target")
	if not is_instance_valid(t) or not t is Node:
		return []
	if t.is_in_group(&"vehicle") and t.has_method("aimed"):
		var a: Dictionary = t.call("aimed", me)
		var ms: Variant = t.get("mounts")
		if str(a.get("kind", "")) == "part" and ms is Array and int(a.index) < (ms as Array).size():
			var m: Node = ms[int(a.index)]
			if str(m.get("part_type")) == Place.TYPE and bool(m.get("mounted")):
				return [(t as Node).get_node_or_null(^"GloveboxEcu")]
	elif str(t.get("part_type")) == Place.TYPE and t != it.get("held"):
		return [null]
	return []

func _input(event: InputEvent) -> void:
	if not InputMap.has_action(&"tld_grab") or not event.is_action_pressed(&"tld_grab", false) or is_instance_valid(_panel) or not Core.mouse_should_be_captured():
		return
	var a := aimed()
	if a.is_empty():
		return
	if a[0] == null:
		Core.toast(tr("Put it in an engine bay first: hold it there and press F."))
	else:
		open(a[0])
	get_viewport().set_input_as_handled()

func open(ecu: Node) -> void:
	_panel = Panel_.new()
	_panel.set("ecu", ecu)
	_panel.set("mod", self)
	add_child(_panel)

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.1
	var on := not is_instance_valid(_panel) and Core.mouse_should_be_captured() and not aimed().is_empty()
	if on and _label == null:
		var c := CanvasLayer.new()
		c.layer = 6
		add_child(c)
		_label = Label.new()
		_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_label.offset_top = -170
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.add_theme_font_size_override("font_size", 20)
		_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_label.add_theme_constant_override("outline_size", 6)
		c.add_child(_label)
	if _label:
		_label.visible = on
		if on:
			_label.text = (load("res://addons/tld_items/tld_controls.gd") as GDScript).call("hint", tr("{tld_grab}  Tune the ECU"))
