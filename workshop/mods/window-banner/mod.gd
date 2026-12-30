extends Node
# The banner across the top of a race car's windshield. The host puts it on and takes it off, so everybody has the same.

const DIR := "res://glovebox/mods/window-banner/"
const SCENE := DIR + "banner.tscn"
const Banner := preload("banner.gd")
const Pane := preload("pane.gd")
const ASK := "glovebox_banner?"
const GIVE := "glovebox_banner!"
const REACH := 3.0
const NODE := ^"GloveboxBanner"
const CLICK := "res://assets/shared/sounds/radiobutton.ogg"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name
var _spot: Node3D
var _car: Node3D             # what you look at
var _no_glass := false       # and its windshield is gone

# What the player looks at: a windshield with a banner in his hands, or one that's on. The game does the wrench and F.
class Spot extends Node3D:
	var mod: Node
	var vehicle: Node:
		get: return self
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
		return mod.call("look", from, dir, most)
	func can_interact(_by: Node) -> bool:
		return true
	func get_interact_text() -> String:
		return mod.call("words")
	func get_take_off_text(_by: Node = null) -> String:
		return mod.call("words")
	func held_press(_by: Node) -> bool:
		return mod.call("put_on")
	func take_off_press(_by: Node) -> void:
		mod.call("take_off")
	func use_press(_by: Node) -> void:
		mod.call("put_on")       # E does it too: with something in your hands it's the key you try first

func _ready() -> void:
	var r := RigidBody3D.new()
	r.name = "WindshieldBanner"
	r.set_script(load(DIR + "item.gd"))
	for k in r.get_children():
		r.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(r)
	r.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("Windshield banner", SCENE, "Hold it, look at a windshield and press E, F or click. It goes across the top, like on a race car. Look at it and press F to take it off.", "Vehicle parts")
	glovebox.items[-1]["picture"] = DIR + "banner.png"
	glovebox.items[-1]["found"] = { chance = 0.5 }
	_spot = Spot.new()
	_spot.name = "Spot"
	_spot.mod = self
	add_child(_spot)
	var net := _net()
	if net:
		net.connect(&"big_message", _message)

func car_added(car: Node) -> void:
	if not is_instance_valid(car) or not car.is_inside_tree() or car.has_node(NODE) or not car.get("seats") is Array or (car.get("seats") as Array).is_empty():
		return
	var b := Banner.new()
	b.name = "GloveboxBanner"
	b.car = car
	car.add_child(b)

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

static func _is_one(n: Variant) -> bool:
	return is_instance_valid(n) and n is Node and (n as Node).scene_file_path == SCENE or is_instance_valid(n) and n is Node and (n as Node).get_script() is Script and str(((n as Node).get_script() as Script).resource_path) == DIR + "item.gd"

func holding() -> Node:
	var me := _me()
	var it := me.get_node_or_null(^"Interactor") if me else null
	var h: Variant = it.get("held") if it else null
	return h as Node if _is_one(h) else null

func look(from: Vector3, dir: Vector3, most: float) -> float:
	_car = null
	_no_glass = false
	var me := _me()
	var it := me.get_node_or_null(^"Interactor") if me else null
	if it == null:
		return INF
	var h: Variant = it.get("held")
	var one := _is_one(h)
	if is_instance_valid(h) and not one:
		return INF
	var best := INF
	for car in get_tree().get_nodes_in_group(&"vehicle"):
		var b := car.get_node_or_null(NODE)
		if b == null or bool(b.get("on")) == one or (car as Node3D).global_position.distance_squared_to(from) > 144.0:
			continue
		var d := _pane_at(car as Node3D, b, from, dir) if one else float(b.call("hit", from, dir, minf(REACH, most)))
		if d < best:
			best = d
			_car = car as Node3D
	if _car:
		_spot.global_position = from + dir * best
		# In front of the glass and whatever is right behind it.
		best = maxf(best - 0.06, 0.02)
	return best

func _pane_at(car: Node3D, b: Node, from: Vector3, dir: Vector3) -> float:
	var g: Node = b.call("glass")
	if g == null:
		return INF
	var best := INF
	var beside := INF
	var out := car.global_transform.affine_inverse()
	var a := out * from
	var way := (out.basis * dir).normalized()
	for e: Dictionary in Pane.find(car, g):
		var mi := e.mi as MeshInstance3D
		# A bit beside the glass counts too, it's a thin slanted thing to hit from the side of a car.
		var at: Variant = (e.b as AABB).grow(0.16).intersects_ray(a, way)
		if at is Vector3 and a.distance_to(at) < REACH - 0.3:
			beside = minf(beside, maxf(a.distance_to(at), 0.15))
		if not mi.is_visible_in_tree() or Banner.gone(g, mi, e.i):
			_no_glass = beside < INF
			continue
		var inv := mi.global_transform.affine_inverse()
		var t := float(g.call("_seg_tris", inv * from, inv * (from + dir * REACH), mi, (g.call("_islands_of", mi) as Array)[e.i]))
		if t < INF:
			best = minf(best, t * REACH)
	return best if best < INF else beside + 0.3 if beside < INF else INF

func words() -> String:
	return "" if not is_instance_valid(_car) else "The windshield is broken" if holding() and _no_glass else "Put the banner on" if holding() else "Take the banner off"

func put_on() -> bool:
	var item := holding()
	if item == null or not is_instance_valid(_car):
		return false
	if _no_glass:
		get_node(^"/root/Core").call("toast", "This car's windshield is broken. Fix it first, for example with a window hammer.")
		return true
	_me().get_node(^"Interactor").call("drop")
	_ask(_car, true, item)
	return true

func take_off() -> void:
	if is_instance_valid(_car) and holding() == null:
		_ask(_car, false, null)

func _ask(car: Node, on: bool, item: Node) -> void:
	var sc := get_tree().current_scene
	var a := str(sc.get_path_to(car))
	var b := str(sc.get_path_to(item)) if item else ""
	if _host():
		_do(a, on, b, 1)
	else:
		_net().call("send_big", 1, ASK, [a, on, b])

func _message(sender: int, kind: String, value: Variant) -> void:
	if kind == ASK and _host() and value is Array and value.size() == 3 and value[0] is String and value[1] is bool and value[2] is String:
		_do(value[0], value[1], value[2], sender)
	elif kind == GIVE and sender == 1 and not _host() and value is String:
		_take(NodePath(value))

func _do(a: String, on: bool, b: String, who: int) -> void:
	var sc := get_tree().current_scene
	var car := sc.get_node_or_null(NodePath(a)) as Node3D
	var strip := car.get_node_or_null(NODE) if car else null
	if strip == null or bool(strip.get("on")) == on:
		return
	var net := _net()
	if on:
		var item := sc.get_node_or_null(NodePath(b)) if b != "" else null
		if not _is_one(item):
			return
		var ent: Node = net.call("entity_of", item) if net else null
		if _online() and ent:
			net.call("despawn", int(ent.get("net_id")))
		else:
			item.queue_free()
		strip.call("put", true)
	else:
		strip.call("put", false)
		var at := Transform3D(car.global_basis.orthonormalized(), car.global_position + Vector3.UP * 1.6)
		var p: Node3D = net.call("player_node", who) as Node3D if _online() and who != 1 else _me()
		if p and p.has_method("aim_ray"):
			var ray: Array = p.call("aim_ray")
			at = Transform3D(Basis(), (ray[0] as Vector3) + (ray[1] as Vector3).normalized() * 0.6)
		var n: Node3D
		if _online():
			n = net.call("spawn", SCENE, at, who) as Node3D
			if n and who != 1:
				net.call("send_big", who, GIVE, str(sc.get_path_to(n)))
		else:
			n = _scene.instantiate() as Node3D
			var i := 1
			while sc.has_node(NodePath("WindshieldBanner_%d" % i)):
				i += 1
			n.name = "WindshieldBanner_%d" % i
			sc.add_child(n)
			n.global_transform = at
		if n and who == 1:
			_take(sc.get_path_to(n))
	_sound(car)

# Into your hands. In somebody else's game it can take a moment before it's there.
func _take(path: NodePath) -> void:
	for i in 40:
		var n := get_tree().current_scene.get_node_or_null(path) if get_tree().current_scene else null
		var me := _me()
		var it := me.get_node_or_null(^"Interactor") if me else null
		if n and it:
			await get_tree().physics_frame
			if is_instance_valid(n) and it.get("held") == null:
				it.call("pick_up", n)
			return
		await get_tree().create_timer(0.05).timeout

func _sound(car: Node3D) -> void:
	if not ResourceLoader.exists(CLICK):
		return
	var s := AudioStreamPlayer3D.new()
	s.stream = load(CLICK)
	s.pitch_scale = 0.8
	s.max_distance = 20.0
	car.add_child(s)
	s.finished.connect(s.queue_free)
	s.play()
