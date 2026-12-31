extends Node
# Handcuffs for the people who live out here. The host's game keeps who wears them and who leads whom, and tells everybody. Everybody
# else asks it. Who's seated where is the car's business, like with players.

const DIR := "res://glovebox/mods/handcuffs/"
const ITEM := DIR + "handcuffs.tscn"
const KEY := "glovebox_cuffs"
const Worn := preload("worn.gd")
const Aim := preload("aim.gd")
const NEAR := 5.0            # metres between you and him, as the host sees it
const CHASE := 3             # what the game calls it when he's after somebody
const CLICK := "res://assets/items/cars/_shared/loff02.ogg"

var glovebox: Node
var _scenes: Array[PackedScene] = []
var _aim: Node3D
var _want := {}              # for guests: the host's list, { number of the man: number of his leader }
var _busy := {}              # men on their way into a car or out of it
var _t := 0.0
var _hinted := {}
var _said := {}

func _ready() -> void:
	var b := RigidBody3D.new()
	b.name = "Handcuffs"
	b.set_script(load(DIR + "cuffs.gd"))
	var s := PackedScene.new()
	s.pack(b)
	b.free()
	s.take_over_path(ITEM)
	_scenes.append(s)
	glovebox.add_item("Handcuffs", ITEM, "Hold them, look at a farmer, a worker or a police officer from close by and click. E takes him along and lets him go again. With him behind you, press E on a seat or a door of a car to put him in, and E on him to take him out. F takes the handcuffs off. Officers carry a pair.", "Weapons")
	glovebox.items[-1]["picture"] = DIR + "handcuffs.png"
	glovebox.items[-1]["found"] = { chance = 0.07 }
	_aim = Aim.new()
	_aim.name = "Aim"
	_aim.mod = self
	add_child(_aim)
	var net := _net()
	if net:
		net.connect(&"big_message", _heard)
		net.connect(&"welcomed", func(peer: int) -> void:
			if host():
				_net().call("send_big", peer, KEY, ["all", _list()]))

# ---------- who's who ----------

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func online() -> bool:
	return _net() != null and bool(_net().call("is_online"))

func host() -> bool:
	return not online() or bool(_net().call("is_server"))

func my_id() -> int:
	return int(_net().call("my_id")) if online() else 0

func me() -> Node3D:
	for p in get_tree().get_nodes_in_group(&"player"):
		if p is Node3D and p.get("remote") != true:
			return p as Node3D
	return null

func player_of(peer: int) -> Node3D:
	if peer == my_id():
		return me()
	var p: Variant = _net().call("player_node", peer) if online() else null
	return p as Node3D if is_instance_valid(p) and (p as Node).is_inside_tree() else null

func sits(p: Node) -> bool:
	return p.get("mode") == CharacterController.Mode.SEATED

func car_of(who: Node) -> Node3D:
	var s: Variant = who.get("seat") if sits(who) else null
	var v: Variant = s.get("vehicle") if is_instance_valid(s) else null
	return v as Node3D if is_instance_valid(v) else null

func _id(n: Node) -> int:
	var e: Variant = _net().call("entity_of", n) if online() and n else null
	return int(e.get("net_id")) if e else 0

func _body(id: Variant) -> Node3D:
	var e: Variant = (_net().get("entities") as Dictionary).get(id) if id is int and online() else null
	var b: Variant = e.get("body") if is_instance_valid(e) else null
	return b as Node3D if is_instance_valid(b) and (b as Node).is_inside_tree() else null

func worn_of(man: Node) -> Node:
	var w: Variant = man.get_meta(Worn.META) if man.has_meta(Worn.META) else null
	return w as Node if is_instance_valid(w) else null

func mine(man: Node) -> bool:
	var w := worn_of(man)
	return w != null and w.leader == my_id()

# Whom you have with you.
func led() -> Node3D:
	var p := me()
	var best: Node3D = null
	for m: Node in get_tree().get_nodes_in_group(&"tld_munkas"):
		if p and mine(m) and car_of(m) == null and not m.call("is_dead") and (best == null or m.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position)):
			best = m
	return best

func _hands(p: Node) -> Node:
	return p.get_node_or_null(^"Interactor") if p else null

func cuffs_of(p: Node) -> Node:
	var it := _hands(p)
	var h: Variant = it.get("held") if it else null
	return h as Node if is_instance_valid(h) and h.has_method("is_cuffs") else null

func holds(item: Node) -> bool:
	var p := me()
	return p != null and is_same(cuffs_of(p), item)

# A door that's locked stays shut for him too.
func shut_off(car: Node, seat: int) -> bool:
	var i := int(car.call("own_door", seat))
	var o: Variant = car.get("openings")[i] if i >= 0 else null
	var locks := car.get_node_or_null(^"GloveboxLocks")
	return o != null and o.mounted and o.amount < 0.25 and locks != null and (locks.get("locked") as Dictionary).has(str(o.name))

# ---------- what you do ----------

# With the cuffs in your hand.
func click() -> void:
	var p := me()
	var c := cuffs_of(p)
	var man: Variant = _aim.on.get("man")
	if c and str(_aim.on.get("kind", "")) == "cuff" and is_instance_valid(man) and worn_of(man) == null:
		ask("cuff", man, c)
		hint("cuffed", "{interact}: take him along or let go of him. {pick_up}: take the handcuffs off. With him behind you, {interact} on a car door or a seat puts him in.")

func ask(what: String, man: Node3D, with: Node = null, seat := -1) -> void:
	if host():
		_do(my_id(), what, man, with, seat)
	else:
		_net().call("send_big", 1, KEY, [what, _id(man), _id(with) if with else 0, seat])

func _input(e: InputEvent) -> void:
	# You look at nothing: E lets go of him.
	if not e.is_action_pressed(&"interact", false) or not Core.mouse_should_be_captured():
		return
	var man := led()
	var p := me()
	var it := _hands(p)
	if man == null or sits(p) or it == null or it.get("target") != null or is_instance_valid(it.get("held")):
		return
	ask("go", man)
	get_viewport().set_input_as_handled()

func hint(id: String, text: String) -> void:
	if not _hinted.has(id):
		_hinted[id] = true
		_toast(text)

func _toast(text: String) -> void:
	Core.toast(str((load("res://addons/tld_items/tld_controls.gd") as GDScript).call("words", TranslationServer.translate(text))))

func _heard(sender: int, kind: String, v: Variant) -> void:
	if kind != KEY or not v is Array or v.size() < 2 or not v[0] is String:
		return
	if host():
		if v.size() != 4 or not v[1] is int or not v[2] is int or not v[3] is int:
			return
		var now := Time.get_ticks_msec()
		if now - int(_said.get(sender, -1000)) < 80:
			return
		_said[sender] = now
		var man := _body(v[1])
		if man and man.is_in_group(&"tld_munkas"):
			_do(sender, v[0], man, _body(v[2]), v[3])
	elif sender == 1 and v[0] == "all" and v[1] is Dictionary:
		_want = v[1]
		_follow()

# ---------- only the host ----------

func _do(peer: int, what: String, man: Node3D, with: Node, seat: int) -> void:
	var p := player_of(peer)
	if p == null or not is_instance_valid(man) or bool(man.call("is_dead")) or p.global_position.distance_to(man.global_position) > NEAR + (3.0 if what in ["go", "seat"] else 0.0) or sits(p):
		return
	var w := worn_of(man)
	match what:
		"cuff":
			if w == null and with and with.has_method("is_cuffs") and (with as Node3D).global_position.distance_to(p.global_position) < 4.0:
				_away(with)
				_cuff(man, peer)
		"come":
			if w and car_of(man) == null and not _busy.has(man):
				w.leader = peer
				_tell()
		"go":
			if w and w.leader == peer:
				let_go(man)
		"off":
			if w and not _busy.has(man):
				_free(man, peer, p)
		"out":
			if w and car_of(man) and not _busy.has(man):
				_out(man, peer)
		"seat":
			if w and w.leader == peer and with is Vehicle and car_of(man) == null and not _busy.has(man) and (with as Node3D).global_position.distance_to(p.global_position) < 9.0 and seat >= 0 and (with as Vehicle).is_free(seat):
				_seat(man, with as Vehicle, seat)

func _cuff(man: Node3D, peer: int) -> void:
	# He's nobody's driver any more: the farmers and the police forget about him.
	for n: String in ["farmers", "police"]:
		var of := get_node_or_null("/root/Glovebox/" + n)
		for r: Variant in (of.get("rows") if of else []):
			if r is Dictionary and is_same(r.get("man"), man):
				r.man = null
	var pilot: Variant = man.get("pilot")
	if is_instance_valid(pilot):
		pilot.queue_free()
	man.set("pilot", null)
	man.set("car", null)
	man.remove_meta(&"keep_physics")
	# The game puts people away who are far off, and gives them back without handcuffs. This keeps him.
	man.set_meta(&"tld_worn", true)
	var v := car_of(man)
	if v and "horn_button" in v:
		v.set("horn_button", false)
	_put_on(man, -1)
	worn_of(man).was = int(man.get("doing"))
	man.call("_say", "notice")
	_tell()
	var police := get_node_or_null(^"/root/Glovebox/police")
	if police and man.has_method("on_duty"):
		man.set("quarry", null)
		police.call("accuse", peer, "You handcuffed a police officer. The police are looking for you.")

func let_go(man: Node3D) -> void:
	var w := worn_of(man)
	if w and w.leader != -1:
		w.leader = -1
		_tell()

func _free(man: Node3D, peer: int, p: Node3D) -> void:
	var v := car_of(man)
	if v:
		v.call("server_set_seat", man, -1)
	var w := worn_of(man)
	var fights: bool = w.was == CHASE
	_take_off(man)
	man.remove_meta(&"tld_worn")
	man.set("home", man.global_position)
	man.set("_goal", man.global_position)
	man.set("_floored", true)
	drop(Transform3D(p.global_basis, p.global_position.lerp(man.global_position, 0.45) + Vector3.UP * 0.9))
	if man.has_method("on_duty"):
		# An officer goes back to work: he's after whoever's wanted.
		man.set_meta(&"keep_physics", true)
		var police := get_node_or_null(^"/root/Glovebox/police")
		if police:
			(police.get("rows") as Array).append({ car = null, man = man, pilot = null, still = 0.0, at = man.global_position, far = 0.0, put = true })
	elif fights:
		man.set("_target", p)
		man.set("doing", CHASE)
	else:
		man.call("_flee_from", p)
	_tell()

# The door opens for him and closes behind him.
func _seat(man: Node3D, car: Vehicle, seat: int) -> void:
	if car.linear_velocity.length() > 1.5 or shut_off(car, seat):
		return
	_busy[man] = true
	var i := car.own_door(seat)
	var o := car.openings[i] as VehicleOpening if i >= 0 else null
	var shut := o != null and o.mounted and o.amount < 0.25
	if shut:
		car.set_opening(i, 1.0)
		await get_tree().create_timer(0.55).timeout
	_busy.erase(man)
	if not is_instance_valid(man) or not is_instance_valid(car) or man.call("is_dead") or worn_of(man) == null or not car.is_free(seat) or car.linear_velocity.length() > 2.5:
		return
	worn_of(man).leader = -1
	car.server_set_seat(man, seat)
	man.set("yaw", 0.0)
	_tell()
	if shut:
		await get_tree().create_timer(0.7).timeout
		if is_instance_valid(car) and is_instance_valid(o) and o.mounted:
			car.set_opening(i, 0.0)

func _out(man: Node3D, peer: int) -> void:
	var car := car_of(man)
	if (car as RigidBody3D).linear_velocity.length() > 2.0:
		return
	car.call("server_set_seat", man, -1)
	man.set("_floored", true)
	worn_of(man).leader = peer
	_tell()

func drop(at: Transform3D) -> void:
	var sc := get_tree().current_scene
	if not host() or sc == null or not at.is_finite():
		return
	at = Transform3D(at.basis.orthonormalized(), at.origin)
	if online():
		_net().call("spawn", ITEM, at, 1, {})
		return
	var n := (load(ITEM) as PackedScene).instantiate() as Node3D
	var k := 1
	while sc.has_node(NodePath("Handcuffs%d" % k)):
		k += 1
	n.name = "Handcuffs%d" % k
	sc.add_child(n)
	n.global_transform = at
	n.reset_physics_interpolation()

func _away(n: Node) -> void:
	var e: Variant = _net().call("entity_of", n) if online() else null
	if e:
		_net().call("despawn", int(e.get("net_id")))
	else:
		n.queue_free()

func _list() -> Dictionary:
	var out := {}
	for m: Node in get_tree().get_nodes_in_group(&"tld_munkas"):
		var w := worn_of(m)
		if w and _id(m) != 0:
			out[_id(m)] = w.leader
	return out

func _tell() -> void:
	if online():
		_net().call("send_big", 0, KEY, ["all", _list()])

# ---------- everybody ----------

func _put_on(man: Node3D, leader: int) -> void:
	var w := Worn.new()
	w.name = "GloveboxCuffs"
	w.man = man
	w.mod = self
	w.leader = leader
	man.add_child(w)
	_noise(man)

func _take_off(man: Node) -> void:
	var w := worn_of(man)
	if w:
		man.remove_child(w)
		w.queue_free()
		_noise(man as Node3D)

# A guest does what the host's list says. Somebody on it may not have arrived here yet.
func _follow() -> void:
	for id: Variant in _want:
		var m := _body(id)
		if m == null or not m.is_in_group(&"tld_munkas") or not _want[id] is int:
			continue
		var w := worn_of(m)
		if w == null:
			_put_on(m, _want[id])
		else:
			w.leader = _want[id]
	for m: Node in get_tree().get_nodes_in_group(&"tld_munkas"):
		if worn_of(m) and not _want.has(_id(m)) and not bool(m.call("is_dead")):
			_take_off(m)

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.25
	if not online():
		_want.clear()
	elif not host():
		_follow()
	for m: Variant in _busy.keys():
		if not is_instance_valid(m):
			_busy.erase(m)

func _noise(at: Node3D) -> void:
	if at == null or not ResourceLoader.exists(CLICK):
		return
	for i in 3:
		var a := AudioStreamPlayer3D.new()
		a.stream = load(CLICK)
		a.unit_size = 3.0
		a.max_distance = 25.0
		a.pitch_scale = 1.7 + i * 0.15
		a.volume_db = -6.0
		if AudioServer.get_bus_index(&"Effects") >= 0:
			a.bus = &"Effects"
		a.position = Vector3(0, 1.0, 0)
		at.add_child(a)
		a.finished.connect(a.queue_free)
		get_tree().create_timer(0.07 * i + 0.01).timeout.connect(func() -> void:
			if is_instance_valid(a):
				a.play())
