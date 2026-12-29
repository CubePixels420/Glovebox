extends Node
# Glovebox for The Long Drive (new-test). It starts with the game, loads the mods in glovebox/mods and tells them about every car.

const VERSION := "2.3"
# Something was spawned from the Mods page. It's null when the host still has to make it.
signal spawned(node: Node)

const CARS := ["tld_car.gd", "car01_vehicle.gd", "car01e_vehicle.gd"]
const NEEDS := ["res://addons/alapok_vehicle/vehicle.gd", "res://addons/alapok_vehicle/vehicle_mount.gd", "res://addons/alapok_vehicle/vehicle_opening.gd", "res://addons/alapok_character/usable.gd", "res://addons/tld_items/tld_car.gd"]
const PAGE := "Glovebox"

var home := ""
var items: Array[Dictionary] = []   # buttons on the Mods page: { label, what, about }
var tools: Array[Dictionary] = []   # buttons on the Mods page that do something: { label, run, about }
var panels: Array[Callable] = []    # extra rows on the Mods page; each makes a Control
var mods: Array[Node] = []
var told := {}
var _order := 0

func _ready() -> void:
	name = &"Glovebox"
	home = (get_script() as Script).resource_path.get_base_dir()
	var f := FileAccess.open(home.path_join("log.txt"), FileAccess.WRITE)
	if f:
		f.close()
	say("Glovebox %s on %s %s" % [VERSION, ProjectSettings.get_setting("application/config/name", "?"), ProjectSettings.get_setting("application/config/version", "?")])
	for p: String in NEEDS:
		if not ResourceLoader.exists(p):
			say("This game version is missing %s, so Glovebox stays off." % p)
			return
	_mods()
	for part: String in ["menu.gd", "steady.gd"]:
		var scr := load(home.path_join(part)) as GDScript
		if scr and scr.can_instantiate():
			var n: Node = scr.new()
			n.set("glovebox", self)
			n.name = "ModMenu" if part == "menu.gd" else "Steady"
			add_child(n)
		else:
			say("%s didn't load. Everything else still works." % part)
	get_tree().node_added.connect(_added)
	say("Ready.")

# ---------- mods: glovebox/mods/<name>/mod.gd ----------

func _mods() -> void:
	var names := {}
	for d: String in [ProjectSettings.globalize_path(home), OS.get_executable_path().get_base_dir().path_join("glovebox"), home]:
		for n in DirAccess.get_directories_at(d.path_join("mods")):
			names[n] = true
	var list := names.keys()
	list.sort()
	for n: String in list:
		var path := home.path_join("mods").path_join(n).path_join("mod.gd")
		if not FileAccess.file_exists(path):
			say("Mod %s has no mod.gd, so it was skipped." % n)
			continue
		var scr := load(path) as GDScript
		var m: Variant = scr.new() if scr and scr.can_instantiate() else null
		if not m is Node:
			say("Mod %s has a mistake in it and didn't load." % n)
			continue
		m.name = n
		if "glovebox" in m:
			m.set("glovebox", self)
		mods.append(m)
		add_child(m)
		say("Mod %s loaded." % n)

# A button on the Mods page. `what` is a scene, its path, { scene, data }, or a function that returns one of those.
func add_item(label: String, what: Variant, about := "") -> void:
	items.append({ label = label, what = what, about = about })

# A button on the Mods page that runs a function instead of spawning something.
func add_tool(label: String, run: Callable, about := "") -> void:
	tools.append({ label = label, run = run, about = about })

# A row of your own on the Mods page. `make` returns a new Control each time the page opens.
func add_panel(make: Callable) -> void:
	panels.append(make)

# A setting with several choices. `changed` is called with the number of the chosen one. `page` is the settings tab.
func add_choice(key: String, label: String, about: String, choices: Array, chosen: int, changed: Callable, page := PAGE) -> void:
	var st := get_node_or_null(^"/root/Settings")
	if st == null or not st.has_method("define") or not st.has_method("bind"):
		changed.call(chosen)
		return
	st.call("define", "glovebox/" + key, chosen, { page = page, label = label, tooltip = about, options = choices, order = _order })
	st.call("bind", "glovebox/" + key, func(v: Variant) -> void: changed.call(int(v)))
	_order += 1

# A slider. `changed` is called with the number now and whenever it moves.
func add_slider(key: String, label: String, about: String, low: float, high: float, step: float, value: float, changed: Callable, page := PAGE) -> void:
	var st := get_node_or_null(^"/root/Settings")
	if st == null or not st.has_method("define") or not st.has_method("bind"):
		changed.call(value)
		return
	st.call("define", "glovebox/" + key, value, { page = page, label = label, tooltip = about, min = low, max = high, step = step, order = _order })
	st.call("bind", "glovebox/" + key, func(v: Variant) -> void: changed.call(float(v)))
	_order += 1

# A switch on the Glovebox page of the game's settings. `changed` is called with true or false now and whenever it's flipped.
func add_switch(key: String, label: String, about: String, on: bool, changed: Callable, page := PAGE) -> void:
	var st := get_node_or_null(^"/root/Settings")
	if st == null or not st.has_method("define") or not st.has_method("bind"):
		changed.call(on)
		return
	st.call("define", "glovebox/" + key, on, { page = page, label = label, tooltip = about, order = _order })
	st.call("bind", "glovebox/" + key, func(v: Variant) -> void: changed.call(bool(v)))
	_order += 1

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
	var p := home.path_join("log.txt")
	var f := FileAccess.open(p, FileAccess.READ_WRITE)
	if f:
		f.seek_end()
		f.store_line(t)
