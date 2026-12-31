extends Node
# Maps: places you can go to from the menu, with your car. They're part of the same world, so everybody sees them and can come along.

const Look := preload("look.gd")
const World := preload("world.gd")
# The place on the grid never changes, or saved cars would stand in the desert.
const LIST := [
	{ id = "drift", title = "Drift track", about = "A bendy track with curbs, tire walls and stands, and a round pad in the middle. It has pits and floodlights.", slot = [0, 0] },
	{ id = "city", title = "City", about = "Twenty-five blocks with shops, offices and a palm boulevard. A road runs over the middle, and there's a parking garage you can drive up. The roof has a gap in the wall and a ramp.", slot = [0, 1] },
]

var glovebox: Node
var world: Node3D
var _slippery := false

func _ready() -> void:
	if not ClassDB.class_exists(&"MultiMesh") or not glovebox.has_method("add_panel"):
		return
	_slippery = bool(glovebox.kept("maps_slippery", false))
	glovebox.add_panel(_panel, "Maps")
	get_tree().node_added.connect(_added)

func _added(n: Node) -> void:
	if n.get_script() is Script and str((n.get_script() as Script).resource_path).ends_with("tld_world.gd") and n.get("menu_mode") != true:
		n.ready.connect(_begin.bind(n), CONNECT_ONE_SHOT)

func _begin(w: Node) -> void:
	var land: Variant = w.get("terrain")
	var gen: Variant = land.get("generator") if is_instance_valid(land) else null
	var house: Variant = w.get("house")
	if gen == null or not is_instance_valid(house):
		glovebox.say("No maps: the world works differently in this version of the game.")
		return
	world = World.new()
	world.name = "GloveboxMaps"
	world.list = LIST
	world.gen = gen
	world.start = FloatingOrigin.to_world_of(w, (house as Node3D).global_position)
	world.slippery = _slippery
	w.add_child(world)

func _panel() -> Control:
	var all := VBoxContainer.new()
	all.name = "Maps"
	all.add_theme_constant_override(&"separation", 10)
	var top := HFlowContainer.new()
	all.add_child(top)
	if not is_instance_valid(world):
		var l := Label.new()
		l.text = "Start a world first."
		top.add_child(l)
		return all
	var home := Button.new()
	home.text = "Back to where I was"
	home.disabled = not world.has_back()
	home.pressed.connect(func() -> void:
		_close()
		world.back())
	top.add_child(home)
	var slip := CheckButton.new()
	slip.text = "Slippery roads on the maps"
	slip.tooltip_text = "Less grip on the asphalt, so any car drifts. It only counts for the cars you drive."
	slip.button_pressed = _slippery
	slip.toggled.connect(func(on: bool) -> void:
		_slippery = on
		glovebox.keep("maps_slippery", on)
		if is_instance_valid(world):
			world.set_slippery(on))
	top.add_child(slip)
	for m: Dictionary in LIST:
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 14)
		var p := TextureRect.new()
		p.custom_minimum_size = Vector2(192, 108)
		p.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		p.texture = Look.pic(m.id + ".jpg") if FileAccess.file_exists(Look.HERE + m.id + ".jpg") else null
		row.add_child(p)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var title := Label.new()
		title.text = m.title
		title.add_theme_font_size_override(&"font_size", 22)
		words.add_child(title)
		var about := Label.new()
		about.text = m.about
		about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.add_child(about)
		row.add_child(words)
		var b := Button.new()
		b.text = "Go"
		b.custom_minimum_size.x = 90.0
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.tooltip_text = "Takes you there. If you're driving, the car, its trailer and everyone in it come along."
		b.pressed.connect(func() -> void:
			_close()
			world.go(m.id))
		row.add_child(b)
		all.add_child(row)
	return all

func _close() -> void:
	var m := get_node_or_null(^"/root/Menu")
	if m and m.has_method("close"):
		m.call("close")
