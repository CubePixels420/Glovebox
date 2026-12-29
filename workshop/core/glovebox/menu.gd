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
	var more := HFlowContainer.new()
	more.name = "Tools"
	v.add_child(more)
	for t: Dictionary in [{ label = "Delete tool", run = start_deleting, about = "Closes the menu. Click anything you look at to delete it." }] + glovebox.tools:
		var b := Button.new()
		b.text = t.label
		b.tooltip_text = t.about
		b.pressed.connect(t.run)
		more.add_child(b)
	for make: Callable in glovebox.panels:
		var extra: Variant = make.call()
		if extra is Control:
			v.add_child(extra)
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	if tools and ResourceLoader.exists(PANEL):
		var tap := Tap.new()
		tap.tools = tools
		tap.icons = tools.get("icons")
		tap.glovebox = glovebox
		var list: Control = (load(PANEL) as GDScript).new(tap, state)
		list.add_child(tap)
		list.ready.connect(_weapons_tab.bind(list, tap))
		v.add_child(list)
	return v

# A Weapons button beside the game's own All, NPC, Vehicles...
func _weapons_tab(list: Control, tap: Tap) -> void:
	var row: Variant = list.get("_filters")
	if not row is Container or (row as Container).get_child_count() == 0 or not list.has_method("_fill"):
		return
	var first := (row as Container).get_child(0) as Button
	var b := first.duplicate(0) as Button
	b.name = "Weapons"
	b.text = "Weapons"
	b.tooltip_text = "Guns, ammo and things to hit with"
	b.button_group = first.button_group
	for other: Node in (row as Container).get_children():
		(other as Button).pressed.connect(func() -> void:
			if tap.only != "":
				tap.only = ""
				state.erase("weapons")
				list.call("_fill"))
	var show_them := func() -> void:
		tap.only = "weapon"
		state["weapons"] = true
		list.set("_category", "")
		list.call("_fill")
	b.pressed.connect(show_them)
	(row as Container).add_child(b)
	if state.has("weapons"):
		b.set_pressed_no_signal(true)
		show_them.call()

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
	if tools == null or what == null or what is bool:
		return null
	var made: Node3D = tools.call("spawn_thing", what)
	glovebox.spawned.emit(made)
	return made

# Stands between the game's list and its tools, so that mods hear about what gets spawned.
class Tap extends Node:
	var tools: Node
	var icons: Node
	var glovebox: Node
	var only := ""       # show just the things whose group has this in its name

	func all_spawnables() -> Array:
		var all: Array = tools.call("all_spawnables")
		return all if only == "" else all.filter(func(s: Dictionary) -> bool: return str(s.category).to_lower().contains(only))

	func spawn_thing(what: Variant) -> Node3D:
		var made: Node3D = tools.call("spawn_thing", what)
		glovebox.spawned.emit(made)
		return made

	func undo() -> String:
		return tools.call("undo")

	func delete_aimed(quiet := false) -> bool:
		return tools.call("delete_aimed", quiet)

	func clear_spawned() -> int:
		return tools.call("clear_spawned")

	func remove_all() -> int:
		return tools.call("remove_all")

# ---------- the delete tool ----------

const REACH := 40.0
var deleting := false
var sign_: CanvasLayer
var note: Label

func start_deleting() -> void:
	if not may_spawn():
		return
	deleting = true
	if sign_ == null:
		sign_ = CanvasLayer.new()
		sign_.layer = 60
		note = Label.new()
		note.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		note.grow_horizontal = Control.GROW_DIRECTION_BOTH
		note.offset_top = -150.0
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note.add_theme_font_size_override("font_size", 22)
		note.add_theme_color_override("font_color", Color(1.0, 0.62, 0.12))
		note.add_theme_color_override("font_outline_color", Color.BLACK)
		note.add_theme_constant_override("outline_size", 6)
		sign_.add_child(note)
		add_child(sign_)
	sign_.visible = true
	get_node(^"/root/Menu").call("close")

func stop_deleting() -> void:
	deleting = false
	if sign_:
		sign_.visible = false

# What a click would delete: a car, a part, an item or a creature. Never a player, or a car with someone in it.
func aimed() -> Node:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var hit: Dictionary = tools.call("aim", REACH) if tools else {}
	var n: Node = hit.get("collider")
	while n and not n is RigidBody3D and not n is CharacterBody3D and not n.is_in_group(&"alapok_spawned"):
		if n.get("vehicle") is RigidBody3D:
			n = n.get("vehicle")
			break
		n = n.get_parent()
	if n == null or n == get_tree().current_scene or n.is_queued_for_deletion() or n.is_in_group(&"player") or n.is_in_group(&"net_players"):
		return null
	return n

static func taken(n: Node) -> bool:
	var who: Variant = n.get("occupants")
	return who is Array and (who as Array).any(func(p: Variant) -> bool: return is_instance_valid(p))

static func name_of(n: Node) -> String:
	var names := "res://addons/tld_items/tld_item_names.gd"
	if n.is_in_group(&"vehicle"):
		return "this car"
	return str((load(names) as GDScript).call("of", n)).to_lower() if ResourceLoader.exists(names) else str(n.name)

func _process(_dt: float) -> void:
	if not deleting:
		return
	if not may_spawn():
		stop_deleting()
		return
	var n := aimed()
	var what := "Look at something to delete it"
	if n:
		what = "Someone is sitting in this car" if taken(n) else "Left-click: delete " + name_of(n)
	note.text = what + "\nZ: bring the last one back     Right-click: put the tool away"

func _input(event: InputEvent) -> void:
	if not deleting or not get_node(^"/root/Core").call("mouse_should_be_captured"):
		return
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		get_viewport().set_input_as_handled()
		if not event.pressed:
			return
		if event.button_index == MOUSE_BUTTON_RIGHT:
			stop_deleting()
			return
		var n := aimed()
		if n and not taken(n):
			tools.call("_remember_delete", n)
			tools.call("_remove", n)
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_Z:
		get_viewport().set_input_as_handled()
		get_node(^"/root/Core").call("toast", str(tools.call("undo")))
