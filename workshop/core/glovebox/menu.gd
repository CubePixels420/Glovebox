extends Node
# The Mods page in the pause menu. Spawning is for the host only.

const PANEL := "res://addons/alapok_menu/spawn_panel.gd"

var box: Node
var state := {}

func _ready() -> void:
	name = &"ModMenu"
	box = get_parent()
	var menu := get_node_or_null(^"/root/Menu")
	if menu == null or not menu.has_method("add_page") or not menu.has_method("add_spawnable"):
		box.say("The game's menu has changed, so there is no Mods page.")
		return
	menu.call("add_page", "glovebox_mods", "Mods", page, 16, 1)

static func host(net: Node) -> bool:
	return net == null or not bool(net.call("is_online")) or bool(net.call("is_server"))

func page() -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not host(get_node_or_null(^"/root/Net")):
		var l := Label.new()
		l.text = "Only the host can spawn things."
		v.add_child(l)
		return v
	var row := HFlowContainer.new()
	v.add_child(row)
	for it: Dictionary in box.items:
		var b := Button.new()
		b.text = it.label
		b.tooltip_text = it.about
		b.pressed.connect(spawn.bind(it))
		row.add_child(b)
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	if tools and ResourceLoader.exists(PANEL):
		v.add_child((load(PANEL) as GDScript).new(tools, state))
	return v

func spawn(it: Dictionary) -> Node3D:
	if not host(get_node_or_null(^"/root/Net")):
		return null
	var what: Variant = it.what
	if what is Callable:
		what = (what as Callable).call()
	if what is String:
		what = load(what)
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	return tools.call("spawn_thing", what) if tools and what != null and not what is bool else null
