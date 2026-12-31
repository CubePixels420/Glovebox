extends Node
# Police cars parked along the road, each with an officer in it. The host runs them, for everybody. They stay where they are, unless
# somebody comes near who shot a person in the last five minutes.

const MAN := "res://addons/tld_items/tld_munkas.tscn"
const PEACEFUL := preload("res://addons/tld_items/tld_peaceful.gd")
const LIVING := preload("res://addons/tld_items/tld_living.gd")
const PART := "res://addons/tld_items/car01_part.tscn"
const Livery := preload("livery.gd")
const Roof := preload("roof.gd")
const Siren := preload("siren.gd")
const Paint := preload("paint.gd")
const Beacon := preload("beacon.gd")
const Dress := preload("dress.gd")
const CAR := "res://addons/tld_items/cars/car05_full.tscn"
const KEY := "glovebox_police"
const WANTED := 300.0        # seconds
const SPOTS := 150.0         # metres at which they notice somebody who's wanted
const NEAR_SHOT := 30.0      # whoever fires this close to one of them doesn't have to hit anybody
const BEHIND := 270.0        # one who drops back this far turns up behind him again
const GONE := 650.0
const PASSED := 450.0        # one that's parked goes when everybody is this far away
const MANY := 12            # of them at once, however many you ask for
const LEFT := 120.0          # seconds a car may stand about with nobody to it

var glovebox: Node
var often := 1.0
var long := 5.0             # minutes they keep at it once they've seen him
var rows: Array[Dictionary] = []     # { car, man, pilot, still, at, far }
var wanted := {}             # peer: { until, lost, chased }
var _farmers: Node
var _officer: PackedScene
var _plain: PackedScene
var Cruiser: GDScript
var _colors := 0
var _t := 0.0
var _place_t := 0.0
var _marks: Array[float] = []   # where along the road there was one
var _gap := randf_range(1500.0, 3000.0)
var _health := {}            # person: how he was
var _gun: Node               # the game's node for guns
var _shots: Array[AudioStreamPlayer3D] = []

func _ready() -> void:
	var here := (get_script() as Script).resource_path.get_base_dir()
	const GLASS := "res://addons/tld_items/tld_glass.gd"
	var tough := load(here.path_join("tough.gd")) as GDScript if ResourceLoader.exists(GLASS) else null
	if tough and tough.can_instantiate():
		tough.take_over_path(GLASS)
	_kit()
	_farmers = get_node_or_null(^"/root/Glovebox/farmers")
	if _farmers == null or _farmers.get("Man") == null or not ResourceLoader.exists(CAR):
		glovebox.say("The police need the farmers mod, so there won't be any.")
		return
	Cruiser = load(here.path_join("cruiser.gd")) as GDScript
	# The farmers' script sits at the path of the game's own. For a moment it goes back to its own, or the officer would be built on a second copy of it.
	var man: GDScript = _farmers.get("Man")
	var was := man.resource_path
	man.take_over_path("res://glovebox/mods/farmers/man.gd")
	var Officer := load(here.path_join("officer.gd")) as GDScript
	man.take_over_path(was)
	if Cruiser == null or Officer == null or not Cruiser.can_instantiate() or not Officer.can_instantiate():
		glovebox.say("The police didn't load.")
		Cruiser = null
		return
	_plain = load(MAN)
	var one := _plain.instantiate()
	one.set_script(Officer)
	_officer = PackedScene.new()
	_officer.pack(one)
	one.free()
	glovebox.add_slider("world/police", "Police", "How many police cars are parked along the road. 1 is one every one and a half to three kilometers, 2 is twice as many, 0 is none.", 0.0, 5.0, 0.25, 1.0, func(v: float) -> void: often = v, "World")
	glovebox.add_slider("world/police_minutes", "Police chases", "How many minutes the police keep chasing you once they've seen you, however far you get. Every time you shoot somebody it starts again.", 1.0, 60.0, 1.0, 5.0, func(v: float) -> void: long = v, "World")
	for e: Array in [["Police car", "car", "A police car with nobody in it. It's yours. H turns the lights and the siren on and off.", "Vehicles"], ["Police car with an officer", "patrol", "Parked where you look, with an officer in it. He stays there until somebody near him shoots a person.", "Vehicles"],
			["Police officer", "man", "On foot, with a revolver. He leaves you alone until you shoot somebody.", "NPC"]]:
		glovebox.add_item(e[0], _ordered.bind(e[1]), e[2], e[3])
		glovebox.items[-1]["found"] = { chance = 0.0 }
		if FileAccess.file_exists(here.path_join(e[1] + ".png")):
			glovebox.items[-1]["picture"] = here.path_join(e[1] + ".png")
	glovebox.add_tool("Park a police car", _event.bind("park"), "Puts a parked police car beside the road ahead of you. In somebody else's game the host has to allow it.")
	var menu := get_node_or_null(^"/root/Menu")
	if menu and menu.has_method("add_dev_button"):
		menu.call("add_dev_button", "glovebox_police_park", "Police: park a car down the road", _event.bind("park"), "Events")
		menu.call("add_dev_button", "glovebox_police_chase", "Police: chase me", _event.bind("chase"), "Events")
		menu.call("add_dev_button", "glovebox_police_off", "Police: call off the chase", _event.bind("off"), "Events")
	var net := _net()
	if net:
		net.connect(&"big_message", _heard)

# The lights for your own cars. Which colors they have is on their settings.
func _kit() -> void:
	Siren.define()
	_colors = clampi(int(glovebox.kept("police_colors", 0)), 0, Beacon.COLORS.size() - 1)
	glovebox.add_panel(func() -> Control:
		var row := HFlowContainer.new()
		row.name = "PoliceLights"
		var l := Label.new()
		l.text = "Colors"
		row.add_child(l)
		var o := OptionButton.new()
		for c: Array in Beacon.COLORS:
			o.add_item(c[0])
		o.selected = _colors
		o.item_selected.connect(func(i: int) -> void:
			_colors = i
			glovebox.keep("police_colors", i))
		row.add_child(o)
		return row, "Police lights")
	glovebox.add_panel(_paint_panel, "Police paint")
	for k: Array in [["Classic", "Two colored domes with turning mirrors inside and a loudspeaker in the middle."], ["Led", "Flat, with rows of LEDs that flash."], ["Dome", "One small lamp with a magnet."]]:
		glovebox.add_item(Roof.NAMES[k[0]], func() -> Dictionary: return { scene = PART, data = Roof.data(k[0], _colors) }, k[1] + " Fits the roof of any car, bus or truck: hold it, look at the roof and press F. H is the siren, hold H for the horn, J is only the lights. The settings icon has the colors.", "Vehicle parts", "Police lights")
		glovebox.items[-1]["picture"] = Beacon.DIR + "bar-%s.png" % str(k[0]).to_lower()
		glovebox.items[-1]["found"] = { chance = 0.25 }

func _paint_panel() -> Control:
	var row := HFlowContainer.new()
	row.name = "PolicePaint"
	for i in Paint.STYLES.size():
		var b := Button.new()
		b.text = Paint.STYLES[i] if i > 0 else "Take it off"
		b.tooltip_text = "For the car, bus, plane or helicopter you're looking at."
		b.pressed.connect(func() -> void:
			var car := _looked_at()
			var c := car.get_node_or_null(^"GloveboxLivery") if car else null
			if c:
				c.call("be", i)
			else:
				Core.toast("Look at a car first."))
		row.add_child(b)
	return row

func _looked_at() -> Node:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var n: Node = (tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	return n

# ---------- by hand ----------

# From the menu. The host makes it himself, because an officer needs more than the game's own list can give.
func _ordered(what: String) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var hit: Dictionary = get_node(^"/root/Menu").get("dev_tools").call("aim")
	var ahead := -cam.global_basis.z
	var at: Vector3 = hit.position if not hit.is_empty() else cam.global_position + ahead * 6.0
	var turn := atan2(-ahead.x, -ahead.z)
	if _host():
		_bring(what, at, turn)
	else:
		_net().call("send_big", 1, KEY, ["bring", what, FloatingOrigin.to_world_of(get_tree().current_scene, at), turn])
	return false         # the menu has nothing left to do

func _bring(what: String, at: Vector3, turn: float) -> void:
	if Cruiser == null or get_tree().current_scene == null:
		return
	if what == "man":
		if rows.size() < MANY:
			var man := _recruit(Transform3D(Basis(Vector3.UP, turn + PI), at + Vector3.UP * 0.15))
			if man:
				rows.append({ car = null, man = man, pilot = null, still = 0.0, at = at, far = 0.0, put = true })
		return
	# Side on, so you see all of it, and not on your toes.
	var xf := Transform3D(Basis(Vector3.UP, turn + PI * 0.5), at + Vector3.UP * 0.9)
	if what == "patrol":
		if rows.size() < MANY and _put(xf):
			rows[-1]["put"] = true
	elif what == "car":
		var car: Node3D = _farmers.call("_make", CAR, xf, { wear = 0, paint = 7 })
		if car:
			car.set_meta(&"claimed", true)      # nobody's on duty in it
			car.set("fuel", 25.0 if car.get("fuel_cap") == null else float(car.get("fuel_cap")) * 0.7)
			if "oil_cap" in car:
				car.set("oil", float(car.get("oil_cap")))
			for i in 40:
				if not is_instance_valid(car):
					return
				var badge := car.get_node_or_null(^"GloveboxPolice")
				if badge:
					badge.call("be", true, false)
					return
				await get_tree().process_frame

# The buttons on the Events page. Somebody with the right to it can press them in your game too.
func _event(what: String) -> void:
	if _host():
		_happens(what, _my_id())
	else:
		_net().call("send_big", 1, KEY, ["event", what])

func _happens(what: String, peer: int) -> void:
	if Cruiser == null:
		return
	var p := player_of(peer)
	match what:
		"park":
			_tell(peer, "A police car is parked a bit further down the road." if send(p) else "There's no room beside the road here. Try again a bit further on.")
		"chase":
			if PEACEFUL.on():
				_tell(peer, "The game is set to peaceful, so the police leave you alone.")
				return
			if p and not rows.any(func(r: Dictionary) -> bool: return is_instance_valid(r.man) and not r.man.is_dead() and r.man.global_position.distance_to(p.global_position) < SPOTS):
				if not send(p):
					_tell(peer, "There's no room beside the road here. Try again a bit further on.")
					return
			accuse(peer, "The police are coming for you.", true)
		"off":
			for q: int in wanted.keys():
				acquit(q, "The police have given up looking for you.")

func _may(peer: int, right: String) -> bool:
	var rights := get_node_or_null(^"/root/Glovebox/Rights")
	return rights != null and bool(rights.call("lets", peer, right))

func car_added(car: Node) -> void:
	if not car.has_node(^"GloveboxLivery"):
		var c := Paint.new()
		c.name = "GloveboxLivery"
		c.car = car
		car.add_child(c)
	# Anything with a roof takes the lights. What flies has its own lamps, and a trailer nobody to switch them on.
	if not str(car.get("vclass")) in ["bike", "trailer"] and not car.has_method("tail_dead") and not car.has_method("acro") and not car.has_node(^"GloveboxSiren"):
		Roof.put_on(car)
		var q := Siren.new()
		q.name = "GloveboxSiren"
		q.car = car
		car.add_child(q)
	if car.scene_file_path != CAR:
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(car) and car.is_inside_tree() and not car.has_node(^"GloveboxPolice"):
		var l := Livery.new()
		l.name = "GloveboxPolice"
		l.car = car
		car.add_child(l)

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	return _net() != null and bool(_net().call("is_online"))

func _host() -> bool:
	return not _online() or bool(_net().call("is_server"))

func _my_id() -> int:
	return int(_net().call("my_id")) if _online() else 0

func peer_of(p: Node) -> int:
	var e := p.get_node_or_null(^"NetEntity")
	return int(e.get("player_peer")) if e and _online() else 0

# Guests aren't in the game's group of players, so they're looked up by their number.
func _players() -> Array[Node3D]:
	var out: Array[Node3D] = _farmers.call("_players")
	if _online():
		for peer: int in (_net().get("players") as Dictionary):
			var p := _net().call("player_node", peer) as Node3D
			if p and p.is_inside_tree() and not out.has(p):
				out.append(p)
	return out

func player_of(peer: int) -> Node3D:
	for p in _players():
		if peer_of(p) == peer:
			return p
	return _net().call("player_node", peer) as Node3D if peer != 0 and _online() else null

# ---------- who is wanted ----------

# The gun code calls this in the game of whoever fired, when his bullet hits a person.
func shot_somebody(o: Node) -> void:
	var n := o
	while n and not n.is_in_group(&"player") and not n.is_in_group(&"tld_munkas") and not n.has_node(^"HumanModel") and not _is_ours(n):
		n = n.get_parent()
	if n == null:
		return
	if _host():
		accuse(_my_id())
	else:
		_net().call("send_big", 1, KEY, ["shot"])

# A police car with its officer still about.
func _is_ours(n: Node) -> bool:
	var badge := n.get_node_or_null(^"GloveboxPolice")
	return badge != null and badge.on and not n.has_meta(&"claimed")

func accuse(peer: int, why := "You shot somebody. The police are looking for you.", always := false) -> void:
	if often <= 0.0 and rows.is_empty() and not always or not _host() or Cruiser == null or PEACEFUL.on():
		return
	var had: bool = wanted.has(peer)
	var chased: bool = had and wanted[peer].chased
	wanted[peer] = { until = maxf(wanted[peer].until if had else 0.0, Time.get_ticks_msec() / 1000.0 + (long * 60.0 if chased else WANTED)), chased = chased }
	if not had:
		_tell(peer, why)

func acquit(peer: int, why: String) -> void:
	if wanted.erase(peer) and why != "":
		_tell(peer, why)

func _tell(peer: int, text: String) -> void:
	if peer == _my_id():
		get_node(^"/root/Core").call("toast", text)
	elif _online():
		_net().call("send_big", peer, KEY, ["say", text])

func _heard(sender: int, kind: String, v: Variant) -> void:
	if kind != KEY or not v is Array or v.is_empty():
		return
	if v[0] is String and v[0] == "shot" and _host():
		accuse(sender)
	elif v[0] is String and v[0] == "bring" and _host():
		if v.size() == 4 and v[1] is String and v[2] is Vector3 and (v[2] as Vector3).is_finite() and v[3] is float and _may(sender, "spawn"):
			_bring(v[1], FloatingOrigin.to_local_of(get_tree().current_scene, v[2]), v[3])
	elif v[0] is String and v[0] == "event" and _host():
		if v.size() == 2 and v[1] is String and _may(sender, "weather"):
			_happens(v[1], sender)
	elif sender == 1 and v[0] is String and v[0] == "say" and v.size() == 2 and v[1] is String:
		get_node(^"/root/Core").call("toast", (v[1] as String).left(120))
	elif sender == 1 and v[0] is String and v[0] == "bang" and v.size() == 3 and v[1] is Vector3 and v[2] is Vector3 and get_tree().current_scene:
		var sc := get_tree().current_scene as Node3D
		show_shot(FloatingOrigin.to_local_of(sc, v[1]), FloatingOrigin.to_local_of(sc, v[2]))

# Without the gun code's help, and for guests who don't have Glovebox: somebody drops in health right after somebody fired.
func _look_for_crimes() -> void:
	for m: Node in get_tree().get_nodes_in_group(&"tld_munkas"):
		var h := float(m.get("health"))
		var had: float = _health.get(m.get_instance_id(), h)
		_health[m.get_instance_id()] = h
		if h > had - 0.9:
			continue
		var fired := _just_fired()
		var best: Node3D = null
		var off := 0.35
		for p: Node3D in fired:
			var to: Vector3 = (m as Node3D).global_position + Vector3.UP * 1.1 - p.call("eye_position")
			var a: float = to.angle_to(-(p.call("look_basis") as Basis).z)
			if a < off or fired.size() == 1 and a < 1.2:
				off = a
				best = p
		if best:
			accuse(peer_of(best))
	if _health.size() > 60:
		_health.clear()
	# Firing at a police car, or right next to one.
	if rows.is_empty():
		return
	for p in _just_fired():
		var eye: Vector3 = p.call("eye_position")
		var dir := -(p.call("look_basis") as Basis).z
		for r: Dictionary in rows:
			if not is_instance_valid(r.man) or r.man.is_dead():
				continue
			var at := (r.car as Node3D).global_position + Vector3.UP * 0.3 if is_instance_valid(r.car) else (r.man as Node3D).global_position + Vector3.UP
			var d := eye.distance_to(at)
			if d < NEAR_SHOT or d < SPOTS and Geometry3D.get_closest_point_to_segment(at, eye, eye + dir * SPOTS).distance_to(at) < 1.6:
				accuse(peer_of(p), "The police heard you shoot.")

# Who has pulled a trigger in the last half second.
func _just_fired() -> Array[Node3D]:
	var now := Time.get_ticks_msec() / 1000.0
	var out: Array[Node3D] = []
	var all := []
	for p in _players():
		var it := p.get_node_or_null(^"Interactor")
		if it and is_instance_valid(it.get("held")):
			all.append([it.get("held"), p])
	if _online():
		for e: Node in (_net().get("entities") as Dictionary).values():
			var b: Variant = e.get("body")
			if is_instance_valid(b) and b is RigidBody3D and b.has_meta(&"fa_fired_t"):
				all.append([b, player_of(int(e.get("owner_peer")))])
	for a: Array in all:
		if a[1] != null and (a[0] as Node).has_meta(&"fa_fired_t") and now - float((a[0] as Node).get_meta(&"fa_fired_t")) < 0.6 and not out.has(a[1]):
			out.append(a[1])
	return out

# ---------- on the road ----------

# One beside the road ahead of the player here, by hand.
func send(p: Node3D = null) -> bool:
	if p == null:
		for q in _players():
			if q.get("remote") != true:
				p = q
	if p == null or not _host() or Cruiser == null or _farmers.call("_road") == null or rows.size() >= MANY:
		return false
	var w := FloatingOrigin.to_world_of(p, p.global_position)
	var s: float = _farmers.call("_along", w, int(p.get_instance_id()))
	var l: Array = _farmers.call("_line", s)
	if Vector2(l[0].x - w.x, l[0].z - w.z).length() > 60.0:
		return false
	var on := 1.0 if (l[1] as Vector3).dot(-(p.call("look_basis") as Basis).z) >= 0.0 else -1.0
	return _park_at(s, on, [70.0, 90.0, 110.0, 130.0, 50.0], p, false)

# While somebody travels, there's one every now and then, far enough ahead that nobody sees it appear.
func _place() -> void:
	if alive() >= 1 + ceili(often):
		return
	var all: Array[float] = []
	for p in _players():
		var w := FloatingOrigin.to_world_of(p, p.global_position)
		var s: float = _farmers.call("_along", w, int(p.get_instance_id()))
		all.append(s)
		if _marks.is_empty():
			_marks.append(s - randf_range(0.0, 1000.0))
		var l: Array = _farmers.call("_line", s)
		var v: Vector3 = _farmers.call("_moving", p)
		if v.length() < 2.0 or Vector2(l[0].x - w.x, l[0].z - w.z).length() > 60.0:
			continue
		var on := 1.0 if (l[1] as Vector3).dot(v) >= 0.0 else -1.0
		if _marks.any(func(m: float) -> bool: return absf(m - (s + on * 350.0)) < _gap / often):
			continue
		if _park_at(s, on, [400.0, 375.0, 350.0, 325.0, 300.0], p, true):
			return
	_marks = _marks.filter(func(m: float) -> bool: return all.any(func(s: float) -> bool: return absf(m - s) < 6000.0))

func _park_at(s: float, on: float, far: Array, p: Node3D, hide: bool) -> bool:
	var seen: Variant = null
	var at := 0.0
	var way := on if randf() < 0.5 else -on
	for d: float in far:
		var xf: Variant = _verge(s + on * d, way, p)
		if xf == null:
			continue
		if seen == null or hide and bool(_farmers.call("_hidden", xf)):
			seen = xf
			at = s + on * d
			if not hide or bool(_farmers.call("_hidden", xf)):
				break
	if seen == null or not _put(seen):
		return false
	_marks.append(at)
	_gap = randf_range(1500.0, 3000.0)
	return true

# A place beside the road, off the lane, level, with nothing on it.
func _verge(s: float, way: float, p: Node3D) -> Variant:
	var l: Array = _farmers.call("_line", s)
	var dir := (l[1] as Vector3) * way
	var at := FloatingOrigin.to_local_of(p, (l[0] as Vector3) + dir.cross(Vector3.UP).normalized() * 6.0)
	var side := dir.cross(Vector3.UP).normalized()
	var space := p.get_world_3d().direct_space_state
	var ys: Array[float] = []
	for o: Vector3 in [dir * 1.6 + side * 0.8, dir * 1.6 - side * 0.8, dir * -1.6 + side * 0.8, dir * -1.6 - side * 0.8]:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + o + Vector3.UP * 8.0, at + o + Vector3.DOWN * 12.0, Layers.WORLD))
		if hit.is_empty() or (hit.normal as Vector3).y < 0.9:
			return null
		ys.append((hit.position as Vector3).y)
	if ys.max() - ys.min() > 0.6:
		return null
	at.y = ys.max() + 0.9
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(2.6, 1.2, 6.0)
	q.shape = b
	q.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), at + Vector3.UP * 0.6)
	q.collision_mask = Layers.WORLD | Layers.VEHICLES | Layers.PROPS | Layers.CHARACTERS
	return null if not space.intersect_shape(q, 1).is_empty() else Transform3D(Basis.looking_at(dir, Vector3.UP), at)

func alive() -> int:
	return rows.filter(func(r: Dictionary) -> bool: return is_instance_valid(r.man) and not r.man.is_dead()).size()

# The game makes a farmer. Here, and only here, he gets an officer's head. The others only see how he looks.
func _recruit(xf: Transform3D) -> Node3D:
	_officer.take_over_path(MAN)
	var man: Node3D = _farmers.call("_make", MAN, xf, { glovebox_police = true })
	_plain.take_over_path(MAN)
	if man == null or not man.has_method("on_duty"):
		_farmers.call("_away", man)
		return null
	man.set("mod", self)
	man.set_meta(&"glovebox_police", true)
	man.set_meta(&"keep_physics", true)
	return man

func _put(xf: Transform3D) -> bool:
	var car: Node3D = _farmers.call("_make", CAR, xf, { wear = 0, paint = 7 })
	if car == null:
		return false
	var man := _recruit(xf.translated_local(Vector3(-1.6, 0, 0)))
	if man == null:
		_farmers.call("_away", car)
		return false
	car.set_meta(&"glovebox_police", true)
	car.set_meta(&"keep_physics", true)
	var pilot: Node3D = Cruiser.new()
	pilot.name = "OfficerAtTheWheel"
	pilot.car = car
	pilot.man = man
	pilot.farmers = _farmers
	car.add_child(pilot)
	man.pilot = pilot
	car.set("fuel", 25.0 if car.get("fuel_cap") == null else float(car.get("fuel_cap")) * 0.7)
	if "oil_cap" in car:
		car.set("oil", float(car.get("oil_cap")))
	man.sit(car)
	pilot.park()
	rows.append({ car = car, man = man, pilot = pilot, still = 0.0, at = car.global_position, far = 0.0 })
	return true

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or Cruiser == null:
		return
	_t = 0.25
	var sc := get_tree().current_scene
	if sc == null or sc.get("menu_mode") == true:
		rows.clear()
		wanted.clear()
		_marks.clear()
		return
	_put_on()
	if not _host():
		return
	if _farmers.call("_road") == null:
		rows.clear()
		return
	_look_for_crimes()
	var now := Time.get_ticks_msec() / 1000.0
	for peer: int in wanted.keys():
		var p := player_of(peer)
		if p == null or LIVING.dead(self, p) or PEACEFUL.on():
			acquit(peer, "")
		elif now > wanted[peer].until:
			acquit(peer, "The police have given up looking for you.")
	for r: Dictionary in rows.duplicate():
		_watch(r, 0.25)
	_place_t -= 0.25
	if _place_t <= 0.0 and often > 0.0:
		_place_t = 1.5
		_place()

# Whom this officer is after now: the nearest one who's wanted and close enough, and then he stays on him.
func quarry_for(man: Node3D, now: Node3D) -> Node3D:
	if now and is_instance_valid(now) and wanted.has(peer_of(now)):
		return now
	var best: Node3D = null
	var near := SPOTS
	for peer: int in wanted:
		var p := player_of(peer)
		if p and p.global_position.distance_to(man.global_position) < near:
			near = p.global_position.distance_to(man.global_position)
			best = p
	return best

func _watch(r: Dictionary, dt: float) -> void:
	var lives: bool = is_instance_valid(r.man) and not r.man.is_dead()
	if not is_instance_valid(r.car):
		if lives and _far_from_all(r.man) > (PASSED if r.get("put", false) else 80.0):
			_farmers.call("_away", r.man)
			lives = false
		if not lives:
			rows.erase(r)
			return
		r.man.quarry = quarry_for(r.man, r.man.quarry)
		_seen_by(r.man.quarry)
		return
	var car := r.car as RigidBody3D
	var badge := car.get_node_or_null(^"GloveboxPolice")
	if badge and not badge.on:
		badge.call("be", true, false)
	# Somebody else at the wheel: it's his now.
	var at: Variant = car.call("driver")
	if at != null and not (is_instance_valid(r.man) and is_same(at, r.man)):
		car.remove_meta(&"keep_physics")
		car.set_meta(&"claimed", true)
		if badge and badge.siren:
			badge.call("be", true, false)
		if is_instance_valid(r.pilot):
			r.pilot.queue_free()
		if lives:
			r.man.pilot = null
			r.man.car = null
			r.car = null
		else:
			rows.erase(r)
		return
	r.back = float(r.get("back", 0.0)) - dt
	var after := lives and _chasing(r)
	if after and r.back <= 0.0:
		r.back = 7.0 if _catch_up(r) else 0.5
	var gap := _far_from_all(car)
	var waits: bool = lives and is_instance_valid(r.pilot) and r.pilot.parked
	r.far = r.far + dt if car.freeze and gap > 250.0 and not waits else 0.0
	if not after and (gap > (PASSED if waits else GONE) or r.far > 4.0):
		_farmers.call("_away", car)
		if lives:
			_farmers.call("_away", r.man)
		rows.erase(r)
		return
	if not lives:
		# Shot at the wheel: the siren stays on until the car has come to rest.
		if badge and badge.siren and (at == null or car.linear_velocity.length() < 1.0):
			badge.call("be", true, false)
		if is_instance_valid(r.pilot):
			r.pilot.queue_free()
	r.still = 0.0 if car.global_position.distance_to(r.at) > 1.5 or lives and r.man.global_position.distance_to(car.global_position) < 80.0 else r.still + dt
	if r.still == 0.0:
		r.at = car.global_position
	if r.still > LEFT:
		_farmers.call("_away", car)
		if lives:
			_farmers.call("_away", r.man)
		rows.erase(r)
		return
	if not lives:
		return
	# In the dark and in a dust storm he drives with his lights on.
	_farmers.call("_lamps", car, r.man if at != null and not waits else null)
	if waits and car.get("lights_on") == true:
		car.set("lights_on", false)
	var q := quarry_for(r.man, r.man.quarry)
	r.man.quarry = q
	if badge and badge.siren != (q != null):
		badge.call("be", true, q != null)
	_seen_by(q)

# He's after somebody who has left him far behind.
func _chasing(r: Dictionary) -> bool:
	var q: Variant = r.man.quarry
	return is_instance_valid(q) and wanted.has(peer_of(q)) and wanted[peer_of(q)].chased and is_instance_valid(r.pilot) and (r.car as Node3D).global_position.distance_to(q.global_position) > BEHIND

# The ground is only there near players, so a car that far back couldn't drive on. It comes up the road behind him again, out of his sight.
func _catch_up(r: Dictionary) -> bool:
	var q: Node3D = r.man.quarry
	var v: Vector3 = _farmers.call("_moving", q)
	var look := v if v.length() > 3.0 else -(q.call("look_basis") as Basis).z
	var s: float = _farmers.call("_along", FloatingOrigin.to_world_of(q, q.global_position), int(q.get_instance_id()))
	var way := 1.0 if ((_farmers.call("_line", s) as Array)[1] as Vector3).dot(look) >= 0.0 else -1.0
	var places := []
	for d: float in [230.0, 210.0, 250.0, 190.0, 170.0]:
		places.append(_farmers.call("_spot", s - way * d, way, q))
	# He's out in the desert: across the sand then, from behind him.
	for a: float in [0.0, 0.3, -0.3, 0.7, -0.7, 1.2, -1.2, 2.2, -2.2, PI]:
		places.append(_open_ground(q, look.rotated(Vector3.UP, a)))
	for xf: Variant in places:
		if xf == null:
			continue
		var at := (xf as Transform3D).origin
		var off := at.distance_to(q.global_position)
		if off < 150.0 or off > BEHIND or _far_from_all_at(at) < 130.0:
			continue
		var car := r.car as RigidBody3D
		if not r.man.at_wheel():
			r.man.sit(car)
			if not r.man.at_wheel():
				return false
		car.global_transform = xf
		car.linear_velocity = -(xf as Transform3D).basis.z * clampf(v.length() + 5.0, 14.0, 54.0)
		car.angular_velocity = Vector3.ZERO
		car.reset_physics_interpolation()
		car.set("handbrake_on", false)
		r.pilot.fresh()
		r.at = at
		r.far = 0.0
		return true
	return false

# Flat enough and free, 220 metres behind him, facing him.
func _open_ground(q: Node3D, look: Vector3) -> Variant:
	var dir := (look * Vector3(1, 0, 1)).normalized()
	if dir == Vector3.ZERO:
		return null
	var at := q.global_position - dir * 220.0
	var space := q.get_world_3d().direct_space_state
	var ys: Array[float] = []
	for o: Vector3 in [Vector3.ZERO, dir * 2.4, dir * -2.4, dir.cross(Vector3.UP) * 1.2, dir.cross(Vector3.UP) * -1.2]:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + o + Vector3.UP * 90.0, at + o + Vector3.DOWN * 120.0, Layers.WORLD))
		if hit.is_empty() or (hit.normal as Vector3).y < 0.85:
			return null
		ys.append((hit.position as Vector3).y)
	if ys.max() - ys.min() > 1.2:
		return null
	at.y = ys.max() + 0.95
	var p := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(3.2, 1.3, 7.0)
	p.shape = b
	p.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), at + Vector3.UP * 0.7)
	p.collision_mask = Layers.WORLD | Layers.VEHICLES | Layers.PROPS | Layers.CHARACTERS
	return Transform3D(Basis.looking_at(dir, Vector3.UP), at) if space.intersect_shape(p, 1).is_empty() else null

func _far_from_all_at(at: Vector3) -> float:
	var gap := INF
	for p in _players():
		gap = minf(gap, p.global_position.distance_to(at))
	return gap

func _seen_by(q: Node3D) -> void:
	if q == null:
		return
	var w: Dictionary = wanted[peer_of(q)]
	if not w.chased:
		w.chased = true
		w.until = maxf(w.until, Time.get_ticks_msec() / 1000.0 + long * 60.0)
		_tell(peer_of(q), "The police have seen you. Stop, or get away.")

func _far_from_all(n: Node3D) -> float:
	var gap := INF
	for p in _players():
		gap = minf(gap, p.global_position.distance_to(n.global_position))
	return gap

func officer_died(man: Node3D) -> void:
	var near: Node3D = null
	for p in _players():
		if p.global_position.distance_to(man.global_position) < 60.0 and (near == null or p.global_position.distance_to(man.global_position) < near.global_position.distance_to(man.global_position)):
			near = p
	if near:
		accuse(peer_of(near))
	# He can't be shaken off any more. The next one has to see you first.
	for peer: int in wanted:
		wanted[peer].chased = rows.any(func(r: Dictionary) -> bool: return is_instance_valid(r.man) and not is_same(r.man, man) and not r.man.is_dead() and r.man.quarry != null and peer_of(r.man.quarry) == peer)

# For the button that clears the road: everything of theirs that no player has taken.
func clear() -> int:
	var n := 0
	for r: Dictionary in rows:
		if is_instance_valid(r.man) and not r.man.is_dead():
			_farmers.call("_away", r.man)
		if is_instance_valid(r.car):
			_farmers.call("_away", r.car)
			n += 1
	rows.clear()
	return n

# ---------- how they look and sound ----------

# Everybody's game dresses the officers it can see.
func _put_on() -> void:
	for m: Node in get_tree().get_nodes_in_group(&"tld_munkas"):
		if m.has_node(^"GloveboxOfficer"):
			continue
		var e := m.get_node_or_null(^"NetEntity")
		var d: Variant = e.get("spawn_data") if e else null
		if m.has_meta(&"glovebox_police") or d is Dictionary and d.has("glovebox_police"):
			var x := Dress.new()
			x.name = "GloveboxOfficer"
			x.man = m
			m.add_child(x)

func guns() -> Node:
	if not is_instance_valid(_gun) and get_tree().current_scene:
		_gun = get_tree().current_scene.find_child("Firearm", true, false)
	return _gun

func bang(from: Vector3, to: Vector3) -> void:
	show_shot(from, to)
	if _online():
		var sc := get_tree().current_scene as Node3D
		_net().call("send_big", 0, KEY, ["bang", FloatingOrigin.to_world_of(sc, from), FloatingOrigin.to_world_of(sc, to)])

func show_shot(from: Vector3, to: Vector3) -> void:
	var sc := get_tree().current_scene
	var f := guns()
	if f == null or from.distance_to(to) < 0.3:
		return
	var a := AudioStreamPlayer3D.new()
	var path := str((f.get("SOUNDS") as Dictionary).get("revolver", {}).get("shot", "")) if f.get("SOUNDS") is Dictionary else ""
	if path != "" and ResourceLoader.exists(path):
		a.stream = load(path)
	a.unit_size = 14.0
	a.max_distance = 400.0
	if AudioServer.get_bus_index(&"Effects") >= 0:
		a.bus = &"Effects"
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.8, 0.5)
	l.light_energy = 5.0
	l.omni_range = 6.0
	var t := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.012, 0.012, minf(from.distance_to(to), 9.0))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.85, 0.5, 0.75)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	b.material = m
	t.mesh = b
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for n: Node3D in [a, l, t]:
		sc.add_child(n)
		n.global_position = from
	var dir := (to - from).normalized()
	t.look_at_from_position(from + dir * b.size.z * 0.5, to, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)
	t.set_meta(&"tld_no_wear", true)
	if a.stream:
		a.finished.connect(a.queue_free)
		a.play()
	else:
		a.queue_free()
	var w := create_tween()
	w.tween_property(t, "global_position", to - dir * b.size.z * 0.5, minf(from.distance_to(to) / 400.0, 0.12))
	w.tween_callback(t.queue_free)
	get_tree().create_timer(0.07).timeout.connect(l.queue_free)
