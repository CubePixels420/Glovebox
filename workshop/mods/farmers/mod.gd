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
var _was := {}
var _t := 0.0
var _load: Array = []
var _load_t := 0.0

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
	glovebox.add_slider("world/farmers", "Farmers on the road", "How often one drives along the road near you. 1 is every few minutes of driving, 0 is never.", 0.0, 5.0, 0.25, 1.0, func(v: float) -> void: often = v, PAGE)
	glovebox.add_tool("Send a farmer", func() -> void: _toast("He's on his way." if send(true) else "There's no room on the road here. Try again a bit further on."), "Puts a farmer in a car on the road ahead of you. Only the host can.")
	var saves := get_node_or_null(^"/root/Saves")
	if saves:
		saves.connect(&"collecting", _save)
		saves.connect(&"opening", func(extra: Dictionary) -> void:
			var l: Variant = extra.get(KEY, [])
			_load = (l as Array).duplicate(true) if l is Array else []
			_load_t = 40.0)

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

func _car_scene() -> String:
	var all: Array[String] = []
	for f in DirAccess.get_files_at(CARS):
		f = f.trim_suffix(".remap")
		# No trailers, buses, motorbikes, forklift or anything else that isn't an ordinary car.
		if f.begins_with("car") and f.ends_with("_full.tscn") and not f.begins_with("car01") and not f.begins_with("car11"):
			all.append(CARS + f)
	return all.pick_random() if not all.is_empty() else ""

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
	var path := _car_scene()
	if path == "":
		return false
	var car := _make(path, xf, { wear = randi() % 4, paint = randi() % 99999 })
	if car == null or (car.get("seats") as Array).is_empty():
		_away(car)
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
	rows.append({ car = car, man = man, pilot = pilot, full = false, used = false, speed = speed, left = 0.0 })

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
	if gap > GONE and not r.used:
		_away(car)
		if lives:
			_away(man)
		rows.erase(r)
		return
	if lives and man.at_wheel():
		if r.pilot.stuck:
			r.left += 0.5
			if r.left > 20.0 and gap > 150.0:
				r.used = false
				_away(car)
				_away(man)
				rows.erase(r)
		return
	# He's out, or dead: what he had with him is in the car.
	if not r.full and (car as RigidBody3D).linear_velocity.length() < 1.0:
		r.full = true
		_fill(car)
	if r.full and (r.used or not lives):
		car.remove_meta(&"keep_physics")
		if lives:
			man.pilot = null
			man.remove_meta(&"keep_physics")
		if is_instance_valid(r.pilot):
			r.pilot.queue_free()
		rows.erase(r)

# ---------- what he had with him ----------

func _fill(car: Node3D) -> void:
	if Loot == null:
		return
	var seats: Array = car.get("seats")
	var space := car.get_world_3d().direct_space_state
	var spots: Array[Vector3] = []
	for i in range(1, seats.size()):
		spots.append((seats[i] as Node3D).position)
	if spots.is_empty():
		spots.append((seats[0] as Node3D).position)
	spots.shuffle()
	var n := 0
	for at in spots:
		if n > 0 and randf() < 0.25 or n >= 4:
			continue
		var got: Array = Loot.call("of", "farmer%d" % randi(), randi())
		if str(got[0]) == "" or not str(got[0]).begins_with("res://assets/items/"):
			continue
		var from := car.to_global(at)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from - car.global_basis.y * 1.3, Layers.VEHICLE_CARGO | Layers.VEHICLES))
		var down: Vector3 = hit.position if not hit.is_empty() else from - car.global_basis.y * 0.45
		var world := get_tree().current_scene
		if not world.has_method("new_item") or not ResourceLoader.exists(got[0]):
			return
		var tag := absi(hash([Time.get_ticks_usec(), randi()])) % 10000000
		for k in mini(int(got[1]), 3):
			var xf := Transform3D(Basis(car.global_basis.get_rotation_quaternion() * Quaternion(Vector3.UP, randf() * TAU)), down + car.global_basis.y * (0.16 + 0.14 * k))
			world.call("new_item", got[0], str(got[0]).get_file().get_basename(), xf, str(Loot.call("name_of", got[0], tag, k)))
		n += 1

# ---------- saves ----------

func _save(extra: Dictionary) -> void:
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
