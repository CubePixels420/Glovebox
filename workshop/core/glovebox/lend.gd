extends Node
# People without Glovebox don't have the mods' models, so to them our things were invisible or not there at all.
# They get something of the game's own in its place: an ordinary wheel for a grip wheel, the big V8 for the fast engine, a car for the RV.
# It only goes to them. Everybody with Glovebox (see the [G]) has the real thing.

const FOUND := "maker:res://addons/tld_items/tld_found_parts.gd|make_found:assets/items/pickupable/"
const WHEEL := "maker:res://addons/tld_items/tld_found_parts.gd|make_wheel:"
const PART := "res://addons/tld_items/car01_part.tscn"
const OURS := "maker:res://glovebox/"
const DISC := "parts/tire_disztarcsa/tire_disztarcsa.tscn"
# A piece of our source, and what the others see.
const LOOKS := { "make_boost": "maker:res://addons/tld_items/tld_engines.gd|make:car07engine1", "make_engine": "maker:res://addons/tld_items/tld_engines.gd|make:car07engine1", "make_spacer": FOUND + DISC, "make_bag": FOUND + "ballfocilabda/ballfocilabda.tscn", "make_bot": FOUND + "music_box/music_box.tscn", "make_spoiler": FOUND + "deszka/deszka.tscn" }
const SCENES := { "peel.tscn": "res://addons/tld_items/cars/car03_full.tscn", "rv.tscn": "res://addons/tld_items/cars/car07_full.tscn", "heli.tscn": "res://addons/tld_items/cars/car07_full.tscn", "heli-army.tscn": "res://addons/tld_items/cars/car07_full.tscn", "heli-rescue.tscn": "res://addons/tld_items/cars/car07_full.tscn", "heli-attack.tscn": "res://addons/tld_items/cars/car07_full.tscn", "plane.tscn": "res://addons/tld_items/cars/car07_full.tscn", "extinguisher.tscn": FOUND + "cleaning/paint_spray/paint_spray.tscn", "torch.tscn": FOUND + "cleaning/paint_spray/paint_spray.tscn", "glow.tscn": FOUND + "music_box/music_box.tscn", "hammer.tscn": FOUND + "melee/crowbar/crowbar.tscn", "remote.tscn": FOUND + "music_box/music_box.tscn" }
const AGAIN := [3.0, 7.0, 14.0, 25.0]  # seconds after somebody came in: he may still have been loading

var glovebox: Node
var _t := 0.0
var _since := {}             # people without Glovebox, and since when they're here
var _cars := {}
var _things := {}

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.4
	var net := _net()
	if net == null or not bool(net.call("is_online")):
		_since.clear()
		_cars.clear()
		_things.clear()
		return
	var tag := str(glovebox.get_node("Share").get("TAG")).strip_edges()
	var here: Dictionary = net.get("players")
	var me := int(net.call("my_id"))
	for p: int in _since.keys():
		if not here.has(p) or str(here[p].get("name", "")).begins_with(tag):
			_since.erase(p)
	for p: int in here:
		if p != me and p != 1 and not str(here[p].get("name", "")).begins_with(tag) and not _since.has(p):
			_since[p] = Time.get_ticks_msec()
	for p: int in _since:
		var been := (Time.get_ticks_msec() - int(_since[p])) / 1000.0
		var round := AGAIN.filter(func(s: float) -> bool: return been > s).size()
		if round > 0:
			_dress_cars(p, round)
			if bool(net.call("is_server")):
				_bring(net, p, round)

static func theirs(src: String) -> String:
	if not src.begins_with(OURS):
		return src
	if src.contains("|make_wheel:"):
		return WHEEL + src.get_slice("|make_wheel:", 1).get_slice("#", 0)
	if src.contains("|make_boost:") and not src.ends_with(";fast"):
		return "maker:res://addons/tld_items/tld_engines.gd|make:" + src.get_slice(";", 1)
	for k: String in LOOKS:
		if src.contains(k):
			return LOOKS[k]
	return FOUND + DISC

# The game sends what's on a car to everybody. After that they get it once more, in words their game knows.
func _dress_cars(p: int, round: int) -> void:
	for car: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if not car.is_multiplayer_authority() or not car.has_method("mount_states"):
			continue
		var key := "%d %d" % [p, car.get_instance_id()]
		var now := "%d %d" % [int(car.get("_mount_version")), round]
		if _cars.get(key, "") == now:
			continue
		_cars[key] = now
		var states: Array = car.call("mount_states")
		var ours := false
		for s: Array in states:
			if str(s[2]).begins_with(OURS):
				ours = ours or bool(s[0])
				s[2] = theirs(s[2])
		if ours:
			car.rpc_id(p, &"_set_mounts", states, int(car.get("_mount_version")))

func _bring(net: Node, p: int, round: int) -> void:
	var all: Dictionary = net.get("entities")
	for id: int in all:
		var ent: Node = all[id]
		if not is_instance_valid(ent) or not is_instance_valid(ent.get("body")) or not ent.get("body") is Node3D:
			continue
		var path := str(ent.get("scene_path"))
		var data: Dictionary = ent.get("spawn_data")
		var src := str(data.get("source", ""))
		if not path.begins_with("res://glovebox/") and not src.begins_with(OURS):
			continue
		var key := "%d %d" % [p, id]
		var had := int(_things.get(key, 0))
		var swap := not path.begins_with("res://glovebox/")
		if had >= round or swap and had > 0 and round < 3:
			continue
		_things[key] = round if round < 3 else 99
		if path.begins_with("res://glovebox/"):
			var to: String = SCENES.get(path.get_file(), FOUND + DISC)
			if to.begins_with("maker:"):
				data = { type = "glovebox_other", title = "Something from Glovebox", mass = 1.0, source = to, boxes = [[Vector3(0.1, 0.2, 0.1), Transform3D(Basis(), Vector3(0, 0.1, 0))]] }
				path = PART
			else:
				path = to
		else:
			data = data.duplicate(true)
			data["source"] = theirs(src)
			net.rpc_id(p, &"_do_despawn", id)
			_later(net, p, id, path, data)
			continue
		var at := (ent.get("body") as Node3D).global_transform
		net.rpc_id(p, &"_do_spawn", id, path, int(ent.get("owner_peer")), data, at.origin, net.call("origin_m"), at.basis.get_rotation_quaternion())

# The old one has to be gone first, or the new one gets another name and never moves.
func _later(net: Node, p: int, id: int, path: String, data: Dictionary) -> void:
	await get_tree().create_timer(0.5, true).timeout
	var ent: Variant = (net.get("entities") as Dictionary).get(id)
	if not is_instance_valid(ent) or not is_instance_valid(ent.get("body")) or not (net.get("players") as Dictionary).has(p):
		return
	var at := (ent.get("body") as Node3D).global_transform
	net.rpc_id(p, &"_do_spawn", id, path, int(ent.get("owner_peer")), data, at.origin, net.call("origin_m"), at.basis.get_rotation_quaternion())
