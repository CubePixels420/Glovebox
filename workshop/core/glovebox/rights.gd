extends Node
# What the other people in your game may do, and the game's developer tools on the Glovebox page.
# The game has a hidden dev mode that anybody can turn on. The host's word counts here: spawning and deleting are refused by his game.
# Flying, god mode and the rest happen in the other player's own game, so there his Glovebox keeps to it.

const KEY := "glovebox/rights"
const OLD := "glovebox/spawners"      # up to 1.6 there was only a list of who may spawn
const ALL := [["menu", "Dev menu", "Turns on the game's own dev menu for them, the one on F1. Players without Glovebox need this tick for everything else too"], ["spawn", "Spawn", "Spawn things, also with the game's own dev menu"], ["delete", "Delete", "Delete cars and things"], ["god", "God mode", "Never get hurt, hungry or tired"],
		["fly", "Flying", "Fly through everything"], ["teleport", "Teleport", "Go to people, cars and places"], ["speed", "Game speed", "Make their own game run slower or faster"],
		["weather", "Weather and events", "Start and stop rain, and other events"], ["look", "Other tools", "Hitboxes, wireframe, markers and the other developer settings"]]
# These the game asks for by itself, in normal play.
const FREE := ["res://addons/tld_items/tld_turd.tscn", "res://addons/tld_items/tld_tumbleweed.tscn"]
const PROP := "res://addons/alapok_menu/dev_prop.tscn"
const KEYS := { &"dev_delete": "delete", &"dev_undo": "spawn", &"spawn_again": "spawn", &"dev_menu": "menu", &"show_colliders": "look" }

var glovebox: Node
var guard := true
var kick := false
var back := true
var data := {}               # { "*": what everybody may, "friends": the host's Steam friends, id or name: { name, may } }
var mine: Array = []         # what I may, in somebody else's game
var limited := false         # the host has Glovebox and has said so
var _taken := {}
var _t := 0.0
var _fly := {}               # peer -> how long he has been flying
var _stood := {}             # peer -> where he last stood, in the world, and which way
var _fetching := {}
var _listed_at := -10000
var _listed := {}
var _told := {}

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _settings() -> Node:
	return get_node_or_null(^"/root/Settings")

func online() -> bool:
	return _net() != null and bool(_net().call("is_online"))

func host() -> bool:
	return not online() or bool(_net().call("is_server"))

# When the host leaves, the game goes on with somebody else as host. That's still the first one's world, so what he allowed keeps counting
# for the new one too. The game does the same with its developer mode.
func boss() -> bool:
	return host() and not (online() and _net().get("_took_over") == true)

func _toast(t: String) -> void:
	get_node(^"/root/Core").call("toast", t)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var st := _settings()
	if st:
		st.call("define", KEY, "", { hidden = true })
		st.call("define", OLD, "", { hidden = true })
		var d: Variant = JSON.parse_string(str(st.call("get_value", KEY, "")))
		data = d if d is Dictionary else {}
		if data.is_empty():
			for l in str(st.call("get_value", OLD, "")).split("\n", false):
				var who := l.get_slice("\t", 0)
				data[l.get_slice("\t", 1) if l.contains("\t") else "name " + who] = { name = who, may = ids() }
	if not data.get("*") is Array:
		data["*"] = []
	# Up to 1.8.74 there was no tick for the dev menu. Whoever could do about everything keeps having it.
	if not data.has("menu"):
		data["menu"] = true
		for k: String in data:
			var was: Variant = data[k].get("may") if data[k] is Dictionary else data[k]
			if was is Array and was.has("teleport") and not was.has("menu"):
				was.append("menu")
	glovebox.add_switch("guard_spawns", "Limit what others can do", "The game has a hidden dev mode that anyone who joins can turn on. In your games they only get what you tick on Glovebox > Players.", true, func(on: bool) -> void:
		guard = on
		_send_all())
	glovebox.add_switch("dev_ghosts", "Ghosts for cheaters", "Somebody who uses the developer mode without your permission gets taken away by ghosts, the way the game does it. Off: it just doesn't work for him.", true, func(on: bool) -> void:
		ghosts = on)
	glovebox.add_choice("flying", "When someone flies without permission", "People with Glovebox just stop flying. This is for people without it. Put them back: they land where they took off, every time they try.", ["Tell me", "Kick them", "Put them back"], 2, func(i: int) -> void:
		kick = i == 1
		back = i == 2)
	_doorman()
	var net := _net()
	if net:
		net.connect(&"player_joined", func(_p: int) -> void: _shut())
		net.connect(&"session_started", func(_h: bool) -> void: _shut())
		net.connect(&"players_changed", _send_all)
		net.connect(&"session_ended", func(_why: String) -> void:
			_let.clear()
			limited = false
			mine = []
			_open_mine(false)
			_opened.clear()
			_fly.clear()
			_stood.clear()
			_fetching.clear()
			_told.clear()
			_shut())

static func ids() -> Array:
	return ALL.map(func(r: Array) -> String: return r[0])

# ---------- who may what ----------

# On Steam it's the account that counts, so nobody gets in with a friend's name.
func key_of(peer: int) -> String:
	var by: Variant = _net().get("backend")
	var id := str(by.call("peer_address", _net(), peer)) if by and str(by.get("id")) == "steam" else ""
	return id if id != "" else "name " + name_of(peer)

# Without the [G] in front.
func name_of(peer: int) -> String:
	return str(glovebox.get_node("Share").call("bare", str(_net().call("player_name_of", peer))))

func entry(peer: int) -> Variant:
	var k := key_of(peer)
	if data.has(k):
		return data[k]
	return data.get("name " + name_of(peer)) if not k.begins_with("name ") else null

func rights(peer: int) -> Array:
	if not guard or peer == 1:
		return ids()
	var e: Variant = entry(peer)
	return e.may if e is Dictionary and e.get("may") is Array else _group(FRIENDS if is_friend(peer) else 0)

# Friends get the same as everybody else until the host says otherwise.
const FRIENDS := -1
func _group(g: int) -> Array:
	if all_dev():
		return ids()
	return data["friends"] if g == FRIENDS and data.get("friends") is Array else data["*"]

# The game's own switch for everybody who joins.
func all_dev() -> bool:
	if _net() == null or _settings() == null:
		return false
	return _net().get("clients_dev") == true if _net().get("_took_over") == true else bool(_settings().call("get_value", "dev/clients_dev", false))

# Rain, storms and the other events the host's game only starts for somebody else while its own switch is on. So it's on, without telling anyone,
# as long as somebody is here who may start them. The others can't: their games still hear that they may not.
func _let_events() -> void:
	var net := _net()
	if not "clients_dev" in net or not "_hosting" in net or not bool(net.call("is_hosting")) or net.get("_took_over") == true:
		return
	var on: bool = all_dev() or guard and (net.get("players") as Dictionary).keys().any(func(p: int) -> bool: return p != 1 and lets(p, "weather"))
	if on != bool(net.get("clients_dev")):
		net.set("_hosting", false)
		net.set("clients_dev", on)
		net.set("_hosting", true)

# Somebody I picked myself for the dev menu, not just everyone.
func picked(peer: int) -> bool:
	var e: Variant = entry(peer)
	return guard and e is Dictionary and e.get("may") is Array and (e.may as Array).has("menu")

var _opened := {}
# His game turns the dev menu on by itself if he has Glovebox. Without it he has to click it on, and nobody knows where.
func _say_how(p: int) -> void:
	if not picked(p):
		_opened.erase(p)
	elif not _opened.has(p) and glovebox.get_node("Share").without.has(p):
		_opened[p] = true
		var chat := get_node_or_null(^"/root/Chat")
		if chat and chat.has_method("_line"):
			chat.rpc_id(p, &"_line", "You can use the dev menu now. Press Esc, click the D of Drive in the game's name at the top right, then press F1.")

# Tells the game of each player whether he may use developer mode. It has no word for "only this one", but it listens to the host.
var ghosts := true
var _let := {}
func _tell_games() -> void:
	var net := _net()
	if not online() or not host() or net == null or not "clients_dev" in net or not net.has_method("send_big"):
		_let.clear()
		return
	for p: int in _let.keys():
		if not (net.get("players") as Dictionary).has(p):
			_let.erase(p)
			_opened.erase(p)
	_let_events()
	for p: int in net.get("players"):
		if p == 1:
			continue
		# A game without Glovebox knows only all or nothing, and that's the tick for the dev menu.
		var yes: bool = all_dev() if not guard else lets(p, "menu") if glovebox.get_node("Share").without.has(p) else not rights(p).is_empty()
		if not _let.has(p) or yes != bool(_let[p]):
			_let[p] = yes
			net.call("send_big", p, "clients_dev", yes)
		_say_how(p)

# Somebody who may delete things may delete cars too, but nobody deletes a player.
func gone_ok(id: int) -> bool:
	var ent: Variant = (_net().get("entities") as Dictionary).get(id)
	return ent != null and int(ent.get("player_peer")) == 0

var _friends := {}
var _friends_at := -100000
func _steam() -> Object:
	var by: Variant = _net().get("backend") if _net() else null
	return by.call("steam") if by and str(by.get("id")) == "steam" and by.has_method("steam") else null

func is_friend(peer: int) -> bool:
	var s := _steam()
	if s == null or not s.has_method("getFriendCount") or not s.has_method("getFriendByIndex"):
		return false
	var id := key_of(peer)
	if id.begins_with("name "):
		return false
	if Time.get_ticks_msec() - _friends_at > 20000:
		_friends_at = Time.get_ticks_msec()
		_friends.clear()
		for i in int(s.call("getFriendCount", 4)):
			_friends[str(s.call("getFriendByIndex", i, 4))] = true
	return _friends.has(id)

func lets(peer: int, right: String) -> bool:
	return rights(peer).has(right)

# What I may do myself.
func may(right: String) -> bool:
	return boss() or (mine.has(right) if limited else false)

# With another Glovebox in charge I keep to what he says. Without one the game's own rules count.
func barred(right: String) -> bool:
	return online() and not boss() and limited and not mine.has(right)

func give(peer: int, right: String, on: bool) -> void:
	var now: Array = (_group(peer) if peer <= 0 else rights(peer)).duplicate()
	if right == "":
		now = ids() if on else []
	elif on and not now.has(right):
		now.append(right)
	elif not on:
		now.erase(right)
	if peer > 0 and on and not now.has("menu") and glovebox.get_node("Share").without.has(peer):
		now.append("menu")           # his game can't do anything without it
	if peer <= 0 and all_dev() and now.size() < ids().size():
		_no_all_dev()
	if peer == 0:
		data["*"] = now
	elif peer == FRIENDS:
		data["friends"] = now
	else:
		data[key_of(peer)] = { name = name_of(peer), may = now }
	_keep_data()

# Back to what his group may.
func forget(peer: int) -> void:
	data.erase(key_of(peer))
	data.erase("name " + name_of(peer))
	_keep_data()

func nobody() -> void:
	_no_all_dev()
	data = { "*": [], "friends": [], "menu": true }
	_keep_data()

# Ticking boxes for somebody means it's not the game's switch any more that counts.
func _no_all_dev() -> void:
	if all_dev() and _settings():
		_settings().call("set_value", "dev/clients_dev", false)

func _keep_data() -> void:
	if _settings():
		_settings().call("set_value", KEY, JSON.stringify(data))
	_send_all()
	_tick()

func _send_all() -> void:
	_shut()
	if online() and host():
		for p: int in _net().get("players"):
			if p != 1:
				_rights.rpc_id(p, rights(p) + (["open"] if picked(p) else []))
	_tell_games()

@rpc("authority", "call_remote", "reliable")
func _rights(list: Array) -> void:
	if multiplayer.get_remote_sender_id() != 1 or limited and list == mine:
		return
	limited = true
	mine = list.filter(func(r: Variant) -> bool: return r is String)
	_open_mine(mine.has("open"))
	_told.clear()
	glovebox.get_node("ModMenu").call("_redraw")

# The host picked me for the dev menu, so developer mode goes on here, and off again when he takes it back.
var _by_host := false
func _open_mine(on: bool) -> void:
	var st := _settings()
	if on and not bool(st.call("get_value", "dev/enabled", false)):
		_by_host = true
		st.call("set_value", "dev/enabled", true)
		_toast("The host gave you the dev menu. Press F1.")
	elif not on and _by_host:
		_by_host = false
		st.call("set_value", "dev/enabled", false)

# ---------- the host's door ----------

# Puts gate.gd in the place of the game's own network script. If a game update doesn't fit it any more, _shut does a simpler version.
func _doorman() -> void:
	var net := _net()
	if net == null or bool(net.call("is_online")) or (net.get_script() as Script).resource_path != "res://addons/alapok_net/net.gd":
		return
	var gate := load(str(glovebox.home).path_join("gate.gd")) as GDScript
	if gate == null or not gate.can_instantiate():
		glovebox.say("The game's network code has changed, so only spawning can be limited.")
		return
	var was := {}
	for p: Dictionary in net.get_property_list():
		if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			was[p.name] = net.get(p.name)
	net.set_script(gate)
	for n: String in was:
		net.set(n, was[n])
	net.set("doorman", self)

func _has_gate() -> bool:
	return _net() != null and "doorman" in _net() and is_instance_valid(_net().get("doorman"))

func _dev_scenes() -> Dictionary:
	if Time.get_ticks_msec() - _listed_at > 3000:
		_listed_at = Time.get_ticks_msec()
		_listed = { PROP: true }
		var tools: Node = get_node(^"/root/Menu").get("dev_tools")
		for t: Dictionary in tools.get("spawnables") if tools else []:
			var what: Variant = t.get("what")
			var scene: Variant = what.get("scene") if what is Dictionary else what
			_listed[(scene as PackedScene).resource_path if scene is PackedScene else str(scene) if scene is String else ""] = true
	return _listed

func spawn_ok(peer: int, path: String) -> bool:
	return (lets(peer, "spawn") or FREE.has(path) or not _dev_scenes().has(path)) and room_for(peer, path)

# An autoclicker on the spawn list used to bring the whole game to its knees. Each player has an allowance that fills up again by itself:
# plenty for clicking by hand, too little for a machine. [how many at once, how many more each second]
const PACE := { quick = [8.0, 4.0], long = [70.0, 1.0], cars = [3.0, 0.4], own = [60.0, 25.0] }
var _pace := {}              # peer: { kind of allowance: what's left, t = when that was }
var _slow_told := {}

func room_for(peer: int, path: String, listed := false) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if not _pace.has(peer):
		_pace[peer] = { t = now }
		for k: String in PACE:
			_pace[peer][k] = PACE[k][0]
	var a: Dictionary = _pace[peer]
	for k: String in PACE:
		a[k] = minf(float(a[k]) + (now - float(a.t)) * float(PACE[k][1]), float(PACE[k][0]))
	a.t = now
	# What the game itself asks for while you play (a smashed bottle, a cigarette) isn't on the list.
	var needs: Array = ["quick", "long"] if listed or _dev_scenes().has(path) or path.begins_with("res://glovebox/") else ["own"]
	if _is_car(path):
		needs.append("cars")
	for k: String in needs:
		if float(a[k]) < 1.0:
			if now - float(_slow_told.get(peer, -INF)) > 5.0:
				_slow_told[peer] = now
				_toast("Slow down, that's too many at once." if not online() or peer == multiplayer.get_unique_id() else "%s is spawning too fast. The rest is ignored." % name_of(peer))
			return false
	for k: String in needs:
		a[k] = float(a[k]) - 1.0
	return true

static func _is_car(path: String) -> bool:
	return path.contains("/cars/") and path.ends_with("_full.tscn") or path.contains("/cars/car09full") or path.contains("/cars/car11full") or path.contains("car01_vehicle") or path.ends_with("/rv.tscn") or path.ends_with("/peel.tscn") or path.contains("/cars/") and path.get_file().contains("full")

# Eating something, or picking up a tumbleweed, makes it go away too. Cars never go away by themselves, and nobody eats from far off.
func delete_ok(peer: int, id: int, force: bool) -> bool:
	if not force or lets(peer, "delete"):
		return true
	var ent: Variant = (_net().get("entities") as Dictionary).get(id)
	var body: Variant = ent.get("body") if ent else null
	var who: Variant = _net().call("player_node", peer)
	if is_instance_valid(body) and (body is Vehicle or is_instance_valid(who) and body is Node3D and (body as Node3D).global_position.distance_to((who as Node3D).global_position) > 5.0):
		if not _told.has(peer):
			_told[peer] = true
			_toast("%s tried to delete something and wasn't allowed to." % name_of(peer))
		return false
	return true

# The simpler version: takes the spawn list away from everybody, unless all of them may spawn.
func _shut() -> void:
	var net := _net()
	if net == null or not net.get("_allowed_spawns") is Dictionary:
		return
	var open: Dictionary = net.get("_allowed_spawns")
	var shut := guard and online() and host() and not _has_gate()
	if shut:
		var others: Array = (net.get("players") as Dictionary).keys().filter(func(p: int) -> bool: return p != 1)
		shut = others.is_empty() or others.any(func(p: int) -> bool: return not lets(p, "spawn"))
	if not shut:
		open.merge(_taken)
		_taken.clear()
		return
	var listed := _dev_scenes()
	for path: String in open.keys():
		if listed.has(path) and not FREE.has(path):
			_taken[path] = true
			open.erase(path)

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or not online():
		return
	_t = 0.25
	if host():
		_tell_games()
		_shut()
		if guard:
			_watch()
		if not ghosts:
			_no_ghosts()
	if not boss() and limited:
		_keep()

func _no_ghosts() -> void:
	var h := get_tree().current_scene.get_node_or_null(^"Haunting") if get_tree().current_scene else null
	if h == null or not h.get("_wanted") is Dictionary or not h.get("_kick_in") is Dictionary or not h.has_method("_off"):
		return
	(h.get("_wanted") as Dictionary).clear()
	for p: int in (h.get("_kick_in") as Dictionary).keys():
		h.rpc("_off", p)
		h.call("_off", p)
	(h.get("_kick_in") as Dictionary).clear()

# Somebody without Glovebox who flies: his game does that, but he can be seen doing it.
func _watch() -> void:
	for p: int in (_net().get("players") as Dictionary):
		var who: Variant = _net().call("player_node", p) if p != 1 else null
		if not is_instance_valid(who) or lets(p, "fly") or int(who.get("mode")) != CharacterController.Mode.NOCLIP and not _hovers(p, who):
			_fly.erase(p)
			if p != 1 and is_instance_valid(who) and who is Node3D and not _fetching.has(p) and int(who.get("mode")) == CharacterController.Mode.WALK and _on_ground(who):
				_stood[p] = [FloatingOrigin.to_world_of(who, who.global_position), who.global_rotation.y]
			continue
		var was: float = _fly.get(p, 0.0)
		_fly[p] = was + 0.25
		if back:
			if was >= 0.25 and not _fetching.has(p):
				if not _stood.has(p):        # never seen on the ground: next to the host then
					var me := _net().call("player_node", 1) as Node3D
					if me == null:
						continue
					_stood[p] = [FloatingOrigin.to_world_of(me, me.global_position + me.global_basis.x * 2.0), me.global_rotation.y]
				_air.erase(p)
				_put_back(p)
			continue
		if was < 2.0 and was + 0.25 >= 2.0:
			var n := name_of(p)
			if kick:
				_toast("%s was flying and got kicked." % n)
				_net().call("kick", p, "Flying isn't allowed in this game.")
			else:
				_toast("%s is flying. You can kick them on Glovebox > Players." % n)

# Some fly while their game says they walk. High over the land, with nothing under him, getting somewhere and not coming down: that's flying.
# Whoever falls, was thrown, or stands on a car or a building isn't. Standing on something he carries is.
const HIGH := 12.0           # metres over the land. Far from the host his game doesn't know every bridge and roof
const LONG := 4.0            # seconds
var _air := {}               # player: [since when, where]
func _hovers(p: int, who: Node3D) -> bool:
	if int(who.get("mode")) != CharacterController.Mode.WALK or is_instance_valid(who.get("seat")) or is_instance_valid(who.get("_ride")) or _fetching.has(p):
		_air.erase(p)
		return false
	var land := get_tree().get_first_node_in_group(&"alapok_terrain")
	var over := who.global_position.y - float(land.call("height_at", who.global_position)) if land and land.has_method("height_at") else 0.0
	var at := FloatingOrigin.to_world_of(who, who.global_position)
	var rose: bool = not _stood.has(p) or at.y - (_stood[p][0] as Vector3).y > 6.0
	if is_nan(over) or over < HIGH or not rose and over < 60.0:
		_air.erase(p)
		return false
	var q := PhysicsRayQueryParameters3D.create(who.global_position + Vector3.UP * 0.3, who.global_position + Vector3.DOWN * 5.0, Layers.WORLD | Layers.VEHICLES)
	if who is CollisionObject3D:
		q.exclude = [(who as CollisionObject3D).get_rid()]
	if not who.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		_air.erase(p)
		return false
	var now := Time.get_ticks_msec() / 1000.0
	if not _air.has(p) or (_air[p][1] as Vector3).y - at.y > 6.0:          # on his way down: from the start
		_air[p] = [now, at]
		return false
	return now - float(_air[p][0]) > LONG and (_air[p][1] as Vector3).distance_to(at) > 8.0

func _on_ground(who: Node3D) -> bool:
	var q := PhysicsRayQueryParameters3D.create(who.global_position + Vector3.UP * 0.3, who.global_position + Vector3.DOWN * 0.6, Layers.WORLD | Layers.VEHICLES)
	if who is CollisionObject3D:
		q.exclude = [(who as CollisionObject3D).get_rid()]
	return not who.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

# Where somebody is, his own game decides. But who sits where, the host does. So he gets a bicycle under him where he took off,
# which ends his flying, and then it's gone again. That works on every player, also without Glovebox.
const BIKE := "res://addons/tld_items/tld_bike.tscn"
func _put_back(p: int) -> void:
	var net := _net()
	if not ResourceLoader.exists(BIKE):
		return
	_fetching[p] = true
	var at: Array = _stood[p]
	var bike: Variant = net.call("spawn", BIKE, Transform3D(Basis(Vector3.UP, float(at[1])), FloatingOrigin.to_local_of(self, at[0]) + Vector3.UP * 0.4), 1, {})
	if bike is RigidBody3D and bike.has_method("server_set_seat"):
		bike.freeze = true           # far from the host there may be no ground here
		if not _told.has("fly%d" % p):
			_told["fly%d" % p] = true
			_toast("%s tried to fly and was put back." % name_of(p))
			var f: Variant = net.call("player_node", p)
			glovebox.say("%s was flying (%s) and was put back." % [name_of(p), "the game's own flying" if is_instance_valid(f) and int(f.get("mode")) == CharacterController.Mode.NOCLIP else "while his game says he walks"])
		await get_tree().create_timer(0.7).timeout      # so his game has it too
		var who: Variant = net.call("player_node", p) if online() else null
		if is_instance_valid(bike) and is_instance_valid(who):
			bike.call("server_set_seat", who, 0)
			await get_tree().create_timer(0.8).timeout
			if is_instance_valid(bike) and is_instance_valid(who):
				bike.call("server_set_seat", who, -1)
			await get_tree().create_timer(0.5).timeout
	if is_instance_valid(bike):
		var ent: Variant = net.call("entity_of", bike) if online() else null
		if ent:
			net.call("despawn", int(ent.net_id))
		else:
			bike.queue_free()
	_fly.erase(p)
	_fetching.erase(p)

# ---------- in somebody else's game ----------

func _no(right: String, what: String) -> void:
	if not _told.has(right):
		_told[right] = true
		_toast("The host doesn't allow %s." % what)

func _keep() -> void:
	var st := _settings()
	if barred("god") and bool(st.call("get_value", "dev/god_mode", false)):
		st.call("set_value", "dev/god_mode", false)
		_no("god", "god mode")
	if barred("speed") and not is_equal_approx(Engine.time_scale, 1.0):
		st.call("set_value", "dev/time_scale", 1.0)
		_no("speed", "changing the game speed")
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var me: Node = tools.call("find_player") if tools else null
	if barred("fly") and me and bool(tools.call("is_noclip", me)):
		me.call("set_noclip", false)
		_no("fly", "flying")
	var menu: Variant = get_node(^"/root/Menu").get("dev_menu")
	if menu is Control and menu.visible and _no_menu():
		get_node(^"/root/Menu").call("close_dev_menu")
		_no("menu", "the dev menu. What you may do is on the Glovebox page")

# A host with an older Glovebox doesn't know the tick, so there it's all or nothing.
func _no_menu() -> bool:
	return barred("menu") and ids().any(func(r: String) -> bool: return r != "menu" and not mine.has(r))

func _barred_any() -> bool:
	return online() and not boss() and limited and ids().any(func(r: String) -> bool: return not mine.has(r))

# Nobody clicks a menu ten times a second by hand.
var _clicks: Array[int] = []
var _ate := false
func _too_fast(event: InputEvent) -> bool:
	var b := event as InputEventMouseButton
	if b and b.button_index == MOUSE_BUTTON_LEFT and not Core.mouse_should_be_captured():
		if not b.pressed:
			var was := _ate
			_ate = false
			return was
		var now := Time.get_ticks_msec()
		_clicks = _clicks.filter(func(t: int) -> bool: return now - t < 1000)
		if _clicks.size() >= 9:
			_ate = true
			return true
		_clicks.append(now)
	elif InputMap.has_action(&"spawn_again") and event.is_action_pressed(&"spawn_again", false):
		var tools: Node = get_node(^"/root/Menu").get("dev_tools")
		var what: Variant = tools.get("last_spawned") if tools else null
		if what != null:
			var path: String = what.resource_path if what is PackedScene else str(what.get("scene", "")) if what is Dictionary else ""
			return not room_for(multiplayer.get_unique_id(), path, true)
	return false

func _input(event: InputEvent) -> void:
	if _too_fast(event):
		get_viewport().set_input_as_handled()
		return
	if not _barred_any() or not event.is_pressed() or not bool(get_node(^"/root/Core").call("is_dev")):
		return
	for a: StringName in KEYS:
		if InputMap.has_action(a) and event.is_action_pressed(a) and (_no_menu() if KEYS[a] == "menu" else not mine.has(KEYS[a])):
			var f := get_viewport().gui_get_focus_owner()
			if f is LineEdit or f is TextEdit:
				return
			get_viewport().set_input_as_handled()
			_no(str(a), "that")

# ---------- the Players tab ----------

func people(v: VBoxContainer) -> void:
	var note := Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.text = "What other people may do in your game, with the dev tools and with Glovebox. It's remembered for everyone you change." if guard else "Everybody may do everything, because Limit what others can do is off in the settings."
	v.add_child(note)
	if not guard:
		return
	_boxes.clear()
	if all_dev():
		var all := Label.new()
		all.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		all.text = "The game's own setting Clients can use developer mode is on, so everybody may do everything. Take something away here and it goes off."
		v.add_child(all)
	var off := Button.new()
	off.name = "Nobody"
	off.text = "Take everything away from everybody"
	off.tooltip_text = "Also from the people you allowed something before. You can still do everything yourself."
	off.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	off.pressed.connect(func() -> void:
		if off.has_meta(&"sure"):
			nobody()
			off.remove_meta(&"sure")
			off.text = "Done"
		else:
			off.set_meta(&"sure", true)
			off.text = "Press again to do it")
	v.add_child(off)
	_person(v, 0, "Everyone else")
	if _steam() != null:
		_person(v, FRIENDS, "Your Steam friends")
	var some := false
	var share := glovebox.get_node("Share")
	var here: Dictionary = _net().get("players") if online() else {}
	if here.size() > 1:
		var n := here.keys().filter(func(p: int) -> bool: return share.has.has(p)).size()
		var c := Label.new()
		c.name = "Count"
		c.text = "%d of %d people here have Glovebox. They have [G] in front of their name." % [n, here.size()]
		v.add_child(c)
		v.move_child(c, 0)
	for p: int in here:
		if p != 1:
			some = true
			_person(v, p, name_of(p) + (" (has Glovebox)" if share.has.has(p) else " (no Glovebox)" if share.without.has(p) else " (checking...)"))
	if not some:
		var l := Label.new()
		l.text = "Nobody has joined yet. People show up here when they do."
		v.add_child(l)

var _boxes := {}             # whose ticks are on the page right now
func _tick() -> void:
	for p: int in _boxes:
		var now := _group(p) if p <= 0 else rights(p)
		for i in ALL.size():
			var b: Variant = _boxes[p][i]
			if is_instance_valid(b):
				(b as CheckBox).set_pressed_no_signal(now.has(ALL[i][0]))

func _person(v: VBoxContainer, peer: int, title: String) -> void:
	v.add_child(HSeparator.new())
	var top := HBoxContainer.new()
	v.add_child(top)
	var l := Label.new()
	l.text = title
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(l)
	var row := HFlowContainer.new()
	row.name = "May%d" % peer if peer >= 0 else "MayFriends"
	row.add_theme_constant_override("h_separation", 14)
	v.add_child(row)
	var now := _group(peer) if peer <= 0 else rights(peer)
	var boxes := []
	for r: Array in ALL:
		var b := CheckBox.new()
		b.text = r[1]
		b.tooltip_text = r[2]
		b.button_pressed = now.has(r[0])
		b.toggled.connect(func(on: bool) -> void: give(peer, r[0], on))
		row.add_child(b)
		boxes.append(b)
	_boxes[peer] = boxes
	for e: Array in [["Everything", true], ["Nothing", false]]:
		var q := Button.new()
		q.text = e[0]
		q.pressed.connect(func() -> void: give(peer, "", e[1]))
		top.add_child(q)
	if peer > 0:
		var u := Button.new()
		u.text = "Same as the others"
		u.tooltip_text = "Forget what you picked for him. He gets what your friends or everyone else get."
		u.pressed.connect(func() -> void: forget(peer))
		top.add_child(u)
		var k := Button.new()
		k.text = "Kick"
		k.pressed.connect(func() -> void: _net().call("kick", peer))
		top.add_child(k)

# ---------- the Dev tab ----------

const PAGES := ["Player", "Places", "Events", "View", "More"]
var _page := "Player"

func any_dev() -> bool:
	return ["god", "fly", "teleport", "speed", "weather", "look"].any(may)

func dev_tab(body: Control) -> void:
	var st := _settings()
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	var bar := HFlowContainer.new()
	var on := CheckButton.new()
	on.text = "Developer mode"
	on.tooltip_text = "God mode and flying only work while this is on. It also turns on the dev keys, for example F1 for the game's own dev menu and X to delete what you look at."
	on.button_pressed = bool(get_node(^"/root/Core").call("is_dev"))
	bar.add_child(on)
	body.add_child(bar)
	body.add_child(scroll)
	var box: LocalRows = LocalRows.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	st.connect("changed", box.sync_value)
	on.toggled.connect(func(now: bool) -> void:
		st.call("set_value", "dev/enabled", now)
		_fill(box))
	var group := ButtonGroup.new()
	for p: String in PAGES:
		var b := Button.new()
		b.text = p
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = p == _page
		b.pressed.connect(func() -> void:
			_page = p
			_fill(box))
		bar.add_child(b)
	_fill(box)

class LocalRows extends VBoxContainer:
	var by_key := {}
	func sync_value(key: String, value: Variant) -> void:
		var row: Variant = by_key.get(key)
		if is_instance_valid(row) and row.has_method("update"):
			row.call("update", value)

func _fill(box: LocalRows) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	box.by_key.clear()
	if not bool(get_node(^"/root/Core").call("is_dev")):
		_say(box, "Turn on developer mode to use these.")
		return
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	match _page:
		"Player":
			_player(box, tools)
		"Places":
			_places(box, tools)
		"Events":
			_dev_buttons(box, func(h: String) -> bool: return h == "Events", "weather")
		"View":
			_rows(box, func(k: String) -> bool: return not k in ["dev/enabled", "dev/god_mode", "dev/fly_speed", "dev/time_scale"], "look")
		"More":
			_dev_buttons(box, func(h: String) -> bool: return h != "Events" and not h.begins_with("Places") and (h != "Saving" or host()), "look")
			if host():
				_buttons(box, [["Undo the last spawn or delete", func() -> void: _toast(str(tools.call("undo")))], ["Open the save folder", func() -> void: OS.shell_show_in_file_manager(ProjectSettings.globalize_path("user://"))]])
	if box.get_child_count() == 0:
		_say(box, "The host doesn't allow these.")

func _say(box: Control, t: String) -> void:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(l)

func _buttons(box: Control, list: Array) -> void:
	var row := HFlowContainer.new()
	box.add_child(row)
	for e: Array in list:
		var b := Button.new()
		b.text = e[0]
		b.pressed.connect(e[1])
		row.add_child(b)

func _rows(box: LocalRows, which: Callable, right: String) -> void:
	var path := "res://addons/alapok_menu/setting_row.gd"
	if not may(right) or not ResourceLoader.exists(path):
		return
	var heading := ""
	var defs: Array = _settings().call("get_page_defs", "Developer", true)
	for d: Variant in defs:
		if not which.call(str(d.key)):
			continue
		if str(d.group) != heading:
			heading = str(d.group)
			box.add_child(HSeparator.new())
			_say(box, heading)
		var r := (load(path) as GDScript).new(d, true) as Control
		box.add_child(r)
		glovebox.get_node("ModMenu").call("roomy", r, d)
		box.by_key[str(d.key)] = r

func _dev_buttons(box: Control, which: Callable, right: String) -> void:
	if not may(right):
		return
	var by := {}
	for e: Dictionary in get_node(^"/root/Menu").get("dev_buttons"):
		if (int(e.node) == 0 or is_instance_id_valid(e.node)) and which.call(str(e.heading)):
			(by.get_or_add(str(e.heading), []) as Array).append([str(e.text), e.action])
	for h: String in by:
		_say(box, h.trim_prefix("Places/"))
		_buttons(box, by[h])

func _player(box: LocalRows, tools: Node) -> void:
	_rows(box, func(k: String) -> bool: return k == "dev/god_mode", "god")
	if may("fly"):
		var me: Node = tools.call("find_player")
		var b := CheckButton.new()
		b.text = "Fly through everything"
		b.tooltip_text = "Move as usual, jump goes up and crouch goes down."
		b.button_pressed = bool(tools.call("is_noclip", me))
		b.toggled.connect(func(_on: bool) -> void: tools.call("toggle_noclip"))
		box.add_child(b)
	_rows(box, func(k: String) -> bool: return k == "dev/fly_speed", "fly")
	_rows(box, func(k: String) -> bool: return k == "dev/time_scale", "speed")
	if host():
		_buttons(box, [["Restart the world", func() -> void:
			get_node(^"/root/Menu").call("close")
			get_node(^"/root/Core").call("restart_scene")]])

func _go(what: Callable) -> void:
	get_node(^"/root/Menu").call("close")
	what.call()

func _places(box: Control, tools: Node) -> void:
	var places: Node = tools.get("places")
	if not may("teleport") or places == null:
		return
	_buttons(box, [["To where I look", _go.bind(func() -> void: tools.call("teleport_to_aim"))], ["Back to where I started", _go.bind(func() -> void: places.call("go_to_start"))]])
	_dev_buttons(box, func(h: String) -> bool: return h.begins_with("Places"), "teleport")
	var cars: Array = places.call("vehicles")
	cars.sort_custom(func(a: Node3D, b: Node3D) -> bool: return places.call("distance_to", a) < places.call("distance_to", b))
	_say(box, "Vehicles" if not cars.is_empty() else "No vehicles here")
	for v: Node3D in cars.slice(0, 40):
		var row := HBoxContainer.new()
		box.add_child(row)
		var l := Label.new()
		l.text = "%s, %d m" % [_car_name(v), roundi(places.call("distance_to", v))]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		for w: Array in [["Beside", "go_beside"], ["Inside", "go_inside"], ["On top", "go_on"]]:
			var b := Button.new()
			b.text = w[0]
			b.pressed.connect(_go.bind(func() -> void:
				if is_instance_valid(v):
					places.call(w[1], v)))
			row.add_child(b)

func _car_name(v: Node) -> String:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	for t: Dictionary in tools.get("spawnables"):
		if t.what is PackedScene and (t.what as PackedScene).resource_path == v.scene_file_path and v.scene_file_path != "":
			return str(t.label)
	return v.scene_file_path.get_file().get_basename() if v.scene_file_path != "" else str(v.name)
