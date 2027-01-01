extends Node
# Sandstorms are the game's own. This keeps the settings for them, puts high.gd in their place, and starts and stops them for the buttons.

const KEY := "glovebox_dust"
const OWN := "res://addons/tld_items/tld_sandstorm.gd"

var mod: Node                # mod.gd
var allowed := true
var often := 1.0
var node: Node3D             # the game's storm
var level := 0.0             # how thick it is where you look from
var _given_up := false

var blowing: bool:
	get: return is_instance_valid(node) and bool(node.call("on")) and not bool(node.get("dying"))

func _ready() -> void:
	process_priority = 200       # after the game's storm has moved
	var net := get_node_or_null(^"/root/Net")
	if net:
		net.connect(&"big_message", _heard)

func _online() -> bool:
	var n := get_node_or_null(^"/root/Net")
	return n != null and bool(n.call("is_online"))

func _host() -> bool:
	return not _online() or bool(get_node(^"/root/Net").call("is_server"))

func _process(_dt: float) -> void:
	if not is_instance_valid(node):
		level = 0.0
		node = null
		var w: Variant = mod.weather
		if is_instance_valid(w) and w.get("storm") is Node3D:
			_take(w.get("storm"))
		return
	level = float(node.get("sand"))

# The game makes its storm together with its weather. A bigger brother of the same script takes its place, with all it knew.
func _take(s: Node3D) -> void:
	node = s
	if _given_up or s.get_script() == null or (s.get_script() as Script).resource_path != OWN:
		return
	var big := load((get_script() as Script).resource_path.get_base_dir().path_join("high.gd")) as GDScript
	if big == null or not big.can_instantiate():
		_given_up = true
		mod.glovebox.say("The game's sandstorm has changed. It stays the way the game makes it.")
		return
	var was := {}
	for p: Dictionary in s.get_property_list():
		if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			was[p.name] = s.get(p.name)
	s.set_script(big)
	for n: String in was:
		s.set(n, was[n])
	s.set("keeper", self)
	s.set_process(true)
	s.set_physics_process(true)

func _heard(sender: int, kind: String, value: Variant) -> void:
	if kind != KEY or not _host():
		return
	# Somebody who may, presses a button.
	var rights := get_node_or_null(^"/root/Glovebox/Rights")
	if rights == null or not (bool(rights.call("lets", sender, "weather")) or bool(rights.call("lets", sender, "spawn"))):
		return
	if value is String:
		toggle(sender)
	elif value is Array and value.size() == 2 and value[0] is String:
		mod.call("order", value[0], value[1], sender)

func toggle(who := 0) -> void:
	if not _host():
		get_node(^"/root/Net").call("send_big", 1, KEY, "toggle")
	elif blowing:
		stop()
	else:
		start("any", who)

# Comes at whoever asked for it.
func start(what := "any", who := 0) -> void:
	if not is_instance_valid(node):
		return
	if "_ours" in node:
		node.set("_ours", true)      # asked for, so it comes even with the storms switched off
	node.call("_do_ask", what, true, who if who > 0 else multiplayer.get_unique_id() if _online() else 1)

func stop() -> void:
	if is_instance_valid(node):
		node.call("stop")
