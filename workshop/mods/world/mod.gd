extends Node
# How often buildings turn up. A world keeps the numbers it was started with: they're in its save, and friends who join get them.

const PAGE := "World"
const SETS := "res://addons/tld_items/tld_buildings.gd"
const KEY := "glovebox_world"

var glovebox: Node
const Air := "airfield.gd"
var chosen := { Buildings = 1.0, Others = 1.0, Airfields = 1.0 }     # your settings, for the next new world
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
	glovebox.add_slider("world/airfields", "Airfields", "Old airfields with a rusty hangar, a dirt strip and sometimes a helicopter or an old plane. Very rare: 1 is about one every 50 kilometers." + " For new worlds: set it, then start one. Saved worlds keep theirs.", 0.0, 5.0, 0.25, 1.0, func(v: float) -> void: chosen.Airfields = v, PAGE)
	glovebox.add_tool("Where's the nearest airfield?", _nearest, "Tells you how far it is along the road, and which way.")
	glovebox.add_slider("world/modded", "Modded cars and items", "The RV, the Peel and things from the mods turn up at buildings, garages and gas stations. 1 is about as often as the game's own, 0 is never. The high-grip wheels and the fast engine only come from this menu.", 0.0, 5.0, 0.25, 1.0, func(v: float) -> void: sets.set("amount", v), PAGE)
	_gather.call_deferred()
	var saves := get_node_or_null(^"/root/Saves")
	if saves:
		saves.connect(&"collecting", func(extra: Dictionary) -> void: extra[KEY] = sets.get("often").duplicate())
		saves.connect(&"opening", func(extra: Dictionary) -> void: from_save = extra.get(KEY, {}))
	var net := get_node_or_null(^"/root/Net")
	if net:
		net.connect(&"big_message", _heard)
	get_tree().node_added.connect(_added)

# Everything the mods put in the menu can be found in the world too. A mod says how in items[-1]["found"]:
# { chance = 1.0, garage = true, big = true, with = ["Another item", ...] }. A chance of 0 keeps it in the menu.
func _gather() -> void:
	await get_tree().process_frame
	var cars := []
	var finds := []
	var keep := []
	var by := {}
	for it: Dictionary in glovebox.items:
		by[it.label] = it
	for it: Dictionary in glovebox.items:
		var f: Dictionary = it.get("found", {})
		var chance := float(f.get("chance", 1.0))
		if chance <= 0.0:
			continue
		if it.group == "Vehicles":
			if it.what is String and ResourceLoader.exists(it.what):
				cars.append([it.what, bool(f.get("garage", true))])
				keep.append(load(it.what))
			continue
		var all := [it.what]
		for l: String in f.get("with", []):
			if by.has(l):
				all.append(by[l].what)
		finds.append([chance, all, bool(f.get("big", it.group == "Vehicle parts"))])
	sets.set("cars", cars)
	sets.set("finds", finds)
	sets.set("keep", keep)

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
	var out := { Buildings = 1.0, Others = 1.0, Airfields = 0.0 if net and net.call("is_online") and not net.call("is_server") else 1.0 }
	for k: String in out:
		var v: Variant = use.get(k) if use is Dictionary else null
		if (v is float or v is int) and is_finite(v):
			out[k] = clampf(v, 0.0, 5.0)
	sets.set("often", out)
	if n.get("menu_mode") != true:
		n.ready.connect(_airfields.bind(n, float(out.Airfields)), CONNECT_ONE_SHOT)
	if out.Buildings != 1.0 or out.Others != 1.0:
		glovebox.say("World: buildings x%.2f, towers and shacks x%.2f" % [out.Buildings, out.Others])

# They go in beside the game's own buildings, once the world has made those.
func _airfields(world: Node, often: float) -> void:
	var like := world.get_node_or_null(^"Buildings")
	var g := load((get_script() as Script).resource_path.get_base_dir().path_join(Air)) as GDScript
	if like == null or world.has_node(^"Airfields") or g == null or not g.can_instantiate():
		return
	g.call("prepare")
	g.set("often", often)
	if often <= 0.0 or not ResourceLoader.exists(str(g.get_script_constant_map().SCENE)):
		return
	var a := Node3D.new()
	a.name = "Airfields"
	a.set_script(g)
	a.set("road", like.get("road"))
	a.set("world_seed", like.get("world_seed"))
	world.add_child(a)

func _nearest() -> void:
	var core := get_node_or_null(^"/root/Core")
	var world := get_tree().current_scene
	var a := world.get_node_or_null(^"Airfields") if world else null
	var cam := get_viewport().get_camera_3d()
	if core == null or cam == null:
		return
	if a == null or a.get("road") == null:
		core.call("toast", tr("There are no airfields in this world."))
		return
	var road: Node = a.get("road")
	var here := int(road.call("_nearest", 990077, FloatingOrigin.to_world_of(cam, cam.global_position)))
	var near := 1 << 40
	for j in range(-60, 61):
		if j != 0 and absi(int(a.call("_segment_of", j)) - here) < absi(near):
			near = int(a.call("_segment_of", j)) - here
	var l: Array = road.call("_line", here, 0.5)
	var ahead := (l[1] as Vector3).dot(-cam.global_basis.z) * signf(near) >= 0.0
	core.call("toast", (tr("The nearest airfield is about %d km ahead of you.") if ahead else tr("The nearest airfield is about %d km behind you.")) % maxi(roundi(absi(near) / 10.0), 1))
