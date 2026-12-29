extends Node
# How often buildings turn up. A world keeps the numbers it was started with: they're in its save, and friends who join get them.

const PAGE := "World"
const SETS := "res://addons/tld_items/tld_buildings.gd"
const KEY := "glovebox_world"

var glovebox: Node
var chosen := { Buildings = 1.0, Others = 1.0 }     # your settings, for the next new world
var from_save: Variant = null
var from_host: Variant = null
var sets: GDScript

func _ready() -> void:
	sets = load((get_script() as Script).resource_path.get_base_dir().path_join("sets.gd")) as GDScript
	if sets == null or not sets.can_instantiate() or not glovebox.has_method("add_slider"):
		glovebox.say("World settings need a newer Glovebox or game version, so the world stays as it is.")
		return
	sets.take_over_path(SETS)
	var tip := " 1 is the game's own, 2 is twice as often, 0 is none. For new worlds: set it, then start one. Saved worlds keep theirs."
	glovebox.add_slider("world/buildings", "Buildings", "Gas stations, houses, garages, shops and bus stops along the road." + tip, 0.0, 5.0, 0.25, 1.0, func(v: float) -> void: chosen.Buildings = v, PAGE)
	glovebox.add_slider("world/others", "Towers and shacks", "Water towers, antennas, cabins, ships and shacks." + tip, 0.0, 3.0, 0.25, 1.0, func(v: float) -> void: chosen.Others = v, PAGE)
	var saves := get_node_or_null(^"/root/Saves")
	if saves:
		saves.connect(&"collecting", func(extra: Dictionary) -> void: extra[KEY] = sets.get("often").duplicate())
		saves.connect(&"opening", func(extra: Dictionary) -> void: from_save = extra.get(KEY, {}))
	var net := get_node_or_null(^"/root/Net")
	if net:
		net.connect(&"big_message", _heard)
	get_tree().node_added.connect(_added)

# A friend asks the host for the world's seed before loading it. Our numbers go out just ahead of the answer.
func _heard(sender: int, kind: String, value: Variant) -> void:
	var net := get_node(^"/root/Net")
	if kind == "tld_seed?" and net.call("is_hosting"):
		net.call("send_big", sender, KEY, sets.get("often"))
	elif kind == KEY and sender == 1:
		from_host = value

func _added(n: Node) -> void:
	if not n.get_script() is Script or not str((n.get_script() as Script).resource_path).ends_with("tld_world.gd"):
		return
	var net := get_node_or_null(^"/root/Net")
	var use: Variant = chosen
	if n.get("menu_mode") == true:
		use = {}
	elif net and net.call("is_online") and not net.call("is_server"):
		use = from_host
		if from_host == null:
			glovebox.say("The host doesn't have the World mod, so buildings are where the game puts them.")
		from_host = null
	elif from_save != null:
		use = from_save
	if n.get("menu_mode") != true:
		from_save = null
	var out := { Buildings = 1.0, Others = 1.0 }
	for k: String in out:
		var v: Variant = use.get(k) if use is Dictionary else null
		if (v is float or v is int) and is_finite(v):
			out[k] = clampf(v, 0.0, 5.0)
	sets.set("often", out)
	if out.Buildings != 1.0 or out.Others != 1.0:
		glovebox.say("World: buildings x%.2f, towers and shacks x%.2f" % [out.Buildings, out.Others])
