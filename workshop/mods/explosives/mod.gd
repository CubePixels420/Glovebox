extends Node
# Grenades and a rocket launcher. Whoever threw or fired it works out where it goes off and tells the host, who tells everybody.
# Then every game does what the blast does to the things it looks after itself: its own player, its own cars, its own creatures.
# Windows, tires and car parts are the host's.

const DIR := "res://glovebox/mods/explosives/"
const Fx := preload("fx.gd")
const Hurt := preload("hurt.gd")
const Flight := preload("flight.gd")
const KEY := "glovebox_boom"
const GRENADE := 0
const ROCKET := 1

var glovebox: Node
var hurts_cars := true
var _scenes: Array[PackedScene] = []       # keeps them known to the game under those names
var _shake := 0.0
var _shook: Camera3D
var _said := {}                            # peer: when it last sent something, so nobody floods the game
var last := {}                             # for tests

func _ready() -> void:
	_add("Hand grenade", "grenade", "Hold the left button: the pin comes out, and the longer you hold the further it goes. Let go to throw. It goes off after four seconds. The right button puts the pin back.", { chance = 0.5, with = ["Hand grenade"] })
	_add("Rocket launcher", "launcher", "Left click fires. R loads a rocket you look at or have in your inventory. Hold the right button to aim along the sights.", { chance = 0.2, with = ["Rocket"] })
	_add("Rocket", "rocket", "For the rocket launcher. One shot.", { chance = 0.35, with = ["Rocket"] })
	glovebox.add_switch("boom_cars", "Explosions hurt cars", "Grenades and rockets break windows, pop tires, tear parts off and shove the car. In multiplayer the host's switch counts for the parts, tires and windows.", true, func(on: bool) -> void: hurts_cars = on)
	var net := _net()
	if net:
		net.connect(&"big_message", _heard)

func _add(label: String, what: String, about: String, found: Dictionary) -> void:
	var b := RigidBody3D.new()
	b.name = what.capitalize()
	b.set_script(load(DIR + what + ".gd"))
	for k in b.get_children():
		b.remove_child(k)
		k.free()
	var s := PackedScene.new()
	s.pack(b)
	b.free()
	s.take_over_path(DIR + what + ".tscn")
	_scenes.append(s)
	glovebox.add_item(label, DIR + what + ".tscn", about, "Weapons")
	glovebox.items[-1]["picture"] = DIR + what + ".png"
	glovebox.items[-1]["found"] = found

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func online() -> bool:
	var n := _net()
	return n != null and bool(n.call("is_online"))

func host() -> bool:
	return not online() or bool(_net().call("is_server"))

func me() -> Node3D:
	for p in get_tree().get_nodes_in_group(&"player"):
		if p is Node3D and p.get("remote") != true:
			return p
	return null

# Whether this game looks after the thing.
func mine(n: Node) -> bool:
	var ent: Variant = _net().call("entity_of", n) if online() else null
	return ent == null or bool(ent.call("is_local_owner"))

func _path(n: Node) -> String:
	return str(get_tree().current_scene.get_path_to(n)) if n and n.is_inside_tree() else ""

func _at(p: String) -> Node:
	return get_tree().current_scene.get_node_or_null(NodePath(p)) if p != "" and get_tree().current_scene else null

# To everybody else. A guest's goes by way of the host.
func _tell(msg: Array) -> void:
	if online():
		_net().call("send_big", 0 if host() else 1, KEY, [int(_net().call("my_id"))] + msg)

func _heard(sender: int, kind: String, value: Variant) -> void:
	if kind != KEY or not value is Array or value.size() < 3 or not value[0] is int or not value[1] is String:
		return
	if host():
		if value[0] != sender or not _slowly(sender):
			return
		_net().call("send_big", 0, KEY, value)
	elif sender != 1 or value[0] == int(_net().call("my_id")):
		return
	var sc := get_tree().current_scene
	if sc == null:
		return
	match value[1]:
		"lit":                    # path, seconds
			var g := _at(str(value[2]))
			if g and g.has_method("lit") and value.size() > 3 and value[3] is float:
				g.call("lit", clampf(value[3], 0.05, 6.0))
		"pin":
			var g := _at(str(value[2]))
			if g and g.has_method("pin") and value.size() > 3:
				g.call("pin", value[3] == true)
		"loaded":                 # launcher, yes or no, the rocket it took
			var l := _at(str(value[2]))
			if l and l.has_method("take_state") and value.size() > 4:
				l.call("take_state", value[3] == true)
				remember(l)
				if host():
					remove(_at(str(value[4])))
		"fire":                   # from, which way, speed of the car it was fired from
			if value.size() > 4 and value[2] is Vector3 and value[3] is Vector3 and value[4] is Vector3 and (value[2] as Vector3).is_finite() and (value[3] as Vector3).length() > 0.5:
				_fly(FloatingOrigin.to_local_of(sc, value[2]), (value[3] as Vector3).normalized(), (value[4] as Vector3).limit_length(80.0), int(value[0]), [])
		"blast":                  # which, where, the thing that went off
			if value.size() > 4 and value[2] is int and value[3] is Vector3 and (value[3] as Vector3).is_finite():
				for f in get_tree().get_nodes_in_group(&"glovebox_rocket"):
					if value[2] == ROCKET and f.get("by") == value[0]:
						f.queue_free()
				_boom(clampi(value[2], 0, 1), FloatingOrigin.to_local_of(sc, value[3]))
				if host():
					remove(_at(str(value[4])))

func _slowly(peer: int) -> bool:
	var now := Time.get_ticks_msec()
	var l: Array = (_said.get(peer, []) as Array).filter(func(t: int) -> bool: return now - t < 1000)
	l.append(now)
	_said[peer] = l
	return l.size() < 30

# Only our own things can be taken away like this. Only the host does it.
func remove(n: Node) -> void:
	if n == null or not (n.has_method("lit") or n.has_method("is_rocket")):
		return
	var ent: Variant = _net().call("entity_of", n) if online() else null
	if ent:
		_net().call("despawn", int(ent.net_id))
	else:
		n.queue_free()

# ---------- what the things ask for ----------

func light(g: Node, secs: float) -> void:
	g.call("lit", secs)
	_tell(["lit", _path(g), secs])

func pin(g: Node, out: bool) -> void:
	g.call("pin", out)
	_tell(["pin", _path(g), out])

func loaded(l: Node, yes: bool, rocket: Node) -> void:
	l.call("take_state", yes)
	remember(l)
	_tell(["loaded", _path(l), yes, _path(rocket)])
	if rocket:
		if host():
			remove(rocket)
		else:
			(rocket as Node3D).visible = false

# So that somebody who joins later gets it the way it is.
func remember(l: Node) -> void:
	var ent: Variant = _net().call("entity_of", l) if online() else null
	if ent and ent.get("spawn_data") is Dictionary:
		(ent.get("spawn_data") as Dictionary)["loaded"] = l.get("full")

func fire(from: Vector3, dir: Vector3, v: Vector3, eye: Vector3, skip: Array) -> void:
	var f := _fly(from, dir, v, int(_net().call("my_id")) if online() else 0, skip)
	f.set("eye", eye)
	f.set("own", true)
	_tell(["fire", FloatingOrigin.to_world_of(get_tree().current_scene, from), dir, v])

func _fly(from: Vector3, dir: Vector3, v: Vector3, by: int, skip: Array) -> Node3D:
	var f := Flight.new()
	f.mod = self
	f.by = by
	f.skip = skip
	f.dir = dir
	f.carry = v
	get_tree().current_scene.add_child(f)
	f.global_position = from
	f.reset_physics_interpolation()
	Fx.launch(get_tree().current_scene, from, dir)
	return f

func blast(kind: int, at: Vector3, thing: Node) -> void:
	_tell(["blast", kind, FloatingOrigin.to_world_of(get_tree().current_scene, at), _path(thing)])
	if thing:
		if host():
			remove(thing)
		else:
			(thing as Node3D).visible = false
	_boom(kind, at)

func _boom(kind: int, at: Vector3) -> void:
	var sc := get_tree().current_scene as Node3D
	if sc == null:
		return
	var who := me()
	var ear: Vector3 = who.call("eye_position") if who and who.has_method("eye_position") else at + Vector3.UP * 50.0
	Fx.boom(sc, at, kind, ear)
	_shake = maxf(_shake, pow(clampf(1.0 - ear.distance_to(at) / 55.0, 0.0, 1.0), 2.0) * (1.3 if kind == ROCKET else 1.0))
	last = Hurt.new().run(self, kind, at)

# ---------- the ground shakes ----------

func _process(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if _shake <= 0.003 or cam == null:
		_shake = 0.0
		if is_instance_valid(_shook):
			_shook.h_offset = 0.0
			_shook.v_offset = 0.0
		_shook = null
		return
	_shook = cam
	_shake *= exp(-dt * 3.4)
	cam.h_offset = randf_range(-0.10, 0.10) * _shake
	cam.v_offset = randf_range(-0.10, 0.10) * _shake
