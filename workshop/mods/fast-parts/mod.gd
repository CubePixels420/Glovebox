extends Node
# Adds the fast engine, the high-grip wheel, two good looking ordinary wheels and wheel spacers.

const Parts := preload("parts.gd")
const Boost := preload("boost.gd")
const SIZES := [["Car (takes its size)", "small"], ["Large", "big"], ["Bicycle", "bike"], ["Bus or truck", "bus"]]

var glovebox: Node
var size := 0
var how := { n = 0.0, g = 1.7, b = 0.5, s = 1.0, w = 1.0 }
var mm := 40.0

func _ready() -> void:
	how.merge(glovebox.kept("wheels", {}), true)
	mm = glovebox.kept("spacer", mm)
	size = clampi(int(glovebox.kept("wheel_for", 0)), 0, SIZES.size() - 1)
	glovebox.add_panel(_wheels, "High-grip wheels")
	var f := Node.new()
	f.name = "Fitting"
	f.set_script(load((get_script() as Script).resource_path.get_base_dir().path_join("fitting.gd")))
	add_child(f)
	glovebox.add_panel(_spacers, "Wheel spacers")
	_add("Fast engine", Parts.engine_data, "Fits any car, like any other engine. Very fast. Runs on petrol, diesel or a mix.", "", 0.0)
	_add("Jet engine", Parts.Jet.data, "The one from the helicopter. It fits any car and pulls harder than anything else, but it needs a moment to spin up. Runs on petrol, diesel or a mix.", "", 0.0)
	for k: String in ["sc", "tb"]:
		_add(["Supercharger", "Turbocharger"][int(k == "tb")], func() -> Dictionary: return Boost.data(k), ["Much quicker off the line, and you hear it. ", "A higher top speed in every gear once it spins, with a blow-off valve when you let go of the gas, and fire from the exhaust on the rev limiter. An engine takes two. "][int(k == "tb")] + "Take an engine out of a car, hold this, look at the engine and press F. Then put the engine back in. To take it off again, look at it and press F.", "", 1.0, "", false)
	for v: Array in [["red", "The classic one: a long pssshh."], ["blue", "Short and sharp."], ["gold", "Long and open, through a trumpet."], ["black", "Two heads: pss-pshhh."]]:
		var k := "v%d" % (["red", "blue", "gold", "black"].find(v[0]) + 1)
		_add("Blow-off valve, %s" % v[0], func() -> Dictionary: return Boost.data(k), v[1] + " Hold it, look at an engine with a turbo on it that's out of the car, and press F. Look at the valve and press F to take it off: without one the turbo goes stu-tu-tu-tu.", "", 0.8, "", false)
	_add("High-grip wheel", func() -> Dictionary: return Parts.wheel_data(SIZES[size][1], how), "For cars, buses, trucks and bicycles. The settings icon has everything: what it's for, the rim, grip, size and width.", "High-grip wheels", 0.0)
	_add("NT03 wheel", func() -> Dictionary: return Parts.wheel_data("small", _plain(1.0)), "Light twelve spoke rim with semi slick tyres and normal grip. Takes the size of the car you put it on. Rim model by flathat3d.", "", 0.9, "nt03-wheel-semi-slick")
	_add("Big rig wheel", func() -> Dictionary: return Parts.wheel_data("small", _plain(2.0)), "Polished rim with a deep lip, a thin tyre and normal grip. Takes the size of the car you put it on.", "", 0.6, "big-rig-show-wheel")
	_add("Big rig wheel, bus", func() -> Dictionary: return Parts.wheel_data("bus", _plain(2.0)), "The same one for buses and trucks.", "", 0.4, "big-rig-show-wheel")
	_add("Wheel spacer", func() -> Dictionary: return Parts.spacer_data(mm), "Take the wheel off, put this on the hub, then put the wheel back. You can stack up to four.", "Wheel spacers", 0.7)

# A wheel that only looks good: the grip is the car's own.
func _plain(look: float) -> Dictionary:
	return { n = look, g = 1.0, b = 0.0, s = 1.0, w = 1.0 }

# The part's data is worked out when it's spawned, with the numbers you picked last.
func _add(label: String, data: Callable, about: String, settings: String, found: float, pic := "", fours := true) -> void:
	glovebox.add_item(label, func() -> Dictionary: return { scene = Parts.PART, data = data.call() }, about, "Vehicle parts", settings)
	glovebox.items[-1]["picture"] = (get_script() as Script).resource_path.get_base_dir().path_join("pictures").path_join((pic if pic != "" else label.to_lower().replace(",", "").replace(" ", "-")) + ".png")
	# The fast engine and the high-grip wheels only come from the menu. The rest can be found in the world, in fours.
	glovebox.items[-1]["found"] = { chance = found, with = [label, label, label] if fours else [] }

func car_added(car: Node) -> void:
	if not "collective" in car:             # the helicopter has no use for what these do to wheels
		var x: Node = Parts.new()
		x.name = "GloveboxFastParts"
		car.add_child(x)
		var b: Node = Boost.new()
		b.name = "GloveboxBoost"
		car.add_child(b)
	var j: Node = Parts.Jet.new()
	j.name = "GloveboxJet"
	car.add_child(j)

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
	kind.item_selected.connect(func(i: int) -> void:
		size = i
		glovebox.keep("wheel_for", i))
	kind.tooltip_text = "The first one takes the size of the car's own wheels."
	row.add_child(_label("For"))
	row.add_child(kind)
	var look := OptionButton.new()
	for l: Array in Parts.LOOKS:
		look.add_item(l[0])
	look.selected = roundi(how.n)
	look.item_selected.connect(func(i: int) -> void:
		how.n = float(i)
		glovebox.keep("wheels", how))
	look.tooltip_text = "The rim and the tyre. Bicycle wheels are always red."
	row.add_child(_label("Rim"))
	row.add_child(look)
	var percent := func(v: float) -> String: return "%d%%" % roundi(v * 100)
	_slide(row, "Grip", how.g, 0.1, 3.0, 0.05, func(v: float) -> String: return "x%.2f" % v, func(v: float) -> void: how.g = v)
	_slide(row, "Stability", how.b, 0.0, 1.0, 0.05, percent, func(v: float) -> void: how.b = v)
	_slide(row, "Size", how.s, 0.1, 1.5, 0.05, percent, func(v: float) -> void: how.s = v)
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
	var two := HFlowContainer.new()
	all.add_child(two)
	var tip := "Take the wheel off, put this on the hub, then put the wheel back. You can stack up to four."
	_button(two, "Spawn 1", tip, func() -> void: _spawn(Parts.spacer_data(mm), 1))
	_button(two, "Spawn 4", tip, func() -> void: _spawn(Parts.spacer_data(mm), 4))
	var set_ := HFlowContainer.new()
	all.add_child(set_)
	_button(set_, "Add 1 set", "One more on every wheel of the car you're looking at, up to four. The wheels stay on.", func() -> void: _put(1))
	_button(set_, "Remove 1 set", "Takes the outermost one off every wheel of the car you're looking at.", func() -> void: _put(-1))
	_button(set_, "Remove all", "Takes all of them off that car.", func() -> void: _put(0))
	var tip2 := _label("Add and Remove work on the car you're looking at. Every set can have its own offset.")
	tip2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	all.add_child(tip2)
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
		l.text = "%s %s" % [t, says.call(v)])
	to.add_child(l)
	to.add_child(s)

func _spawn(data: Dictionary, n: int) -> void:
	for i in n:
		glovebox.get_node("ModMenu").call("spawn", { what = { scene = Parts.PART, data = data.duplicate(true) } })

func _put(what: int) -> void:
	var x := _looked_at()
	var say := "Look at a car first."
	if x and what > 0 and absf(mm) < 10.0:
		say = "Pick an offset first."
	elif x:
		var n: int = x.call("spacer_set", mm, what)
		say = "That car has four on every wheel already." if n < 0 else "All spacers are off." if n == 0 else "%d on every wheel now." % n
	get_node(^"/root/Core").call("toast", say)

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
