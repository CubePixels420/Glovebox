extends Node
# The Glovebox page in the pause menu. Everyone has local settings. The host grants shared tools.

const PANEL := "res://addons/alapok_menu/spawn_panel.gd"
const ID := "glovebox_mods"

var glovebox: Node
var state := {}
var _drawn: Array = []

var rights: Node                     # who may do what, see rights.gd

func _ready() -> void:
	var menu := get_node_or_null(^"/root/Menu")
	if menu == null or not menu.has_method("add_page") or not menu.has_method("add_spawnable"):
		glovebox.say("The game's menu has changed, so there is no Mods page.")
		return
	menu.call("add_page", ID, "Glovebox", page, 16, 1)
	_ahead()
	var net := _net()
	if net:
		net.connect(&"players_changed", _players_changed)
		net.connect(&"session_ended", func(_why: String) -> void:
			_redraw())

# The pictures get ready bit by bit while you play, so opening the page is nothing special.
func _ahead() -> void:
	if DisplayServer.get_name() == "headless":
		return
	await get_tree().create_timer(3.0).timeout
	if plain():
		return
	var i := 0
	while i < glovebox.items.size():
		var it: Dictionary = glovebox.items[i]
		var k := "glovebox " + str(it.label)
		i += 1
		if not Pictures.made.has(k) and it.has("picture"):
			var t := Pictures.from_file(it)
			if t:
				Pictures.made[k] = t
			for n in 5:
				await get_tree().process_frame

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	return _net() != null and bool(_net().call("is_online"))

func _host() -> bool:
	return not _online() or bool(_net().call("is_server"))

func may_spawn() -> bool:
	return rights == null and _host() or rights != null and bool(rights.call("may", "spawn"))

func _lets(right: String) -> bool:
	return rights == null and _host() or rights != null and bool(rights.call("may", right))

func _redraw() -> void:
	get_node(^"/root/Menu").call("refresh_page", ID)

# ---------- who may use it ----------

func _players_changed() -> void:
	if not _online() or not _host():
		return
	# The game says "players changed" every two seconds, when it measures everyone's ping. Only draw again when somebody came or went.
	var now: Array = (_net().get("players") as Dictionary).keys().map(func(p: int) -> String: return "%d %s %s" % [p, _net().call("player_name_of", p), rights != null and glovebox.has_node("Share") and glovebox.get_node("Share").without.has(p)])
	if now != _drawn:
		_drawn = now
		_redraw()

# ---------- the page ----------

# If the game goes down while this page opens, the next start opens it without pictures. A file says that it's opening, and it's gone
# once the page has been up for a while. Then the pictures come back too. A file from an older Glovebox doesn't count.
static var _fell := -1
var _marks := 0

func _opening() -> String:
	return str(glovebox.call("place")).path_join("opening.txt")

func _version() -> String:
	return str((glovebox.get_script() as GDScript).get_script_constant_map().get("VERSION", ""))

func plain() -> bool:
	if _fell < 0:
		_fell = 1 if FileAccess.file_exists(_opening()) and FileAccess.get_file_as_string(_opening()).ends_with(" " + _version()) else 0
		if _fell == 1:
			glovebox.say("The game stopped while this menu was opening last time: %s. So it opens without pictures now." % FileAccess.get_file_as_string(_opening()).strip_edges())
	return _fell == 1

func _mark(what: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var f := FileAccess.open(_opening(), FileAccess.WRITE)
	if f == null:
		return
	f.store_string(what + " " + _version())
	f.close()
	_marks += 1
	var n := _marks
	await get_tree().create_timer(4.0, true, false, true).timeout
	if n == _marks:
		DirAccess.remove_absolute(_opening())
		if _fell == 1:
			_fell = 0
			_ahead()
			_redraw()

func page() -> Control:
	plain()
	var v := VBoxContainer.new()
	v.set_translation_domain(&"glovebox")
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var tabs := ["Spawn", "Tools", "My settings"] if may_spawn() else ["My settings", "Catalog"]
	if _lets("delete") and not may_spawn():
		tabs.insert(0, "Tools")
	if rights and bool(rights.call("any_dev")):
		tabs.insert(tabs.find("My settings"), "Dev")
	if _host() or _lets("teleport"):
		tabs.append("Players")
	if _has_maps():
		tabs.insert(2 if tabs[0] == "Spawn" else 0, "Maps")
	var now := str(state.get("tab", tabs[1] if tabs[0] == "Maps" else tabs[0]))
	if not tabs.has(now):
		now = tabs[0]
	var row := HBoxContainer.new()
	row.name = "Tabs"
	v.add_child(row)
	var body := VBoxContainer.new()
	body.name = "Body"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var group := ButtonGroup.new()
	for t: String in tabs:
		var b := Button.new()
		b.text = t
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = t == now
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			state["tab"] = t
			_show_tab(body, t))
		row.add_child(b)
	_show_tab(body, now)
	var by := Label.new()
	by.name = "By"
	by.text = "Glovebox %s, made by CubePixels420" % _version()
	by.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	by.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	by.modulate.a = 0.55
	by.add_theme_font_size_override("font_size", 13)
	v.add_child(by)
	return v

func _empty(body: Control) -> void:
	for c in body.get_children():
		if c.has_method("remember"):
			c.call("remember")
		body.remove_child(c)
		c.queue_free()

func _show_tab(body: Control, tab: String) -> void:
	_mark(tab)
	_empty(body)
	if tab == "My settings" or tab == "Catalog":
		_guest_content(body, tab == "Catalog")
		return
	if tab == "Dev":
		rights.call("dev_tab", body)
		return
	if tab == "Maps":
		_panel_in(body, tab)
		return
	if tab != "Players" and not may_spawn() and not (tab == "Tools" and _lets("delete")):
		_guest_content(body, false)
		return
	match tab:
		"Spawn":
			_spawn_list(body)
		"Players":
			_people(body)
		"Tools":
			var list: Array = [{ label = "Delete tool", run = start_deleting, about = "Closes the menu. Click anything you look at to delete it." }] if _lets("delete") else []
			if may_spawn():
				list += glovebox.tools
			for p: Dictionary in glovebox.panels if may_spawn() else []:
				if p.tab == "Maps":
					continue
				list.append({ label = p.tab + "...", run = open_panel.bind(body, str(p.tab), "Tools"), about = "" })
			_buttons(body, "Tools", list)

func _note(box: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(label)

func _guest_content(body: Control, catalog: bool) -> void:
	if not may_spawn():
		_note(body, "Your settings are available here. To spawn things and use tools, ask the host to tick them for you on Glovebox > Players.")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	body.add_child(scroll)
	var rows := LocalRows.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	if catalog:
		_note(rows, "Items from your installed mods")
		for item: Dictionary in glovebox.items:
			var entry := Label.new()
			entry.text = str(item.label)
			entry.tooltip_text = str(item.about)
			entry.mouse_filter = Control.MOUSE_FILTER_PASS
			entry.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rows.add_child(entry)
		if glovebox.items.is_empty():
			_note(rows, "No installed mods add items.")
		return
	var settings := get_node_or_null(^"/root/Settings")
	var path := "res://addons/alapok_menu/setting_row.gd"
	if not settings or not settings.has_method("get_page_defs") or not ResourceLoader.exists(path):
		_note(rows, "Open Settings > Glovebox to change your preferences.")
		return
	var row_script := load(path) as GDScript
	var heading := ""
	for def: Variant in settings.call("get_page_defs", "Glovebox", false):
		if not def is Object or not "key" in def or str(def.key).begins_with("glovebox/kept"):
			continue
		if "group" in def and str(def.group) != heading:
			heading = str(def.group)
			rows.add_child(HSeparator.new())
			_note(rows, heading)
		var control := row_script.new(def, true) as Control
		rows.add_child(control)
		roomy(control, def)
		rows.by_key[str(def.key)] = control
	if rows.by_key.is_empty():
		_note(rows, "No installed mods have settings.")
	elif settings.has_signal("changed"):
		settings.connect("changed", rows.sync_value)

# On a narrow page the game squeezes these until the words are gone. They get the room they need.
static func roomy(row: Control, def: Object) -> void:
	var input: Variant = row.get("input")
	var three: Variant = row.get("choice_buttons")
	if three is Array and three.size() == 3 and row.get("_segmented") != true and three[1] is Button and "options" in def:
		var b := three[1] as Button
		var font := b.get_theme_font(&"font")
		var widest := 60.0
		for o: Variant in def.get("options"):
			for t: String in [str(o), b.tr(str(o))]:
				widest = maxf(widest, font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size(&"font_size")).x)
		b.custom_minimum_size.x = ceilf(widest) + 44.0
	elif input is HBoxContainer and input.get_child_count() > 1 and input.get_child(0) is Slider:
		(input.get_child(0) as Control).custom_minimum_size.x = 170.0

class LocalRows extends VBoxContainer:
	var by_key := {}

	func sync_value(key: String, value: Variant) -> void:
		var row := by_key.get(key) as Control
		if is_instance_valid(row) and row.has_method("update"):
			row.call("update", value)

# The settings of something, with a way back to where you were.
func open_panel(body: Control, title: String, from: String) -> void:
	_empty(body)
	var top := HBoxContainer.new()
	var back := Button.new()
	back.text = "< Back"
	back.pressed.connect(_show_tab.bind(body, from))
	top.add_child(back)
	var l := Label.new()
	l.text = title
	top.add_child(l)
	body.add_child(top)
	_panel_in(body, title)

# The maps have a tab of their own, and everybody may go there.
func _has_maps() -> bool:
	return glovebox.panels.any(func(p: Dictionary) -> bool: return p.tab == "Maps")

func _panel_in(body: Control, title: String) -> void:
	# A long one, like the saved cars, runs off the page without this.
	var scroll := ScrollContainer.new()
	scroll.name = "PanelScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	body.add_child(scroll)
	var all := VBoxContainer.new()
	all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	all.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(all)
	for p: Dictionary in glovebox.panels:
		if p.tab == title:
			var extra: Variant = (p.make as Callable).call()
			if extra is Control:
				(extra as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
				all.add_child(extra)

func _buttons(to: Control, name_: String, list: Array) -> void:
	var row := HFlowContainer.new()
	row.name = name_
	to.add_child(row)
	for t: Dictionary in list:
		var b := Button.new()
		b.text = t.label
		b.tooltip_text = t.about
		b.pressed.connect(t.run if t.has("run") else spawn.bind(t))
		row.add_child(b)

# The versions of the game's spawn list that this has been tried with. It gets our things through Tap, so it has to ask for nothing that
# Tap doesn't have: in the finished game that isn't an error, it takes the whole game down. With any other version we show a list of our own.
const KNOWN := ["03d3e603026ca8ac9f8b93567119dbf4", "305863fc4b28c36d1354632dcffaf8af"]
static var _known := -1
func _knows_the_list() -> bool:
	if _known < 0:
		var file := PANEL + "c"
		_known = 1 if not FileAccess.file_exists(file) or KNOWN.has(FileAccess.get_md5(file)) else 0
		if _known == 0:
			glovebox.say("The game's spawn list is new (%s), so Glovebox shows its own until it's been updated." % FileAccess.get_md5(file))
	return _known == 1

func _spawn_list(v: Control) -> void:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	if tools == null:
		return
	if not _knows_the_list():
		v.add_child(SimpleList.new(self, state))
		return
	if ResourceLoader.exists(PANEL):
		var tap := Tap.new()
		tap.tools = tools
		tap.glovebox = glovebox
		tap.icons = Pictures.new()
		tap.icons.set("none", plain())
		tap.icons.set("game", tools.get("icons"))
		tap.add_child(tap.icons)
		tap.open = func(item: Dictionary) -> void:
			if (item.first as Callable).is_valid():
				(item.first as Callable).call()
			open_panel(v, item.settings, "Spawn")
		var list: Control = (load(PANEL) as GDScript).new(tap, state)
		list.add_child(tap)
		tap.list = list
		list.ready.connect(_more_filters.bind(list, tap))
		v.add_child(list)

# Weapons and Modded, beside the game's own All, NPC, Vehicles...
func _more_filters(list: Control, tap: Tap) -> void:
	var row: Variant = list.get("_filters")
	if not row is Container or (row as Container).get_child_count() == 0 or not list.has_method("_fill"):
		return
	var first := (row as Container).get_child(0) as Button
	for other: Node in (row as Container).get_children():
		(other as Button).pressed.connect(func() -> void:
			state.erase("only")
			if tap.only != "":
				tap.only = ""
				list.call("_fill"))
	for e: Array in [["Weapons", "weapon", "Guns, ammo and things to hit with"], ["Modded", "modded", "What Glovebox and your mods add"]]:
		var b := first.duplicate(0) as Button
		b.name = e[0]
		b.text = e[0]
		b.tooltip_text = e[2]
		b.button_pressed = false       # the copy comes with the first one's state
		b.button_group = first.button_group
		var show_them := func() -> void:
			tap.only = e[1]
			state["only"] = e[1]
			list.set("_category", "")
			list.call("_fill")
		b.pressed.connect(show_them)
		(row as Container).add_child(b)
		if state.get("only", "") == e[1]:
			b.button_pressed = true
			show_them.call()

func _people(v: Control) -> void:
	if _online() and _lets("teleport"):
		_go_list(v)
	if not _host() or rights == null:
		return
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	v.add_child(scroll)
	var all := VBoxContainer.new()
	all.name = "People"
	all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(all)
	rights.call("people", all)

# A button for everybody else in the game that takes you to them.
func _go_list(v: Control) -> void:
	var row := HFlowContainer.new()
	row.name = "GoTo"
	v.add_child(row)
	var l := Label.new()
	l.text = "Teleport to:"
	row.add_child(l)
	var me := int(_net().call("my_id"))
	for peer: int in _net().get("players"):
		if peer == me:
			continue
		var b := Button.new()
		b.text = str(_net().call("player_name_of", peer))
		b.tooltip_text = "Takes you to them. If they're driving, you get in when there's a free seat."
		b.pressed.connect(go_to.bind(peer))
		row.add_child(b)
	row.visible = row.get_child_count() > 1

func go_to(peer: int) -> void:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var places: Node = tools.get("places") if tools else null
	var who: Variant = _net().call("player_node", peer) if _online() and _lets("teleport") else null
	var me: Variant = tools.call("find_player") if tools else null
	if places == null or not is_instance_valid(who) or not is_instance_valid(me) or who == me:
		get_node(^"/root/Core").call("toast", "Couldn't find them.")
		return
	get_node(^"/root/Menu").call("close")
	await places.call("go_to_player", who)
	if not is_instance_valid(who) or not is_instance_valid(me):
		return
	# Somebody who's driving would be gone before you could get in.
	var car: Variant = who.get("seat")
	while car is Node and not (car as Node).has_method("request_seat"):
		car = (car as Node).get_parent()
	if is_instance_valid(car) and car is RigidBody3D and (car as RigidBody3D).linear_velocity.length() > 1.5:
		await get_tree().physics_frame
		if bool(places.call("go_inside", car)):
			return
	# Far away the ground may not be there yet. You stay up until it is.
	var at := FloatingOrigin.to_world_of(me, (me as Node3D).global_position)
	for i in 300:
		await get_tree().physics_frame
		if not is_instance_valid(me) or is_instance_valid(me.get("seat")):
			return
		var on := FloatingOrigin.to_local_of(me, at)
		var q := PhysicsRayQueryParameters3D.create(on + Vector3.UP * 1.5, on + Vector3.DOWN * 4.0, Layers.WORLD | Layers.VEHICLES)
		if not (me as Node3D).get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			return
		me.call("teleport", on)

func spawn(it: Dictionary) -> Node3D:
	if not may_spawn():
		return null
	var what: Variant = resolve(it.what)
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	if tools == null or what == null or what is bool:
		return null
	var made := make(what)
	glovebox.spawned.emit(made)
	return made

# Spawns it where you look. In somebody else's game the host is asked to, and he checks that you may.
func make(what: Variant) -> Node3D:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var path: String = what.resource_path if what is PackedScene else str(what.scene.resource_path if what.scene is PackedScene else what.scene) if what is Dictionary else ""
	if not bool(rights.call("room_for", multiplayer.get_unique_id(), path, true)):
		return null
	if _host() or path == "":
		return tools.call("spawn_thing", what)
	var data: Dictionary = (what.get("data", {}) as Dictionary).duplicate(true) if what is Dictionary else {}
	var node := (load(path) as PackedScene).instantiate() as Node3D
	if node.has_method("setup"):
		node.call("setup", data)
	if "wear_seed" in node:
		data["wear_seed"] = randi() % 1000000
	var cam := get_viewport().get_camera_3d()
	var ahead := -cam.global_basis.z
	var at := cam.global_position + ahead * 3.0
	var hit: Dictionary = tools.call("aim")
	if not hit.is_empty():
		at = hit.position + hit.normal * (float(tools.call("_radius_of", node)) + 0.05)
	node.free()
	_ask.rpc_id(1, path, at, _net().call("origin_m"), Quaternion(Vector3.UP, atan2(-ahead.x, -ahead.z)), data)
	return null

@rpc("any_peer", "call_remote", "reliable")
func _ask(path: String, at: Vector3, origin: Vector3i, turn: Quaternion, data: Dictionary) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not _online() or not _host() or not bool(rights.call("lets", peer, "spawn")) or not path.begins_with("res://") or not ResourceLoader.exists(path) or not load(path) is PackedScene or not at.is_finite() or not turn.is_normalized() or not bool(rights.call("room_for", peer, path, true)):
		return
	var net := _net()
	var hosts: Variant = net.get("_host_owned")
	net.call("spawn", path, Transform3D(Basis(turn), net.call("from_net", at, origin)), 1 if hosts is Dictionary and hosts.has(path) else peer, data)

static func resolve(what: Variant) -> Variant:
	if what is Callable:
		what = (what as Callable).call()
	return load(what) if what is String else what

# Stands between the game's list and its tools: adds our own things, the settings icons, and tells mods what gets spawned.
class Tap extends Node:
	const PLACES := { "Vehicle parts": "car parts", "Vehicles": "vehicles", "Weapons": "weapons", "NPC": "creatures" }
	var tools: Node
	var icons: Node
	var glovebox: Node
	var list: Control
	var open: Callable
	var only := ""       # show just the things whose category has this in it
	var ours := {}       # what the list shows under a button -> our item
	var _done := {}

	func all_spawnables() -> Array:
		ours.clear()
		var all: Array = (tools.call("all_spawnables") as Array).duplicate()
		var mine := []
		for it: Dictionary in glovebox.items:
			var cat := _kind(it)
			mine.append({ label = it.label, what = { glovebox = it.label }, category = cat, words = it.about + " " + _said(it.label), own = it })
			ours["%s (%s)" % [it.label, cat]] = it
		all = mine + all
		return all if only == "" else all.filter(func(s: Dictionary) -> bool: return str(s.category).to_lower().contains(only))

	static func _kind(it: Dictionary) -> String:
		return "Modded " + str(PLACES.get(it.group, "")) if it.group != "" else "Modded"

	# So the search finds it by its name in the other language too.
	func _said(label: String) -> String:
		var l := glovebox.get_node_or_null(^"Lang")
		return str(l.call("read", label)) if l else ""

	# What the list wants to know and we don't: the game's own tools do.
	func _get(p: StringName) -> Variant:
		return tools.get(p) if is_instance_valid(tools) and p in tools else null

	static func _ours(s: Dictionary) -> bool:
		return s.has("own") or s.get("what") is Dictionary and (s.what as Dictionary).has("glovebox")

	func key_of(s: Dictionary) -> String:
		return "%s|%s" % [s.label, s.category]

	func options_of(s: Dictionary, picked := {}) -> Array:
		return tools.call("options_of", s, picked) if not _ours(s) and tools.has_method("options_of") else []

	func valid_picks(s: Dictionary, picked: Dictionary) -> Dictionary:
		return tools.call("valid_picks", s, picked) if not _ours(s) and tools.has_method("valid_picks") else {}

	func values_of(o: Dictionary) -> Array:
		return tools.call("values_of", o) if tools.has_method("values_of") else []

	func with_picks(s: Dictionary, picked: Dictionary) -> Variant:
		return tools.call("with_picks", s, picked) if not _ours(s) and tools.has_method("with_picks") else s.what

	func aim(far := 200.0) -> Dictionary:
		return tools.call("aim", far)

	func recent_spawnables() -> Array:
		var by := {}
		for s: Dictionary in all_spawnables():
			by[key_of(s)] = s
		var keys: Variant = get_node(^"/root/Settings").call("get_value", "dev/recent_spawns", [])
		return (keys as Array).filter(func(k: Variant) -> bool: return by.has(k)).map(func(k: Variant) -> Dictionary: return by[k]) if keys is Array else []

	func spawn_thing(what: Variant, picked := {}) -> Node3D:
		if what is Dictionary and what.has("glovebox"):
			for it: Dictionary in glovebox.items:
				if it.label == what.glovebox:
					if tools.has_method("_remember_spawn"):
						tools.call("_remember_spawn", { label = it.label, category = _kind(it) })
					return glovebox.get_node("ModMenu").call("spawn", it)
			return null
		if tools.has_method("with_picks") and tools.has_method("_entry_of"):
			var s: Dictionary = tools.call("_entry_of", what)
			if not s.is_empty():
				tools.call("_remember_spawn", s)
				what = tools.call("with_picks", s, picked)
		var made: Node3D = glovebox.get_node("ModMenu").call("make", what)
		glovebox.spawned.emit(made)
		return made

	# The list makes its buttons a few at a time. Each one that has settings gets an icon in its corner.
	func _process(_dt: float) -> void:
		var grid: Variant = list.get("_grid") if is_instance_valid(list) else null
		if not grid is Control:
			return
		for b in (grid as Control).get_children():
			if b is Button and not b.has_meta(&"glovebox"):
				b.set_meta(&"glovebox", true)
				var it: Dictionary = ours.get(b.tooltip_text, {})
				if it.is_empty() and b.tooltip_text.contains("ehicles") and str(list.get_script().call("group_of", { label = b.text, category = b.tooltip_text.get_slice("(", b.tooltip_text.get_slice_count("(") - 1) })) == "Vehicles":
					it = glovebox.get_meta(&"for_vehicles", {})
				elif not it.is_empty() and it.about != "":
					b.tooltip_text = it.about
				if str(it.get("settings", "")) != "":
					_gear(b, it)

	func _gear(b: Button, it: Dictionary) -> void:
		var g := Gear.new()
		g.tooltip_text = "Settings: " + str(it.settings)
		g.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		g.offset_left = -34
		g.offset_top = -34
		g.offset_right = -4
		g.offset_bottom = -4
		g.pressed.connect(func() -> void: open.call(it))
		b.add_child(g)

	func undo() -> String:
		return tools.call("undo")

	func delete_aimed(quiet := false) -> bool:
		return tools.call("delete_aimed", quiet)

	func clear_spawned() -> int:
		return tools.call("clear_spawned")

	func remove_all() -> int:
		return tools.call("remove_all")

# A plain list of everything there is to spawn, for when the game's own has changed. It needs nothing from the game but the things themselves.
class SimpleList extends VBoxContainer:
	const KINDS := [["All", ""], ["NPC", "npc creature animal people human"], ["Vehicles", "vehicles"], ["Vehicle parts", "part"], ["Weapons", "weapon"], ["Modded", "modded"]]
	var page: Node
	var state: Dictionary
	var tap: Tap
	var _grid: GridContainer
	var _search: LineEdit
	var _todo: Array = []
	var _by := {}

	func _init(p: Node, st: Dictionary) -> void:
		page = p
		state = st
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL

	func _ready() -> void:
		tap = Tap.new()
		tap.tools = get_node(^"/root/Menu").get("dev_tools")
		tap.glovebox = page.glovebox
		tap.icons = Pictures.new()
		tap.icons.none = page.plain()
		tap.icons.icon_ready.connect(func(k: String, t: Texture2D) -> void:
			if is_instance_valid(_by.get(k)):
				_by[k].icon = t)
		tap.add_child(tap.icons)
		add_child(tap)
		_search = LineEdit.new()
		_search.placeholder_text = "Search"
		_search.clear_button_enabled = true
		_search.text = str(state.get("search", ""))
		_search.text_changed.connect(func(_t: String) -> void: _fill())
		add_child(_search)
		var row := HFlowContainer.new()
		add_child(row)
		var group := ButtonGroup.new()
		for k: Array in KINDS:
			var b := Button.new()
			b.text = k[0]
			b.toggle_mode = true
			b.button_group = group
			b.button_pressed = k[0] == str(state.get("kind", "All"))
			b.pressed.connect(func() -> void:
				state["kind"] = k[0]
				_fill())
			row.add_child(b)
		var sc := ScrollContainer.new()
		sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.follow_focus = true
		sc.custom_minimum_size.y = 220
		add_child(sc)
		_grid = GridContainer.new()
		_grid.columns = 4
		_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(_grid)
		_fill()

	func remember() -> void:
		state["search"] = _search.text

	func _fill() -> void:
		for c in _grid.get_children():
			_grid.remove_child(c)
			c.queue_free()
		_by.clear()
		var words := _search.text.to_lower().split(" ", false)
		var want := ""
		for k: Array in KINDS:
			if k[0] == str(state.get("kind", "All")):
				want = k[1]
		_todo = tap.all_spawnables().filter(func(s: Dictionary) -> bool:
			var cat := str(s.category).to_lower()
			if want != "" and not Array(want.split(" ")).any(func(w: String) -> bool: return cat.contains(w)):
				return false
			var text := ("%s %s %s" % [s.label, s.category, s.get("words", "")]).to_lower()
			return not Array(words).any(func(w: String) -> bool: return not text.contains(w)))

	func _process(_dt: float) -> void:
		for i in mini(_todo.size(), 12):
			var s: Dictionary = _todo.pop_front()
			var b := Button.new()
			b.text = s.label
			b.tooltip_text = str(s.own.about) if s.has("own") and str(s.own.about) != "" else str(s.label)
			b.custom_minimum_size = Vector2(84, 100)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			b.expand_icon = true
			b.clip_text = true
			b.add_theme_font_size_override(&"font_size", 12)
			b.pressed.connect(func() -> void: tap.spawn_thing(s.what))
			_grid.add_child(b)
			if s.has("own"):         # the game's own pictures are the game's own affair
				_by[tap.icons.key_of(s)] = b
				b.icon = tap.icons.icon_for(s)
				if str(s.own.get("settings", "")) != "":
					tap.open = func(item: Dictionary) -> void:
						if (item.first as Callable).is_valid():
							(item.first as Callable).call()
						page.open_panel(get_parent(), item.settings, "Spawn")
					tap._gear(b, s.own)

# A cog. Drawn, so it's sharp at any size.
class Gear extends Button:
	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		var hot := is_hovered()
		draw_circle(c, r, Color(0.1, 0.12, 0.16, 0.92))
		var pts := PackedVector2Array()
		for i in 48:
			var k := fmod(i, 6.0)
			pts.append(c + Vector2.from_angle(TAU * i / 48.0) * r * (0.76 if k >= 1.0 and k <= 3.0 else 0.56))
		draw_colored_polygon(pts, Color(1.0, 0.62, 0.12) if hot else Color(0.93, 0.92, 0.88))
		draw_circle(c, r * 0.25, Color(0.1, 0.12, 0.16))

# Pictures of our own things for the list. The game only has pictures of its own.
class Pictures extends Node:
	signal icon_ready(key: String, texture: Texture2D)
	static var made := {}
	var game: Node
	var none := false
	var todo: Array = []
	var busy := false

	func _ready() -> void:
		if is_instance_valid(game) and game.has_signal(&"icon_ready"):
			game.connect(&"icon_ready", func(k: String, t: Texture2D) -> void: icon_ready.emit(k, t))

	func key_of(s: Dictionary) -> String:
		return "glovebox " + str(s.label) if s.has("own") else str(game.call("key_of", s))

	func icon_for(s: Dictionary) -> Texture2D:
		if none:
			return null
		if not s.has("own"):
			return game.call("icon_for", s)
		var k := key_of(s)
		if not made.has(k) and not todo.any(func(e: Array) -> bool: return e[0] == k):
			todo.append([k, s.own])
		return made.get(k)

	# One in a frame. All of them at once, while the game is still loading its own things, was too much for some computers.
	static func from_file(it: Dictionary) -> Texture2D:
		if not it.has("picture") or not FileAccess.file_exists(it.picture):
			return null
		var img := Image.new()
		if img.load_png_from_buffer(FileAccess.get_file_as_bytes(it.picture)) != OK:
			return null
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img)

	func _process(_dt: float) -> void:
		if busy or todo.is_empty() or DisplayServer.get_name() == "headless":
			return
		busy = true
		var e: Array = todo.pop_front()
		if made.has(e[0]):
			icon_ready.emit(e[0], made[e[0]])
			busy = false
			return
		var t: Texture2D = from_file(e[1])
		if t == null:
			t = await _picture(e[1])
		if t:
			made[e[0]] = t
			icon_ready.emit(e[0], t)
		busy = false

	func _picture(it: Dictionary) -> Texture2D:
		var what: Variant = get_script_menu().resolve(it.what)
		var thing := Node3D.new()
		if what is Dictionary and what.get("data") is Dictionary and str(what.data.get("source", "")).begins_with("maker:"):
			VehicleMount.dress_maker(thing, what.data.source, AABB())
		elif what is PackedScene:
			thing.free()
			var n: Node = (what as PackedScene).instantiate()
			if not n is Node3D or n is PhysicsBody3D:
				n.free()       # a real car or creature would start living in the picture
				return null
			thing = n
		var box := VehicleMount._bounds_in(thing, thing, [])
		if box.size.length() < 0.001:
			thing.free()
			return null
		var vp := SubViewport.new()
		vp.size = Vector2i(192, 192)
		vp.own_world_3d = true
		vp.transparent_bg = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(vp)
		vp.add_child(thing)
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0, 0, 0, 0)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.85, 0.88, 0.95)
		env.ambient_light_energy = 0.9
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-45, 40, 0)
		sun.light_energy = 1.6
		vp.add_child(sun)
		var cam := Camera3D.new()
		cam.environment = env
		cam.fov = 28
		vp.add_child(cam)
		var from := Vector3(1.0, 0.55, 0.8).normalized()
		cam.position = box.get_center() + from * box.size.length() * 0.5 / sin(deg_to_rad(14.0)) * 1.02
		cam.look_at(box.get_center())
		cam.current = true
		for i in 3:
			await RenderingServer.frame_post_draw
		if not is_instance_valid(vp) or not vp.is_inside_tree():
			return null
		var img := vp.get_texture().get_image()
		vp.queue_free()
		return ImageTexture.create_from_image(img) if img and not img.is_empty() else null

	static func get_script_menu() -> GDScript:
		return load("res://glovebox/menu.gd")

# ---------- the delete tool ----------

const REACH := 40.0
var deleting := false
var sign_: CanvasLayer
var note: Label

func start_deleting() -> void:
	if not _lets("delete"):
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
	if not _lets("delete"):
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
