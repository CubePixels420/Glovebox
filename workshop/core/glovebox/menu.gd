extends Node
# The Mods page in the pause menu. The host can use it, and so can anyone the host allows.

const PANEL := "res://addons/alapok_menu/spawn_panel.gd"
const ID := "glovebox_mods"
const SAVED := "glovebox/spawners"   # names the host has allowed, kept for next time

var glovebox: Node
var state := {}
var allowed := false                 # this player, in someone else's game

func _ready() -> void:
	var menu := get_node_or_null(^"/root/Menu")
	if menu == null or not menu.has_method("add_page") or not menu.has_method("add_spawnable"):
		glovebox.say("The game's menu has changed, so there is no Mods page.")
		return
	menu.call("add_page", ID, "Mods", page, 16, 1)
	var st := get_node_or_null(^"/root/Settings")
	if st:
		st.call("define", SAVED, "", { hidden = true })
	var net := _net()
	if net:
		net.connect(&"players_changed", _players_changed)
		net.connect(&"session_ended", func(_why: String) -> void:
			allowed = false
			_redraw())

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	return _net() != null and bool(_net().call("is_online"))

func _host() -> bool:
	return not _online() or bool(_net().call("is_server"))

func may_spawn() -> bool:
	return _host() or allowed

func _redraw() -> void:
	get_node(^"/root/Menu").call("refresh_page", ID)

# ---------- who may use it ----------

func names() -> PackedStringArray:
	return str(get_node(^"/root/Settings").call("get_value", SAVED, "")).split("\n", false)

func allow(peer: int, on: bool) -> void:
	var who := str(_net().call("player_name_of", peer))
	var list := names()
	while list.has(who):
		list.remove_at(list.find(who))
	if on:
		list.append(who)
	get_node(^"/root/Settings").call("set_value", SAVED, "\n".join(list))
	_allowed.rpc_id(peer, on)

func _players_changed() -> void:
	if not _online() or not _host():
		return
	for peer: int in _net().get("players"):
		if peer != 1:
			_allowed.rpc_id(peer, names().has(str(_net().call("player_name_of", peer))))
	_redraw()

# From the host only.
@rpc("authority", "call_remote", "reliable")
func _allowed(on: bool) -> void:
	if on != allowed:
		allowed = on
		_redraw()

# ---------- the page ----------

func page() -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not may_spawn():
		var l := Label.new()
		l.text = "Only the host can spawn things. The host can let you in from this page."
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
		return v
	if _online() and _host():
		_people(v)
	var row := HFlowContainer.new()
	row.name = "Items"
	v.add_child(row)
	for it: Dictionary in glovebox.items:
		var b := Button.new()
		b.text = it.label
		b.tooltip_text = it.about
		b.pressed.connect(spawn.bind(it))
		row.add_child(b)
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	if tools and ResourceLoader.exists(PANEL):
		v.add_child((load(PANEL) as GDScript).new(tools, state))
	return v

func _people(v: Control) -> void:
	var row := HFlowContainer.new()
	row.name = "People"
	v.add_child(row)
	var l := Label.new()
	l.text = "Who can spawn:"
	row.add_child(l)
	var some := false
	for peer: int in _net().get("players"):
		if peer == 1:
			continue
		some = true
		var who := str(_net().call("player_name_of", peer))
		var b := CheckBox.new()
		b.text = who
		b.button_pressed = names().has(who)
		b.tooltip_text = "Tick to let %s use this page. It's remembered by name." % who
		b.toggled.connect(func(on: bool) -> void: allow(peer, on))
		row.add_child(b)
	if not some:
		l.text = "When friends join, you can let them use this page here."

func spawn(it: Dictionary) -> Node3D:
	if not may_spawn():
		return null
	var what: Variant = it.what
	if what is Callable:
		what = (what as Callable).call()
	if what is String:
		what = load(what)
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	return tools.call("spawn_thing", what) if tools and what != null and not what is bool else null
