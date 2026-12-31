extends Node
# Puts a supercharger or turbo on a loose engine, and takes it off again. The host does it, so everybody gets the same engine.

const Boost := preload("boost.gd")
const KEY := "glovebox_boost"
const ASK := "glovebox_boost?"
const REACH := 3.0

var _sign: Label3D
var _t := 0.0
var _at: VehiclePart = null
var _what := ""              # what you hold: sc, tb or nothing
var _why := ""

func _ready() -> void:
	var net := _net()
	if net:
		net.connect(&"big_message", _message)

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	var n := _net()
	return n != null and bool(n.call("is_online"))

func _host() -> bool:
	return not _online() or bool(_net().call("is_server"))

func _me() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			return p as Node3D
	return null

static func mod_of(n: Variant) -> String:
	if not is_instance_valid(n) or not n is VehiclePart:
		return ""
	var s := str((n as VehiclePart).data.get("source", ""))
	return s.get_slice("|make_mod:", 1).get_slice("-", 0) if s.contains("|make_mod:") else ""

# The valve a loose turbo has on it.
static func valve_on(n: Node) -> int:
	var s := str((n as VehiclePart).data.get("source", "")).get_slice("|make_mod:", 1)
	return Boost.valve([s.get_slice("-", 1)] if s.contains("-") else [])

static func is_engine(n: Node) -> bool:
	return n is VehiclePart and (bool((n as VehiclePart).data.get("engine", false)) or str((n as VehiclePart).data.get("engine_kind", "")) != "")

func mods_on(p: VehiclePart) -> Array:
	return Boost.on_it(str(p.data.get("source", "")))

# What the player looks at when he holds one of these and an engine is in front of him, or when he looks at one that's on an engine.
# The game does the rest: the wrench on the screen, and F.
class Spot extends Node3D:
	var fitting: Node
	var vehicle: Node:
		get: return self

	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")

	func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
		return fitting.call("look", from, dir, most)

	func can_interact(_by: Node) -> bool:
		return true

	func get_interact_text() -> String:
		return fitting.call("words")

	func get_take_off_text(_by: Node = null) -> String:
		return fitting.call("words")

	func held_press(_by: Node) -> bool:
		return fitting.call("put_on")

	func take_off_press(_by: Node) -> void:
		fitting.call("take_off")

	func use_press(_by: Node) -> void:
		pass

var _spot: Node3D
var _off := ""               # which one you'd take off

func _enter_tree() -> void:
	_spot = Spot.new()
	_spot.name = "Spot"
	_spot.set("fitting", self)
	add_child(_spot)

func look(from: Vector3, dir: Vector3, _most: float) -> float:
	_at = null
	_off = ""
	_why = ""
	var me := _me()
	var it := me.get_node_or_null(^"Interactor") if me else null
	if it == null:
		return INF
	var held: Variant = it.get("held")
	_what = mod_of(held)
	if is_instance_valid(held) and _what == "":
		return INF
	var skip: Array[RID] = [(me as CollisionObject3D).get_rid()]
	if is_instance_valid(held) and held is CollisionObject3D:
		skip.append((held as CollisionObject3D).get_rid())
	var hit := {}
	var n: Node = null
	# Through anything small that's in between, like the thing in your hands touching the engine.
	for k in 4:
		hit = me.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + dir * REACH, Layers.WORLD | Layers.VEHICLES | Layers.PROPS, skip))
		n = hit.get("collider") as Node
		while n and not n is RigidBody3D:
			n = n.get_parent()
		if n == null or is_engine(n) or n.is_in_group(&"vehicle") or _what == "":
			break
		skip.append(hit.rid)
	_place = hit.get("position", Vector3.ZERO)
	# A turbo or blower sticks out of the engine it's on, so look for those too.
	if n == null or not is_engine(n) and not n.is_in_group(&"vehicle"):
		var wall := from.distance_to(_place) if n != null or not hit.is_empty() else REACH
		for q: Node in get_tree().get_nodes_in_group(&"vehicle_part"):
			if is_engine(q) and (q as Node3D).global_position.distance_squared_to(from) < 16.0 and not mods_on(q as VehiclePart).is_empty() and not _piece(q as VehiclePart, mods_on(q as VehiclePart), from, dir).is_empty() and _far < wall + 0.05:
				n = q
				_place = from + dir * _far
				break
	if n == null:
		return INF
	if n.is_in_group(&"vehicle"):
		if _what != "":
			_why = "Take the engine out first"
		return INF
	if not is_engine(n):
		return INF
	var p := n as VehiclePart
	var has := mods_on(p)
	if _what == "":
		_off = _piece(p, has, from, dir)
		if _off == "":
			return INF
	elif _slot(_what, has) == "":
		_why = "It has two already" if _what == "tb" else "It has that one already" if _what == "sc" or "tb" in has or "t2" in has else "It needs a turbo first"
		return INF
	_at = p
	_spot.global_position = _place
	return from.distance_to(_place)

var _place := Vector3.ZERO

func words() -> String:
	if _at == null or not is_instance_valid(_at):
		return ""
	if _what != "":
		return "Put the %s on" % str(Boost.NAMES[_what]).to_lower()
	return "Take the %s off" % str(Boost.NAMES["v%d" % maxi(Boost.valve(mods_on(_at)), 1) if _off == "vv" else _off]).to_lower() if _off != "" else ""

func put_on() -> bool:
	if _at == null or not is_instance_valid(_at) or _what == "":
		return false
	var it := _me().get_node(^"Interactor")
	var item := it.get("held") as Node
	if mod_of(item) == "":
		return false
	var p := _at
	var what := _what
	it.call("drop")
	ask(p, what, item)
	return true

func take_off() -> void:
	if _at != null and is_instance_valid(_at) and _off != "":
		ask(_at, "-" + _off, null)

# Which of the things on the engine you look at. The second turbo is the one on the left.
static var _far := 0.0      # how far away it is
static func _piece(p: VehiclePart, has: Array, from: Vector3, dir: Vector3) -> String:
	var hit: MeshInstance3D = null
	var near := INF
	var mid := 0.0
	var turbos := 0
	for m: MeshInstance3D in p.find_children("*", "MeshInstance3D", true, false):
		var n := str(m.name)
		if m.mesh == null or not n.contains("Blow") and not n.contains("Turbo") and (not n.contains("Valve") or n.contains("Cap")):
			continue
		if n.contains("Turbo"):
			mid += p.to_local(m.global_transform * m.get_aabb().get_center()).x
			turbos += 1
		var inv := m.global_transform.affine_inverse()
		var small := n.contains("Valve")
		var at: Variant = m.get_aabb().grow(0.012 if small else 0.0).intersects_ray(inv * from, (inv.basis * dir).normalized())
		# The valve is in front of the turbo's own box from most sides, not from all.
		if at is Vector3 and from.distance_to(m.global_transform * (at as Vector3)) - (0.22 if small else 0.0) < minf(near, REACH):
			near = from.distance_to(m.global_transform * (at as Vector3)) - (0.22 if small else 0.0)
			hit = m
	_far = near + (0.22 if hit != null and str(hit.name).contains("Valve") else 0.0)
	if hit == null:
		return ""
	if str(hit.name).contains("Valve"):
		return "vv"
	if str(hit.name).contains("Blow"):
		return "sc" if "sc" in has else ""
	if not "t2" in has or not "tb" in has:
		return "tb" if "tb" in has else "t2" if "t2" in has else ""
	return "t2" if p.to_local(hit.global_transform * hit.get_aabb().get_center()).x < mid / turbos else "tb"

# Only says something when it doesn't fit.
func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.1
	var me := _me()
	var it := me.get_node_or_null(^"Interactor") if me else null
	var held: Variant = it.get("held") if it else null
	_say(_why if mod_of(held) != "" else "", _place)

# Where it goes: the second turbo sits on the other side. Empty when there's no room left.
static func _slot(what: String, has: Array) -> String:
	if what == "tb" and "tb" in has:
		return "" if "t2" in has else "t2"
	if what.begins_with("v"):
		return what if ("tb" in has or "t2" in has) and Boost.valve(has) != int(what.trim_prefix("v")) else ""
	return "" if what in has else what

func _say(text: String, at := Vector3.ZERO) -> void:
	if text == "":
		if is_instance_valid(_sign):
			_sign.visible = false
		return
	if not is_instance_valid(_sign):
		_sign = Label3D.new()
		_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sign.no_depth_test = true
		_sign.fixed_size = true
		_sign.pixel_size = 0.0011
		_sign.font_size = 28
		_sign.outline_size = 8
		_sign.modulate = Color(1.0, 0.85, 0.45)
		add_child(_sign)
	_sign.text = text
	_sign.visible = true
	_sign.global_position = at

func ask(engine: Node, what: String, item: Node) -> void:
	var sc := get_tree().current_scene
	var a := str(sc.get_path_to(engine))
	var b := str(sc.get_path_to(item)) if item else ""
	if _host():
		_do(a, what, b)
	else:
		_net().call("send_big", 1, ASK, [a, what, b])

func _message(sender: int, kind: String, value: Variant) -> void:
	if kind == ASK and _host() and value is Array and value.size() == 3 and value[0] is String and value[1] is String and value[2] is String:
		_do(value[0], value[1], value[2])
	elif kind == KEY and sender == 1 and not _host() and value is Array and value.size() == 2 and value[0] is String and value[1] is String and str(value[1]).begins_with("maker:res://"):
		var p := get_tree().current_scene.get_node_or_null(NodePath(value[0]))
		if p and is_engine(p):
			_dress(p as VehiclePart, value[1])

func _do(a: String, what: String, b: String) -> void:
	var sc := get_tree().current_scene
	var p := sc.get_node_or_null(NodePath(a)) as VehiclePart
	var off := what.begins_with("-")
	var k := what.trim_prefix("-")
	if p == null or not is_engine(p) or not Boost.NAMES.has(k) and k != "vv":
		return
	var has := mods_on(p)
	var item := sc.get_node_or_null(NodePath(b)) if b != "" else null
	var was := Boost.valve(has)
	var turbos := int("tb" in has) + int("t2" in has)
	var give := ""               # what comes off
	if off:
		if k == "vv" and (turbos == 0 or was == 0) or k != "vv" and not k in has:
			return
	else:
		if mod_of(item) != k:
			return
		k = _slot(k, has)
		if k == "":
			return
	var base := Boost.base_of(str(p.data.get("source", "")), str(p.data.get("engine_kind", "")))
	if base == "jet":
		return                   # that one is a turbo already
	var now := was
	if k.begins_with("v"):
		give = "v%d" % was if was > 0 else ""
		now = 0 if off else int(k.trim_prefix("v"))
	elif off:
		has.erase(k)
		give = k if k == "sc" else "tb" if was == 1 else "tb-v%d" % was
	else:
		if k != "sc" and turbos == 0:
			now = valve_on(item)
		has.append(k)
	has = has.filter(func(m: String) -> bool: return not m.begins_with("v"))
	has.append("v%d" % now)
	var src := Boost.source(has, base)
	_dress(p, src)
	var net := _net()
	var ent: Node = net.call("entity_of", p) if net else null
	if ent and ent.get("spawn_data") is Dictionary:
		(ent.get("spawn_data") as Dictionary)["source"] = src
	if _online():
		net.call("send_big", 0, KEY, [a, src])
	if give != "":
		_give(p, give)
	if not off:
		var e2: Node = net.call("entity_of", item) if net else null
		if _online() and e2:
			net.call("despawn", int(e2.get("net_id")))
		else:
			item.queue_free()

func _give(p: VehiclePart, what: String) -> void:
	var sc := get_tree().current_scene
	var at := p.global_transform.translated(Vector3.UP * 0.7)
	if _online():
		_net().call("spawn", Boost.PART, at, 1, Boost.data(what))
		return
	var n := (load(Boost.PART) as PackedScene).instantiate() as Node3D
	n.call("setup", Boost.data(what))
	var nm := "Boost_%s" % what
	var i := 2
	while sc.has_node(NodePath(nm)):
		nm = "Boost_%s_%d" % [what, i]
		i += 1
	n.name = nm
	sc.add_child(n)
	n.global_transform = at

func _dress(p: VehiclePart, src: String) -> void:
	p.data["source"] = src
	if p.data.get("engine_load") is Dictionary:
		(p.data.engine_load as Dictionary).erase("own")
	p.call("_build")
	p.sleeping = false
	var path := "res://assets/shared/sounds/radiobutton.ogg"
	if ResourceLoader.exists(path):
		var s := AudioStreamPlayer3D.new()
		s.stream = load(path)
		s.pitch_scale = 0.5
		s.unit_size = 4.0
		p.add_child(s)
		s.finished.connect(s.queue_free)
		s.play()
