extends Node
# Adds the fast engine, the high-grip wheels and wheel spacers to the Mods page. Nothing else in the game spawns them.

const Parts := preload("parts.gd")
const SIZES := [["Fits the car", "small"], ["Large", "big"], ["Bicycle", "bike"], ["Bus", "bus"]]

var glovebox: Node
var size := 0
var how := { g = 1.7, b = 0.5, s = 1.0, w = 1.0 }
var mm := 40.0
var each := 1.0

func _ready() -> void:
	how.merge(glovebox.kept("wheels", {}), true)
	mm = glovebox.kept("spacer", mm)
	each = glovebox.kept("spacers", each)
	glovebox.add_panel(_wheels, "High-grip wheels")
	glovebox.add_panel(_spacers, "Wheel spacers")
	_add("Fast engine", Parts.engine_data, "Fits any car, like any other engine. Very fast. Runs on petrol, diesel or a mix.", "")
	for i in SIZES.size():
		_add(["High-grip wheel", "High-grip wheel, large", "High-grip wheel, bicycle", "High-grip wheel, bus"][i], func() -> Dictionary: return Parts.wheel_data(SIZES[i][1], how),
				["Takes the size of the car you put it on.", "Always large.", "For bikes.", "For buses and trucks."][i], "High-grip wheels", func() -> void: size = i)
	_add("Wheel spacer", func() -> Dictionary: return Parts.spacer_data(mm), "Take the wheel off, put this on the hub, then put the wheel back. You can stack up to four.", "Wheel spacers")

# The part's data is worked out when it's spawned, with the numbers you picked last.
func _add(label: String, data: Callable, about: String, settings: String, first := Callable()) -> void:
	glovebox.add_item(label, func() -> Dictionary: return { scene = Parts.PART, data = data.call() }, about, "Vehicle parts", settings, first)
	glovebox.items[-1]["picture"] = (get_script() as Script).resource_path.get_base_dir().path_join("pictures").path_join(label.to_lower().replace(",", "").replace(" ", "-") + ".png")

func car_added(car: Node) -> void:
	var x: Node = Parts.new()
	x.name = "GloveboxFastParts"
	car.add_child(x)

# ---------- your own wheels and spacers ----------

func _wheels() -> Control:
	var all := VBoxContainer.new()
	all.name = "Wheels"
	all.add_theme_constant_override("separation", 14)
	var row := _grid(all)
	var kind := OptionButton.new()
	for s: Array in SIZES:
		kind.add_item(s[0])
	kind.selected = size
	kind.item_selected.connect(func(i: int) -> void: size = i)
	kind.tooltip_text = "The first one takes the size of the car's own wheels."
	row.add_child(_label("High-grip wheel"))
	row.add_child(kind)
	var percent := func(v: float) -> String: return "%d%%" % roundi(v * 100)
	_slide(row, "Grip", how.g, 1.0, 3.0, 0.1, func(v: float) -> String: return "x%.1f" % v, func(v: float) -> void: how.g = v)
	_slide(row, "Stability", how.b, 0.0, 1.0, 0.05, percent, func(v: float) -> void: how.b = v)
	_slide(row, "Size", how.s, 0.7, 1.5, 0.05, percent, func(v: float) -> void: how.s = v)
	_slide(row, "Width", how.w, 0.6, 2.5, 0.05, percent, func(v: float) -> void: how.w = v)
	var go := HFlowContainer.new()
	all.add_child(go)
	_button(go, "Spawn 1", "", func() -> void: _spawn(Parts.wheel_data(SIZES[size][1], how), 1))
	_button(go, "Spawn 4", "", func() -> void: _spawn(Parts.wheel_data(SIZES[size][1], how), 4))
	_button(go, "Put on the car I'm looking at", "Puts high-grip wheels on that car. If it already has them, they get these numbers.", _change)
	return all

func _spacers() -> Control:
	var all := VBoxContainer.new()
	all.name = "Spacers"
	all.add_theme_constant_override("separation", 14)
	var grid := _grid(all)
	_slide(grid, "Offset", mm, -150.0, 200.0, 5.0, func(v: float) -> String: return "%d mm%s" % [int(v), "" if v > 5.0 else " (wheel goes in)" if v < -5.0 else " (none)"], func(v: float) -> void: mm = v)
	_slide(grid, "On every wheel", each, 1.0, 4.0, 1.0, func(v: float) -> String: return str(int(v)), func(v: float) -> void: each = v)
	var two := HFlowContainer.new()
	all.add_child(two)
	var tip := "Take the wheel off, put this on the hub, then put the wheel back. You can stack up to four."
	_button(two, "Spawn 1", tip, func() -> void: _spawn(Parts.spacer_data(mm), 1))
	_button(two, "Spawn 4", tip, func() -> void: _spawn(Parts.spacer_data(mm), 4))
	_button(two, "Put on the car I'm looking at", "Spacers on every wheel, as many as you picked. The wheels stay on.", func() -> void: _put(int(each) if absf(mm) > 5.0 else 0))
	_button(two, "Take them off that car", "", func() -> void: _put(0))
	return all

func _grid(to: Control) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 20)
	to.add_child(g)
	return g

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
	l.custom_minimum_size.x = 230
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = step
	s.value = now
	s.custom_minimum_size = Vector2(260, 30)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(v: float) -> void:
		set_.call(v)
		glovebox.keep("wheels", how)
		glovebox.keep("spacer", mm)
		glovebox.keep("spacers", each)
		l.text = "%s %s" % [t, says.call(v)])
	to.add_child(l)
	to.add_child(s)

func _spawn(data: Dictionary, n: int) -> void:
	for i in n:
		glovebox.get_node("ModMenu").call("spawn", { what = { scene = Parts.PART, data = data.duplicate(true) } })

func _put(n: int) -> void:
	var x := _looked_at()
	if x:
		x.call("put_spacers", mm, n)
	get_node(^"/root/Core").call("toast", "Look at a car first." if x == null else "The spacers are on." if n > 0 else "The spacers are off.")

func _looked_at() -> Node:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var n: Node = (tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	return n.get_node_or_null(^"GloveboxFastParts") if n else null

func _change() -> void:
	var x := _looked_at()
	if x == null:
		get_node(^"/root/Core").call("toast", "Look at a car first.")
	else:
		var k: int = x.call("tune", how, SIZES[size][1])
		get_node(^"/root/Core").call("toast", "Changed." if k > 0 else ("High-grip wheels are on." if k < 0 else "That car has no wheels on it."))
