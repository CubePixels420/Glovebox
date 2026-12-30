extends Node
# Sends farmers out onto the road. The host does it, for everybody; the others just see them.

const MAN := "res://addons/tld_items/tld_munkas.tscn"
const MAN_SCRIPT := "res://addons/tld_items/tld_munkas.gd"
const PILOT := "res://glovebox/mods/driver-bot/pilot.gd"
const CARS := "res://addons/tld_items/cars/"
const LOOT := "res://addons/tld_items/tld_crate_loot.gd"
const KEY := "glovebox_farmers"
const PAGE := "World"
const MOST := 2              # drivers at the same time
const GONE := 650.0          # further than this from everybody and he's taken off the road
const SEG := 100.0

var glovebox: Node
var often := 1.0
var Man: GDScript
var Wheel: GDScript
var Loot: GDScript
var rows: Array[Dictionary] = []     # { car, man, pilot, full, used, speed }
var _next := 1500.0          # metres to drive until the next one
var _pass := 90.0            # seconds until one comes by when you stay in one place
var _was := {}
var _t := 0.0
var _load: Array = []
var _load_t := 0.0
const STAYS := 120.0         # seconds an NPC's car may stand in one place before it's taken away
const LEFT := "glovebox_npc_cars"
const CLEAR := "glovebox_npc_clear"
var npc: Array[Dictionary] = []      # every car a farmer came in that no player has claimed: { car, at, still, things }
var _npc_load: Array = []

func _ready() -> void:
	var here := (get_script() as Script).resource_path.get_base_dir()
	if not ResourceLoader.exists(PILOT) or not ResourceLoader.exists(MAN):
		glovebox.say("Farmers on the road need the driver bot, so there won't be any.")
		return
	Man = load(here.path_join("man.gd")) as GDScript
	Wheel = load(here.path_join("wheel.gd")) as GDScript
	if Man == null or Wheel == null or not Man.can_instantiate() or not Wheel.can_instantiate():
		glovebox.say("Farmers on the road didn't load.")
		return
	Man.take_over_path(MAN_SCRIPT)
	Loot = load(LOOT) as GDScript if ResourceLoader.exists(LOOT) else null
	glovebox.add_slider("world/farmers", "Farmers on the road", "How often one drives along the road near you, also when you stay in one place. 1 is every few minutes, 0 is never.", 0.0, 5.0, 0.25, 1.0, func(v: float) -> void: often = v, PAGE)
	glovebox.add_tool("Send a farmer", func() -> void: _toast("He's on his way." if send(true) else "There's no room on the road here. Try again a bit further on."), "Puts a farmer in a car on the road ahead of you. Only the host can.")
	glovebox.add_tool("Clear NPC cars", clear_all, "Takes away every car farmers and police came in, and them too. Cars somebody has sat in at the wheel stay.")
	var saves := get_node_or_null(^"/root/Saves")
	if saves:
		saves.connect(&"collecting", _save)
		saves.connect(&"opening", func(extra: Dictionary) -> void:
			var l: Variant = extra.get(KEY, [])
			_load = (l as Array).duplicate(true) if l is Array else []
			_load_t = 40.0
			npc.clear()
			var c: Variant = extra.get(LEFT, [])
			_npc_load = (c as Array).duplicate() if c is Array else [])

	if _net():
		_net().connect(&"big_message", _heard)
		_net().connect(&"welcomed", _show_dead)

# He bangs on a door that's locked. Everybody hears it.
const BANG := "glovebox_bang"
var _bang_snd: AudioStreamPlayer3D
func bang(car: Node3D, at: Vector3) -> void:
	_bang_here(car, at)
	if _online():
		_net().call("send_big", 0, BANG, [str(get_tree().current_scene.get_path_to(car)), at])

func _heard(sender: int, kind: String, value: Variant) -> void:
	if kind == "glovebox_pull":
		var e: Variant = (_net().get("entities") as Dictionary).get(value) if value is int and _host() else null
		var m: Variant = e.get("body") if is_instance_valid(e) else null
		if is_instance_valid(m) and m.has_method("fall_out"):
			m.call("fall_out")
		return
	if kind == CLEAR and _host():
		var rights := get_node_or_null(^"/root/Glovebox/Rights")
		if rights and bool(rights.call("lets", sender, "spawn")):
			clear_all()
		return
	if kind != BANG or sender != 1 or not value is Array or value.size() != 2 or not value[0] is String or not value[1] is Vector3 or get_tree().current_scene == null:
		return
	var c := get_tree().current_scene.get_node_or_null(NodePath(value[0])) as Vehicle
	if c:
		_bang_here(c, value[1])

# Who joins later hasn't seen them die.
func _show_dead(peer: int) -> void:
	await get_tree().create_timer(4.0).timeout
	if not _online() or not _host() or not peer in multiplayer.get_peers():
		return
	for m: Node in get_tree().get_nodes_in_group(&"tld_munkas"):
		if m.has_method("limp") and m.call("limp") and _net().call("entity_of", m) != null:
			var bare: bool = m.get("_limp").headless
			m.rpc_id(peer, &"_die_remote", Vector3.ZERO, bare, 0.0, bare)

func _bang_here(car: Node3D, at: Vector3) -> void:
	const S := "res://assets/shared/sounds/collide06.ogg"
	if not ResourceLoader.exists(S):
		return
	if not is_instance_valid(_bang_snd):
		_bang_snd = AudioStreamPlayer3D.new()
		_bang_snd.stream = load(S)
		_bang_snd.unit_size = 5.0
		_bang_snd.max_distance = 60.0
		_bang_snd.max_polyphony = 3
		if AudioServer.get_bus_index(&"Effects") >= 0:
			_bang_snd.bus = &"Effects"
		add_child(_bang_snd)
	_bang_snd.global_position = car.to_global(at)
	_bang_snd.pitch_scale = randf_range(0.6, 0.8)
	_bang_snd.play()
	# The car gives a little, for whoever's game moves it.
	if car.get("_remote") != true and not (car as RigidBody3D).freeze and (car as RigidBody3D).linear_velocity.length() < 1.0:
		(car as RigidBody3D).apply_impulse(car.global_basis.x * -signf(at.x) * minf((car as RigidBody3D).mass * 0.08, 120.0), car.global_basis * at)

func _toast(t: String) -> void:
	get_node(^"/root/Core").call("toast", t)

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	return _net() != null and bool(_net().call("is_online"))

func _host() -> bool:
	return not _online() or bool(_net().call("is_server"))

func _road() -> Node:
	var sc := get_tree().current_scene
	var r := sc.get_node_or_null(^"Road") if sc else null
	return r if r and r.has_method("_line") and r.has_method("_nearest") and r.get("_started") != false else null

func _players() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is Node3D and p.is_inside_tree():
			out.append(p)
	return out

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.5
	if Wheel == null or not _host() or _road() == null:
		rows.clear()
		_was.clear()
		return
	if not _load.is_empty():
		_bring_back()
	_count_down()
	for r: Dictionary in rows.duplicate():
		_watch(r)
	# He turns up after some driving, not after some time.
	for p in _players():
		var w := FloatingOrigin.to_world_of(p, p.global_position)
		var had: Vector3 = _was.get(p.get_instance_id(), w)
		_was[p.get_instance_id()] = w
		var went := had.distance_to(w)
		if went > 1.5 and went < 60.0:
			_next -= went
	if _next <= 0.0 and often > 0.0:
		_next = randf_range(2500.0, 6000.0) / often if send(false) else 300.0
	# Whoever stays by the road sees one go by now and then.
	if _resting().is_empty():
		_pass = maxf(_pass, 45.0)
	else:
		_pass -= 0.5
		if _pass <= 0.0 and often > 0.0:
			_pass = randf_range(120.0, 300.0) / often if send_past() else 15.0

# ---------- on the road ----------

func _line(s: float) -> Array:
	var i := floori(s / SEG)
	var l: Array = _road().call("_line", i, s / SEG - float(i))
	return [l[0], ((l[1] as Vector3) * Vector3(1, 0, 1)).normalized()]

func _along(w: Vector3, id: int) -> float:
	var road := _road()
	var k: int = road.call("_nearest", 779000 + id % 1000, w)
	var s := float(k) * SEG
	for i in 6:
		var l := _line(s)
		s += clampf(((w - (l[0] as Vector3)) * Vector3(1, 0, 1)).dot(l[1]), -60.0, 60.0)
	return s

func _moving(p: Node3D) -> Vector3:
	var s: Variant = p.get("seat")
	var c: Variant = (s as Node).get("vehicle") if is_instance_valid(s) and s is Node else null
	return (c as RigidBody3D).linear_velocity if is_instance_valid(c) and c is RigidBody3D else Vector3.ZERO

func send(now: bool) -> bool:
	if not _host() or _road() == null or Wheel == null:
		return false
	if rows.filter(func(r: Dictionary) -> bool: return is_instance_valid(r.man) and r.man.at_wheel()).size() >= (MOST + 2 if now else MOST):
		return false
	var who := _players().filter(func(p: Node3D) -> bool: return now and p.get("remote") != true or not now and _moving(p).length() > 6.0)
	if who.is_empty():
		return false
	var p: Node3D = who.pick_random()
	var w := FloatingOrigin.to_world_of(p, p.global_position)
	var s := _along(w, int(p.get_instance_id()))
	var l := _line(s)
	if Vector2(l[0].x - w.x, l[0].z - w.z).length() > (60.0 if now else 14.0):
		return false
	var v := _moving(p)
	var look := v if v.length() > 3.0 else (-p.global_basis.z if not p.has_method("look_basis") else -(p.call("look_basis") as Basis).z)
	var way := 1.0 if (l[1] as Vector3).dot(look) >= 0.0 else -1.0
	# Mostly he goes the same way and you catch up with him. Sometimes he comes towards you.
	var towards := not now and randf() < 0.3
	var his := -way if towards else way
	for d: float in ([90.0, 120.0, 150.0, 60.0] if now else [420.0, 380.0, 340.0, 300.0, 260.0]):
		var xf: Variant = _spot(s + way * d, his, p)
		if xf == null:
			continue
		var speed := clampf(v.length() * 3.6 * randf_range(0.5, 0.7), 40.0, 75.0) if not towards else randf_range(50.0, 80.0)
		return _put(xf, speed)
	return false

# Players who stand still or walk about, not too far from the road.
func _resting() -> Array[Node3D]:
	return _players().filter(func(p: Node3D) -> bool:
		if _moving(p).length() > 6.0:
			return false
		var w := FloatingOrigin.to_world_of(p, p.global_position)
		var l := _line(_along(w, int(p.get_instance_id())))
		return Vector2(l[0].x - w.x, l[0].z - w.z).length() < 60.0)

# One who comes from far down the road and drives on past, from either side.
func send_past() -> bool:
	if rows.filter(func(r: Dictionary) -> bool: return is_instance_valid(r.man) and r.man.at_wheel()).size() >= MOST:
		return false
	var who := _resting()
	if who.is_empty():
		return false
	var p: Node3D = who.pick_random()
	var s := _along(FloatingOrigin.to_world_of(p, p.global_position), int(p.get_instance_id()))
	var first := 1.0 if randf() < 0.5 else -1.0
	var seen: Variant = null
	for way: float in [first, -first]:
		for d: float in [420.0, 390.0, 360.0, 330.0, 300.0]:
			var xf: Variant = _spot(s - way * d, way, p)
			if xf == null or _players().any(func(q: Node3D) -> bool: return q.global_position.distance_to((xf as Transform3D).origin) < 280.0):
				continue
			if _hidden(xf):
				return _put(xf, randf_range(50.0, 80.0))
			if seen == null:
				seen = xf
	return _put(seen, randf_range(50.0, 80.0)) if seen != null else false

# Behind a hill or a house for everybody.
func _hidden(xf: Transform3D) -> bool:
	for p in _players():
		var eye := p.global_position + Vector3.UP * 1.6
		if p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, xf.origin + Vector3.UP * 0.8, Layers.WORLD)).is_empty():
			return false
	return true

# A place in his lane with solid ground under it and nothing in the way.
func _spot(s: float, way: float, p: Node3D) -> Variant:
	var l := _line(s)
	var dir := (l[1] as Vector3) * way
	var at := FloatingOrigin.to_local_of(p, (l[0] as Vector3) + dir.cross(Vector3.UP).normalized() * 1.8)
	var space := p.get_world_3d().direct_space_state
	var y := -INF
	for o: Vector3 in [Vector3.ZERO, dir * 2.2, dir * -2.2]:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + o + Vector3.UP * 8.0, at + o + Vector3.DOWN * 12.0, Layers.WORLD))
		if hit.is_empty() or (hit.normal as Vector3).y < 0.8:
			return null
		y = maxf(y, (hit.position as Vector3).y)
	at.y = y + 0.95
	var q := PhysicsShapeQueryParameters3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(2.6, 1.4, 16.0)
	q.shape = b
	q.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), at + Vector3.UP * 0.6)
	q.collision_mask = Layers.VEHICLES | Layers.PROPS | Layers.CHARACTERS
	if not space.intersect_shape(q, 1).is_empty():
		return null
	return Transform3D(Basis.looking_at(dir, Vector3.UP), at)

# Any car, van or truck, each a different one until he has had them all. No RVs, buses, trailers, motorbikes or forklifts.
const MORE := ["res://addons/tld_items/car01_vehicle.tscn", "res://addons/tld_items/cars/bus02_full.tscn", "res://glovebox/mods/peel/peel.tscn"]
var _bag: Array[String] = []
const BIKES := ["res://addons/tld_items/cars/bike01_full.tscn", "res://addons/tld_items/cars/bike03_full.tscn", "res://addons/tld_items/cars/bike03_full2.tscn"]
const BIKE := 0.08           # how many of them come on a motorbike

func _car_scene() -> String:
	if randf() < BIKE:
		var b: String = BIKES.pick_random()
		if ResourceLoader.exists(b):
			return b
	if _bag.is_empty():
		for f in DirAccess.get_files_at(CARS):
			f = f.trim_suffix(".remap")
			if f.begins_with("car") and f.ends_with(".tscn"):
				_bag.append(CARS + f)
		for f: String in MORE:
			if ResourceLoader.exists(f):
				_bag.append(f)
		_bag.shuffle()
	return _bag.pop_back() if not _bag.is_empty() else ""

func _make(path: String, xf: Transform3D, data := {}) -> Node3D:
	if _online():
		return _net().call("spawn", path, xf, 1, data) as Node3D
	var n := (load(path) as PackedScene).instantiate() as Node3D
	if n.has_method("load_before_ready"):
		n.call("load_before_ready", data)
	var home := get_tree().current_scene
	var base := str(n.name)
	var k := 2
	while home.has_node(NodePath(str(n.name))):
		n.name = "%s_%d" % [base, k]
		k += 1
	home.add_child(n)
	n.global_transform = xf
	n.reset_physics_interpolation()
	return n

func _away(n: Variant) -> void:
	if not is_instance_valid(n):
		return
	var ent: Node = _net().call("entity_of", n) if _online() else null
	if ent:
		_net().call("despawn", int(ent.get("net_id")))
	else:
		(n as Node).queue_free()

func _put(xf: Transform3D, speed: float) -> bool:
	var car: Node3D = null
	for i in 3:
		var path := _car_scene()
		if path == "":
			return false
		car = _make(path, xf, { wear = randi() % 4, paint = randi() % 99999 })
		if car != null and not (car.get("seats") as Array).is_empty():
			break
		_away(car)
		car = null
	if car == null:
		return false
	var man := _make(MAN, xf.translated_local(Vector3(-1.6, 0, 0)))
	if man == null or not man.has_method("sit"):
		_away(car)
		_away(man)
		return false
	_join(car, man, speed, true)
	return true

func _join(car: Node3D, man: Node3D, speed: float, rolling: bool) -> void:
	for n: Node in [car, man]:
		n.set_meta(&"keep_physics", true)       # the game stops things a hundred metres off, and he drives further away than that
	var pilot: Node3D = Wheel.new()
	pilot.name = "FarmerAtTheWheel"
	pilot.car = car
	pilot.man = man
	car.add_child(pilot)
	pilot.box.speed = speed
	man.pilot = pilot
	if rolling:
		car.set("fuel", minf(randf_range(4.0, 14.0), float(car.get("fuel_cap")) * 0.8 if car.get("fuel_cap") != null else 14.0))
	if rolling and "oil_cap" in car:
		car.set("oil", float(car.get("oil_cap")) * randf_range(0.6, 1.0))
	if car.has_method("two_stroke") and car.call("two_stroke"):
		car.set("fuel_oil", float(car.get("fuel")) * 0.03)
	man.sit(car)
	if "handbrake_on" in car:
		car.set("handbrake_on", false)
	car.set("ignition", true)
	car.set("engine_on", true)
	if rolling:
		(car as RigidBody3D).linear_velocity = -car.global_basis.z * speed / 3.6 * 0.6
	if not npc.any(func(n: Dictionary) -> bool: return is_same(n.car, car)):
		npc.append({ car = car, at = car.global_position, still = 0.0, things = [] })
	rows.append({ car = car, man = man, pilot = pilot, full = not rolling, used = false, speed = speed, left = 0.0, loot = randi_range(2, 5) if rolling else 0, tries = 0, things = [] })

# ---------- cars that are left behind ----------

# A car nobody moves for two minutes is taken away. Whoever sits down at the wheel owns it from then on.
func _count_down() -> void:
	for e: Variant in _npc_load.duplicate():
		var c := get_tree().current_scene.get_node_or_null(NodePath(str(e)))
		if c is RigidBody3D and c.is_in_group(&"vehicle"):
			_npc_load.erase(e)
			if not npc.any(func(n: Dictionary) -> bool: return is_same(n.car, c)):
				npc.append({ car = c, at = c.global_position, still = 0.0, things = [] })
	for n: Dictionary in npc.duplicate():
		var car: Variant = n.car
		if not is_instance_valid(car):
			npc.erase(n)
			continue
		var r := _row_of(car)
		if not r.is_empty():
			n.things = r.things
		var at: Variant = car.call("driver")
		if at != null and not at.is_in_group(&"tld_munkas"):
			npc.erase(n)             # claimed
			continue
		_lamps(car, at)
		var riders: bool = (car.get("occupants") as Array).any(func(o: Variant) -> bool: return is_instance_valid(o) and not o.is_in_group(&"tld_munkas"))
		var fights: bool = not r.is_empty() and is_instance_valid(r.man) and not r.man.is_dead() and not r.man.at_wheel() and r.man.doing == r.man.Do.CHASE
		if (car as Node3D).global_position.distance_to(n.at) > 1.0 or riders or fights:
			n.at = (car as Node3D).global_position
			n.still = 0.0
			continue
		n.still += 0.5
		if n.still >= STAYS:
			_remove(n)

func _row_of(car: Node) -> Dictionary:
	for r: Dictionary in rows:
		if is_same(r.car, car):
			return r
	return {}

func _remove(n: Dictionary) -> void:
	var r := _row_of(n.car)
	if not r.is_empty():
		if is_instance_valid(r.man) and not r.man.is_dead():
			_away(r.man)
		rows.erase(r)
	npc.erase(n)
	_gone({ car = n.car, things = n.things })

func clear_all() -> void:
	if not _host():
		_net().call("send_big", 1, CLEAR, true)
		return
	var many := npc.size()
	for n: Dictionary in npc.duplicate():
		if is_instance_valid(n.car):
			_remove(n)
	npc.clear()
	var police := get_node_or_null(^"/root/Glovebox/police")
	if police and police.has_method("clear"):
		var got: Variant = police.call("clear")
		many += int(got) if got is int else 0
	_toast("%d NPC cars taken away." % many if many != 1 else "1 NPC car taken away.")

# Lights on at night and in a dust storm, for as long as he's at the wheel.
func _lamps(car: Node, at: Variant) -> void:
	if at == null or not "lights_on" in car:
		return
	var sc := get_tree().current_scene
	var day := sc.get_node_or_null(^"DayNight")
	var weather := get_node_or_null(^"/root/Glovebox/weather")
	var dust: Variant = weather.get("dust") if weather else null
	var dark: bool = day != null and day.has_method("is_night") and bool(day.call("is_night")) or is_instance_valid(dust) and float(dust.get("level")) > 0.35
	if car.get("lights_on") != dark:
		car.set("lights_on", dark)

# Every half second for each of them.
func _watch(r: Dictionary) -> void:
	var car: Variant = r.car
	var man: Variant = r.man
	var lives: bool = is_instance_valid(man) and not man.is_dead()
	if not is_instance_valid(car):
		if lives:
			man.pilot = null
			man.remove_meta(&"keep_physics")
		rows.erase(r)
		return
	var gap := INF
	for p in _players():
		gap = minf(gap, p.global_position.distance_to(car.global_position))
	var at: Variant = car.call("driver")
	if at != null and not (lives and is_same(at, man)):
		r.used = true
	# Left behind: a farmer nobody met just drives on, out of the world.
	# Beyond the ground the game keeps ready, a car stands still in the air. Then he has passed.
	r.far = float(r.get("far", 0.0)) + 0.5 if (car as RigidBody3D).freeze and gap > 250.0 else 0.0
	if (gap > GONE or r.far > 4.0) and not r.used:
		_gone(r)
		if lives:
			_away(man)
		rows.erase(r)
		return
	if not r.full:
		_load_up(r)
	if lives and man.at_wheel():
		_keep_in(r)
		if r.pilot.stuck:
			r.left += 0.5
			if r.left > 20.0 and gap > 150.0:
				r.used = false
				_gone(r)
				_away(man)
				rows.erase(r)
		return
	if r.full and (r.used or not lives):
		car.remove_meta(&"keep_physics")
		if lives:
			man.pilot = null
			man.remove_meta(&"keep_physics")
		if is_instance_valid(r.pilot):
			r.pilot.queue_free()
		rows.erase(r)

# ---------- what he had with him ----------

# One thing at a time, into the trunk or onto the bed. It's parked there the way the game does it with anything you put in a car.
func _load_up(r: Dictionary) -> void:
	var car: Node3D = r.car
	var world := get_tree().current_scene
	if Loot == null or not world.has_method("new_item"):
		r.loot = 0
	if r.loot <= 0 or r.tries > 14:
		r.full = true
		return
	if car.get("cargo") == null or car.get("_cargo_thread") != null or (car.get("cargo") as Node).get_child_count() == 0:
		return
	r.tries += 1
	var got: Array = Loot.call("of", "farmer%d" % randi(), randi())
	if str(got[0]) == "" or not str(got[0]).begins_with("res://assets/items/") or not ResourceLoader.exists(got[0]):
		return
	if not r.has("space"):
		r.space = _space(car)
	var tag := absi(hash([Time.get_ticks_usec(), randi()])) % 10000000
	var b := world.call("new_item", got[0], str(got[0]).get_file().get_basename(), car.global_transform.translated_local(Vector3(0, 6, 0)), str(Loot.call("name_of", got[0], tag, 0))) as RigidBody3D
	if b == null:
		return
	var xf: Variant = null
	if b.mass < 60.0:
		xf = _place(car, b, r.space)
		if xf == null and r.tries > 6:
			xf = _place(car, b, _by_the_seats(car))
	if xf == null:
		_away(b)
		return
	b.global_transform = xf
	b.reset_physics_interpolation()
	_park(car, b)
	b.set_meta(&"farmers_spot", car.global_transform.affine_inverse() * (xf as Transform3D))
	r.things.append(b)
	r.loot -= 1

func _park(car: Node3D, b: RigidBody3D) -> void:
	b.linear_velocity = (car as RigidBody3D).linear_velocity
	for c in car.get_children():
		if c is VehicleCargo:
			c.call("park", b)

# As long as nobody has been at it, what slips goes back to its place, and what won't stay there wasn't with him.
func _keep_in(r: Dictionary) -> void:
	for b: Variant in r.things.duplicate():
		if not is_instance_valid(b) or b.has_meta(&"carried_by"):
			r.things.erase(b)
		elif not b.has_meta(&"parked_in") and b.has_meta(&"farmers_spot"):
			if int(b.get_meta(&"farmers_slips", 0)) > 2:
				r.things.erase(b)
				_away(b)
				continue
			b.set_meta(&"farmers_slips", int(b.get_meta(&"farmers_slips", 0)) + 1)
			b.global_transform = r.car.global_transform * (b.get_meta(&"farmers_spot") as Transform3D)
			b.reset_physics_interpolation()
			_park(r.car, b)

# Where things go in this car, in its own measures: [the area, how high to look down from, how high things may reach].
static func _space(car: Node3D) -> Array:
	if car.scene_file_path.get_file().begins_with("bus"):
		return _by_the_seats(car)
	var body: AABB = car.get("_body_box")
	var last := -INF
	for s: Node3D in car.get("seats"):
		last = maxf(last, s.position.z)
	var engine := INF
	for m: Variant in car.get("mounts"):
		if is_instance_valid(m) and (m as Node).has_meta(&"engine"):
			engine = (m as Node3D).position.z
	var lids := {}
	for o: Variant in car.get("openings"):
		if not is_instance_valid(o) or not (o as VehicleOpening).mounted:
			continue
		var at := AABB()
		var first := true
		for q: Array in o.boxes():
			var a: AABB = (o.base * (q[1] as Transform3D)) * AABB((q[0] as Vector3) * -0.5, q[0])
			at = a if first else at.merge(a)
			first = false
		if not first:
			lids[str(o.name).to_lower()] = at
	var lid: AABB = lids.get("trunk", lids.get("ramp", AABB()))
	# With the engine in the back the trunk is in front.
	if lids.has("trunk") and engine > last - 0.1 and lids.has("hood"):
		lid = lids.hood
	elif lids.has("doorrl") and lids.has("trunk") and lids.has("hood") and absf(engine - lid.get_center().z) < 0.5:
		lid = lids.hood
	if lid.size.z > 0.35 and lid.size.y < 0.75 and lid.size.y < lid.size.z * 1.05:
		return [Rect2(lid.position.x + 0.12, lid.position.z + 0.08, lid.size.x - 0.24, lid.size.z - 0.16), lid.position.y + minf(0.05, lid.size.y * 0.3), lid.position.y + lid.size.y * 0.6]
	# A hatchback, van, pickup or flatbed: everything behind the seats.
	var from := last + (0.38 if lid.size.y > 0.0 and lid.size.z > 0.35 else 0.75)
	var to := (lid.position.z if lid.size.z > 0.0 and lid.size.z < 0.35 else body.end.z) - 0.18
	if to - from > 0.3:
		return [Rect2(body.position.x + 0.28, from, body.size.x - 0.56, to - from), minf(body.end.y - 0.25, body.position.y + 1.05)]
	return _by_the_seats(car)

static func _by_the_seats(car: Node3D) -> Array:
	var seats: Array = car.get("seats")
	var s: Vector3 = (seats[seats.size() - 1] as Node3D).position
	return [Rect2(s.x - 0.12, s.z - 0.2, 0.24, 0.35), s.y + 0.45] if seats.size() > 1 else [Rect2(-0.35, s.z - 0.5, 0.7, 1.0), s.y + 0.3]

# A place in there where it lies flat on the floor and doesn't stick into anything.
func _place(car: Node3D, b: RigidBody3D, where: Array) -> Variant:
	var area: Rect2 = where[0]
	var space := car.get_world_3d().direct_space_state
	var shapes: Array[CollisionShape3D] = []
	for c in b.find_children("*", "CollisionShape3D", true, false):
		if (c as CollisionShape3D).shape and not (c as CollisionShape3D).disabled:
			shapes.append(c)
	if shapes.is_empty():
		return null
	var inv := b.global_transform.affine_inverse()
	for i in 26:
		var p := Vector3(randf_range(area.position.x, area.end.x), where[1], randf_range(area.position.y, area.end.y))
		var turn := Basis(Vector3.UP, randf() * TAU)
		if i % 3 == 1:
			turn = turn * Basis(Vector3.RIGHT, PI * 0.5)
		elif i % 3 == 2:
			turn = turn * Basis(Vector3.BACK, PI * 0.5)
		var top := car.to_global(p)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(top, top - car.global_basis.y * 1.1, Layers.VEHICLE_CARGO))
		if hit.is_empty() or (hit.normal as Vector3).dot(car.global_basis.y) < 0.8:
			continue
		var low := INF
		var high := -INF
		for c in shapes:
			var a: AABB = (Transform3D(turn, Vector3.ZERO) * (inv * c.global_transform)) * PhysicsUtil.shape_aabb(c.shape)
			low = minf(low, a.position.y)
			high = maxf(high, a.end.y)
		if where.size() > 2 and car.to_local(hit.position).y + high - low > float(where[2]):
			continue
		var xf := Transform3D(car.global_basis.orthonormalized() * turn, (hit.position as Vector3) - car.global_basis.y * (low - 0.012))
		var free := true
		for c in shapes:
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = c.shape
			q.transform = xf * (inv * c.global_transform)
			q.collision_mask = Layers.VEHICLE_CARGO | Layers.PROPS
			q.exclude = [b.get_rid()]
			if not space.intersect_shape(q, 1).is_empty():
				free = false
				break
		if free:
			return xf
	return null

# He and his car leave the world, and what he had with him too, unless somebody took it.
func _gone(r: Dictionary) -> void:
	for b: Variant in r.things:
		if is_instance_valid(b) and b.has_meta(&"parked_in") and is_same(b.get_meta(&"parked_in"), r.car):
			_away(b)
	_away(r.car)

# ---------- saves ----------

func _save(extra: Dictionary) -> void:
	extra[LEFT] = npc.filter(func(n: Dictionary) -> bool: return is_instance_valid(n.car)).map(func(n: Dictionary) -> String: return str(n.car.name))
	extra[KEY] = rows.filter(func(r: Dictionary) -> bool: return is_instance_valid(r.car) and is_instance_valid(r.man) and r.man.at_wheel()).map(func(r: Dictionary) -> Array: return [str(r.car.name), str(r.man.name), r.speed])

func _bring_back() -> void:
	_load_t -= 0.5
	var sc := get_tree().current_scene
	for e: Variant in _load.duplicate():
		if not e is Array or e.size() < 3:
			_load.erase(e)
			continue
		var car := sc.get_node_or_null(NodePath(str(e[0]))) as Node3D
		if car == null or not car.is_node_ready() or car.freeze:
			continue
		_load.erase(e)
		if car.call("driver") != null or (car.get("seats") as Array).is_empty():
			continue
		var man := sc.get_node_or_null(NodePath(str(e[1]))) as Node3D
		if man == null or not man.has_method("sit"):
			man = _make(MAN, car.global_transform.translated_local(Vector3(-1.6, 0, 0)))
		if man and man.has_method("sit"):
			_join(car, man, float(e[2]), false)
	if _load_t <= 0.0:
		_load.clear()
