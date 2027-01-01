extends Node
# Adds "Car paint" to the Mods page: a color and a finish for the cars you spawn, and a button that repaints the car you look at.

const Coat := preload("coat.gd")

var glovebox: Node
var color := Color(0.7, 0.05, 0.04)
var finish := 1
var spawning := false          # paint cars as they're spawned
var _wait := 0.0               # a guest's car arrives a moment after they ask for it

func _ready() -> void:
	color = glovebox.kept("paint", color)
	finish = clampi(glovebox.kept("finish", finish), 0, Coat.FINISHES.size() - 1)
	glovebox.add_panel(_panel, "Car paint")
	glovebox.set_meta(&"for_vehicles", { settings = "Car paint", first = Callable(), about = "" })
	glovebox.connect(&"spawned", _spawned)
	var net := get_node_or_null(^"/root/Net")
	if net:
		net.connect(&"spawned", func(n: Node) -> void:
			if _wait > 0.0 and n.is_in_group(&"vehicle"):
				_wait = 0.0
				_spawned(n))

func _process(dt: float) -> void:
	_wait = maxf(_wait - dt, 0.0)

func car_added(car: Node) -> void:
	var c: Node = Coat.new()
	c.name = "GloveboxCoat"
	c.car = car
	car.add_child(c)

func _panel() -> Control:
	var row := HFlowContainer.new()
	row.name = "CarPaint"
	var on := CheckBox.new()
	on.text = "Paint cars I spawn"
	on.button_pressed = spawning
	on.toggled.connect(func(v: bool) -> void: spawning = v)
	row.add_child(on)
	var pick := ColorPickerButton.new()
	pick.color = color
	pick.edit_alpha = false
	pick.custom_minimum_size = Vector2(90, 34)
	pick.tooltip_text = "Color"
	pick.color_changed.connect(func(c: Color) -> void: _keep(c, finish))
	row.add_child(pick)
	var fin := OptionButton.new()
	for f: Array in Coat.FINISHES:
		fin.add_item(f[0])
	fin.selected = finish
	fin.tooltip_text = "Finish"
	fin.item_selected.connect(func(i: int) -> void: _keep(color, i))
	row.add_child(fin)
	var now := Button.new()
	now.text = "Paint the car I'm looking at"
	now.pressed.connect(func() -> void:
		var car := _aimed()
		if car:
			paint(car)
		else:
			get_node(^"/root/Core").call("toast", "Look at a car first."))
	row.add_child(now)
	var rust := Button.new()
	rust.text = "Remove its rust"
	rust.tooltip_text = "Makes the body, doors, rims and everything else of the car you look at like new. The colors stay."
	rust.pressed.connect(func() -> void: _on_aimed(clean_up))
	row.add_child(rust)
	var toy := Button.new()
	toy.text = "Toy car look (Peel P50)"
	toy.tooltip_text = "Red with a yellow roof, like the little plastic car you had as a kid. Look at a Peel P50."
	toy.pressed.connect(func() -> void: _on_aimed(func(car: Node) -> void:
		if car.scene_file_path.contains("/peel/"):
			car.get_node(^"GloveboxCoat").call("choose", Coat.RED, 1, true)
		else:
			get_node(^"/root/Core").call("toast", "That look is only for the Peel P50.")))
	row.add_child(toy)
	return row

func _on_aimed(what: Callable) -> void:
	var car := _aimed()
	if car and car.has_node(^"GloveboxCoat"):
		what.call(car)
	else:
		get_node(^"/root/Core").call("toast", "Look at a car first.")

# ---------- rust ----------

func clean_up(car: Node) -> void:
	_new(car)
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		_cleaned.rpc(str(get_tree().current_scene.get_path_to(car)))

@rpc("any_peer", "call_remote", "reliable")
func _cleaned(path: String) -> void:
	var car := get_tree().current_scene.get_node_or_null(NodePath(path)) if get_tree().current_scene else null
	if car and car.is_in_group(&"vehicle"):
		_new(car)

# Tyres keep their wear, that's no rust.
static func _new(car: Node) -> void:
	var cond: Variant = car.get("_cond")
	if not cond is Dictionary or not car.has_method("set_condition"):
		return
	for piece: String in (cond as Dictionary).keys():
		if not piece.ends_with(":tyre"):
			car.call("set_condition", piece, (cond[piece] as Array).map(func(s: Array) -> int: return mini(int(s[3]), 0)))
	if "clean" in car:
		car.set("clean", true)       # the helicopters have dust and scratches of their own over the paint
	var coat := car.get_node_or_null(^"GloveboxCoat")
	if coat and coat.get("chosen") == true:
		coat.call("show_it")

func _aimed() -> Node:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var n: Node = (tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	return n

func _spawned(n: Node) -> void:
	if not spawning:
		return
	if n == null:
		_wait = 4.0
		return
	if n.is_in_group(&"vehicle"):
		await get_tree().create_timer(0.3).timeout     # the car picks its own paint first
		if is_instance_valid(n):
			paint(n)

func paint(car: Node) -> void:
	var c := car.get_node_or_null(^"GloveboxCoat")
	if c:
		c.call("choose", color, finish)

func _keep(c: Color, f: int) -> void:
	color = c
	finish = f
	glovebox.keep("paint", c)
	glovebox.keep("finish", f)
