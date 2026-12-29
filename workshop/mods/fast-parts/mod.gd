extends Node
# Adds the fast engine, the high-grip wheels and wheel spacers to the Mods page. Nothing else in the game spawns them.

const Parts := preload("parts.gd")
const SIZES := [["Fits the car", "small"], ["Large", "big"], ["Bicycle", "bike"], ["Bus", "bus"]]

var glovebox: Node
var size := 0
var how := { g = 1.7, b = 0.5, s = 1.0, w = 1.0 }
var mm := 40.0

func _ready() -> void:
	_add("Fast engine", Parts.engine_data, "Fits any car, like any other engine. Very fast.")
	for s: Array in [["High-grip wheel", "small", "Takes the size of the car you put it on."], ["High-grip wheel, large", "big", "Always large."],
			["High-grip wheel, bicycle", "bike", "For bikes."], ["High-grip wheel, bus", "bus", "For buses and trucks."]]:
		_add(s[0], Parts.wheel_data.bind(s[1]), s[2])
	for t: int in [20, 40, 70, 120]:
		_add("Wheel spacer, %d mm" % t, Parts.spacer_data.bind(float(t)), "Take the wheel off, put this on the hub, then put the wheel back.")
	if glovebox.has_method("add_panel"):
		glovebox.add_panel(_panel)

# The part's data is only worked out when it's spawned.
func _add(label: String, data: Callable, about: String) -> void:
	glovebox.add_item(label, func() -> Dictionary: return { scene = Parts.PART, data = data.call() }, about)

func car_added(car: Node) -> void:
	var x: Node = Parts.new()
	x.name = "GloveboxFastParts"
	car.add_child(x)

# ---------- your own wheels and spacers ----------

func _panel() -> Control:
	var all := VBoxContainer.new()
	all.name = "Wheels"
	var row := HFlowContainer.new()
	all.add_child(row)
	var kind := OptionButton.new()
	for s: Array in SIZES:
		kind.add_item(s[0])
	kind.selected = size
	kind.item_selected.connect(func(i: int) -> void: size = i)
	kind.tooltip_text = "The first one takes the size of the car's own wheels."
	row.add_child(_label("High-grip wheel"))
	row.add_child(kind)
	_slide(row, "Grip", how.g, 1.0, 3.0, 0.1, func(v: float) -> String: return "x%.1f" % v, func(v: float) -> void: how.g = v)
	_slide(row, "Stability", how.b, 0.0, 1.0, 0.05, func(v: float) -> String: return "%d%%" % roundi(v * 100), func(v: float) -> void: how.b = v)
	_slide(row, "Size", how.s, 0.7, 1.5, 0.05, func(v: float) -> String: return "%d%%" % roundi(v * 100), func(v: float) -> void: how.s = v)
	_slide(row, "Width", how.w, 0.6, 2.5, 0.05, func(v: float) -> String: return "%d%%" % roundi(v * 100), func(v: float) -> void: how.w = v)
	_button(row, "Spawn", "", func() -> void: _spawn(Parts.wheel_data(SIZES[size][1], how), 1))
	_button(row, "Spawn 4", "", func() -> void: _spawn(Parts.wheel_data(SIZES[size][1], how), 4))
	_button(row, "Change the ones on the car I'm looking at", "Every high-grip wheel on that car gets these numbers.", _change)
	var two := HFlowContainer.new()
	all.add_child(two)
	two.add_child(_label("Wheel spacer"))
	_slide(two, "Thickness", mm, 10.0, 200.0, 5.0, func(v: float) -> String: return "%d mm" % int(v), func(v: float) -> void: mm = v)
	_button(two, "Spawn", "Take the wheel off, put this on the hub, then put the wheel back.", func() -> void: _spawn(Parts.spacer_data(mm), 1))
	_button(two, "Spawn 4", "", func() -> void: _spawn(Parts.spacer_data(mm), 4))
	return all

func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l

func _button(to: Control, t: String, tip: String, f: Callable) -> void:
	var b := Button.new()
	b.text = t
	b.tooltip_text = tip
	b.pressed.connect(f)
	to.add_child(b)

func _slide(to: Control, t: String, now: float, low: float, high: float, step: float, says: Callable, set_: Callable) -> void:
	var l := _label("%s %s" % [t, says.call(now)])
	l.custom_minimum_size.x = 130
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = step
	s.value = now
	s.custom_minimum_size = Vector2(110, 0)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(v: float) -> void:
		set_.call(v)
		l.text = "%s %s" % [t, says.call(v)])
	var box := HBoxContainer.new()
	box.add_child(l)
	box.add_child(s)
	to.add_child(box)

func _spawn(data: Dictionary, n: int) -> void:
	for i in n:
		glovebox.get_node("ModMenu").call("spawn", { what = { scene = Parts.PART, data = data.duplicate(true) } })

func _change() -> void:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var n: Node = (tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	var x := n.get_node_or_null(^"GloveboxFastParts") if n else null
	if x == null:
		get_node(^"/root/Core").call("toast", "Look at a car first.")
	elif not bool(x.call("tune", how)):
		get_node(^"/root/Core").call("toast", "That car has no high-grip wheels on it.")
