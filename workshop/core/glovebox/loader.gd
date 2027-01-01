extends Node
# Glovebox for The Long Drive (new-test). It starts with the game, loads the mods in glovebox/mods and tells them about every car.

const VERSION := "1.8.85"
# Something was spawned from the Mods page. It's null when the host still has to make it.
signal spawned(node: Node)

const CARS := ["tld_car.gd", "car01_vehicle.gd", "car01e_vehicle.gd"]
const NEEDS := ["res://addons/alapok_vehicle/vehicle.gd", "res://addons/alapok_vehicle/vehicle_mount.gd", "res://addons/alapok_vehicle/vehicle_opening.gd", "res://addons/alapok_character/usable.gd", "res://addons/tld_items/tld_car.gd"]
const PAGE := "Glovebox"

var home := ""
var items: Array[Dictionary] = []   # buttons on the Mods page: { label, what, about }
var tools: Array[Dictionary] = []   # buttons on the Mods page that do something: { label, run, about }
var panels: Array[Dictionary] = []  # extra tabs on the Mods page: { make, tab }
var mods: Array[Node] = []
var told := {}
var _groups := [""]                 # headings on the settings page, in order
var _count := {}
var _loading := ""                  # heading for the mod that's being loaded

func _ready() -> void:
	name = &"Glovebox"
	home = (get_script() as Script).resource_path.get_base_dir()
	# It belongs in its own folder, where the app puts it and keeps it up to date. As a mod of another mod loader it stays off.
	if ProjectSettings.get_setting("glovebox/packed", false) == true:
		say("Glovebox doesn't run as a mod in another mod loader. Get the Glovebox app instead: your other mods work next to it.")
		_tell_them()
		return
	var f := FileAccess.open(place().path_join("log.txt"), FileAccess.WRITE)
	if f:
		f.close()
	say("Glovebox %s on %s %s" % [VERSION, ProjectSettings.get_setting("application/config/name", "?"), ProjectSettings.get_setting("application/config/version", "?")])
	for p: String in NEEDS:
		if not ResourceLoader.exists(p):
			say("This game version is missing %s, so Glovebox stays off." % p)
			return
	var words := load(home.path_join("lang.gd")) as GDScript
	if words and words.can_instantiate():
		var n: Node = words.new()
		n.name = "Lang"
		n.set("glovebox", self)
		add_child(n)
	_mods()
	for part: String in ["rights.gd", "menu.gd", "steady.gd", "feet.gd", "share.gd", "lend.gd", "tags.gd", "hold.gd", "keep.gd", "count.gd", "applink.gd", "far.gd", "sign.gd", "self.gd"]:
		var scr := load(home.path_join(part)) as GDScript
		if scr and scr.can_instantiate():
			var n: Node = scr.new()
			n.set("glovebox", self)
			if part == "menu.gd":
				n.set("rights", get_node_or_null(^"Rights"))
			n.name = { "menu.gd": "ModMenu", "steady.gd": "Steady", "feet.gd": "Feet", "share.gd": "Share", "rights.gd": "Rights", "lend.gd": "Lend", "tags.gd": "Tags", "hold.gd": "Hold", "keep.gd": "Keep", "count.gd": "Count", "applink.gd": "AppLink", "far.gd": "Far", "sign.gd": "Sign", "self.gd": "Self" }[part]
			add_child(n)
		else:
			say("%s didn't load. Everything else still works." % part)
	get_tree().node_added.connect(_added)
	say("Ready.")

# Where it may write.
func place() -> String:
	return home

func _tell_them() -> void:
	await get_tree().create_timer(6.0).timeout
	var core := get_node_or_null(^"/root/Core")
	if core and core.has_method("toast"):
		core.call("toast", tr("Glovebox only runs from its own app. Get it at github.com/CubePixels420/Glovebox. Your other mods work next to it."))

# ---------- mods: glovebox/mods/<name>/mod.gd ----------

func _mods() -> void:
	var names := {}
	for d: String in [ProjectSettings.globalize_path(home), OS.get_executable_path().get_base_dir().path_join("glovebox"), home]:
		if not DirAccess.dir_exists_absolute(d.path_join("mods")) or d == home and not names.is_empty():
			continue
		for n in DirAccess.get_directories_at(d.path_join("mods")):
			names[n] = true
	var list := names.keys()
	list.sort()
	for n: String in list:
		add_mod(n)

# Loads one mod. Also used while playing, when a game you join has a mod you didn't have yet.
func add_mod(n: String) -> bool:
	var folder := home.path_join("mods").path_join(n)
	var path := folder.path_join("mod.gd")
	if not FileAccess.file_exists(path):
		say("Mod %s has no mod.gd, so it was skipped." % n)
		return false
	var scr := load(path) as GDScript
	var m: Variant = scr.new() if scr and scr.can_instantiate() else null
	if not m is Node:
		say("Mod %s has a mistake in it and didn't load." % n)
		return false
	m.name = n
	if "glovebox" in m:
		m.set("glovebox", self)
	mods.append(m)
	_loading = "" if _part(folder) else "Mods"
	add_child(m)
	_loading = ""
	say("Mod %s loaded." % n)
	return true

# What a mod.txt says: name, version, part and so on.
static func about(folder: String) -> Dictionary:
	var out := {}
	for l in FileAccess.get_file_as_string(folder.path_join("mod.txt")).split("\n"):
		if l.contains("="):
			out[l.get_slice("=", 0).strip_edges()] = l.substr(l.find("=") + 1).strip_edges()
	return out

# Glovebox's own features say part=yes in their mod.txt. Everything else is an extra mod.
static func _part(folder: String) -> bool:
	return FileAccess.get_file_as_string(folder.path_join("mod.txt")).contains("part=yes")

# Everything is on the one Glovebox page of the game's settings, under headings.
func _info(page: String, label: String, about: String) -> Dictionary:
	var g := page if page != PAGE else _loading
	if not _groups.has(g):
		_groups.append(g)
	var at := 900 if g == "Mods" else _groups.find(g) * 50
	_count[g] = int(_count.get(g, 0)) + 1
	return { page = PAGE, group = g, label = label, tooltip = about, order = at + _count[g] }

# A button on the Mods page. `what` is a scene, its path, { scene, data }, or a function that returns one of those.
# `group` also puts it in one of the game's own groups: "Vehicle parts", "Vehicles", "Weapons" or "NPC". It's always under Modded.
# Add `picture` to the item (a .png in your mod's folder) if you want one of your own in the list.
# `settings` is the name of a panel: the thing gets a settings icon that opens it. `first` runs just before it opens.
func add_item(label: String, what: Variant, about := "", group := "", settings := "", first := Callable()) -> void:
	items.append({ label = label, what = what, about = about, group = group, settings = settings, first = first })

# A button on the Mods page that runs a function instead of spawning something.
func add_tool(label: String, run: Callable, about := "") -> void:
	tools.append({ label = label, run = run, about = about })

# Controls of your own. They open from a button on the Tools tab, and from the settings icon of things that name this panel.
func add_panel(make: Callable, tab := "More") -> void:
	panels.append({ make = make, tab = tab })

# Remembers something of yours until the next time you play.
func keep(key: String, value: Variant) -> void:
	var st := get_node_or_null(^"/root/Settings")
	if st:
		st.call("set_value", "glovebox/kept/" + key, value)

func kept(key: String, otherwise: Variant) -> Variant:
	var st := get_node_or_null(^"/root/Settings")
	if st == null or not st.has_method("define"):
		return otherwise
	st.call("define", "glovebox/kept/" + key, otherwise, { hidden = true })
	var v: Variant = st.call("get_value", "glovebox/kept/" + key, otherwise)
	return v if typeof(v) == typeof(otherwise) else otherwise

# A setting with several choices. `changed` is called with the number of the chosen one. `page` is a heading on the Glovebox page.
func add_choice(key: String, label: String, about: String, choices: Array, chosen: int, changed: Callable, page := PAGE) -> void:
	var st := get_node_or_null(^"/root/Settings")
	if st == null or not st.has_method("define") or not st.has_method("bind"):
		changed.call(chosen)
		return
	st.call("define", "glovebox/" + key, chosen, _info(page, label, about).merged({ options = choices }))
	st.call("bind", "glovebox/" + key, func(v: Variant) -> void: changed.call(int(v)))

# A slider. `changed` is called with the number now and whenever it moves.
func add_slider(key: String, label: String, about: String, low: float, high: float, step: float, value: float, changed: Callable, page := PAGE) -> void:
	var st := get_node_or_null(^"/root/Settings")
	if st == null or not st.has_method("define") or not st.has_method("bind"):
		changed.call(value)
		return
	st.call("define", "glovebox/" + key, value, _info(page, label, about).merged({ min = low, max = high, step = step }))
	st.call("bind", "glovebox/" + key, func(v: Variant) -> void: changed.call(float(v)))

# A switch on the Glovebox page of the game's settings. `changed` is called with true or false now and whenever it's flipped.
func add_switch(key: String, label: String, about: String, on: bool, changed: Callable, page := PAGE) -> void:
	var st := get_node_or_null(^"/root/Settings")
	if st == null or not st.has_method("define") or not st.has_method("bind"):
		changed.call(on)
		return
	st.call("define", "glovebox/" + key, on, _info(page, label, about))
	st.call("bind", "glovebox/" + key, func(v: Variant) -> void: changed.call(bool(v)))

func _added(n: Node) -> void:
	if n is RigidBody3D and _is_car(n):
		n.ready.connect(_car.bind(n), CONNECT_ONE_SHOT)

static func _is_car(n: Node) -> bool:
	var s := n.get_script() as Script
	while s:
		if s.resource_path.get_file() in CARS:
			return true
		s = s.get_base_script()
	return false

func _car(car: Node) -> void:
	if not is_instance_valid(car) or car.has_meta(&"glovebox"):
		return
	# While you drive, the game builds the cars further on bit by bit. It calls them ready long before they are, and says so when they're whole.
	if car.get("_in_steps") == true and car.has_signal(&"built"):
		car.connect(&"built", _car.bind(car), CONNECT_ONE_SHOT)
		return
	car.set_meta(&"glovebox", true)
	for m in mods:
		if is_instance_valid(m) and m.has_method("car_added"):
			m.call("car_added", car)

# ---------- log.txt ----------

func once(key: String, text: String) -> void:
	if not told.has(key):
		told[key] = true
		say(text)

func say(t: String) -> void:
	print("[Glovebox] ", t)
	var p := place().path_join("log.txt")
	var f := FileAccess.open(p, FileAccess.READ_WRITE)
	if f:
		f.seek_end()
		f.store_line(t)
