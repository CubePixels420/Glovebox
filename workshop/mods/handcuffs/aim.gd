extends Node3D
# What your hands find when you look at somebody who's cuffed, at somebody you could cuff, or, with one of them in tow, at a seat for
# him. There's one of these in every game, and it goes to wherever you look.

const REACH := 2.5

var mod: Node
var vehicle: Node:           # the game asks for this after aim_t()
	get: return self
var on := {}                 # { kind = "cuff" / "man" / "out" / "seat", man, car, seat }

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")

func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	on = {}
	var me: Node3D = mod.call("me")
	if me == null or bool(mod.call("sits", me)):
		return INF
	var armed: bool = mod.call("cuffs_of", me) != null
	var best := INF
	for m: Node in get_tree().get_nodes_in_group(&"tld_munkas"):
		var man := m as CharacterController
		if man == null or man.global_position.distance_squared_to(from) > 16.0 or bool(man.call("is_dead")) or not man.is_visible_in_tree():
			continue
		var worn: Node = mod.call("worn_of", man)
		if worn == null and not armed:
			continue
		var car: Node3D = mod.call("car_of", man)
		var at := man.global_position
		var a := at + Vector3.UP * 0.25
		var b := at + Vector3.UP * (man.height - 0.12)
		if car:
			var h: Vector3 = man.call("head_center")
			if h == Vector3.INF:
				h = man.global_position + car.global_basis.y * 0.5
			a = h - car.global_basis.y * 0.45
			b = h
		var t := _near(from, dir, a, b)
		var far := t.x - 0.2
		if t.x < 0.0 or t.y > 0.27 or t.x > REACH or far >= best:
			continue
		if car == null and far > most + 0.05:
			continue
		if car and (bool(car.call("in_the_way", from, from + dir * maxf(far, 0.1))) or (car as RigidBody3D).linear_velocity.length() > 1.5):
			continue
		best = far
		on = { kind = "cuff" if worn == null else "out" if car else "man", man = man }
		global_position = from + dir * t.x
	if best < INF:
		return best
	return _seat(me, from, dir, most)

# How far along the way you look he is, and how far beside it.
static func _near(from: Vector3, dir: Vector3, a: Vector3, b: Vector3) -> Vector2:
	var p := Geometry3D.get_closest_points_between_segments(from, from + dir * 6.0, a, b)
	return Vector2((p[0] - from).dot(dir), p[0].distance_to(p[1]))

# With him behind you, a car's seat or door is where he goes.
func _seat(me: Node3D, from: Vector3, dir: Vector3, most: float) -> float:
	var man: Node3D = mod.call("led")
	if man == null:
		return INF
	for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var car := v as Vehicle
		if car == null or car.global_position.distance_squared_to(from) > 100.0 or car.linear_velocity.length() > 1.5:
			continue
		var a := car.aim_of(me)
		var i := -1
		var at := Vector3.ZERO
		match str(a.get("kind", "")):
			"seat":
				i = int(a.index)
				var s := car.seats[i] as VehicleSeat
				at = s.position + s.cushion_offset
			"opening":
				var o := car.openings[a.index] as VehicleOpening
				at = o.base * o.handle if o.handle != Vector3.ZERO else o.position
				at.x += signf(at.x) * 0.22        # in front of it, or the bars of a police car would be in the way
				for k in car.seats.size():
					if car.own_door(k) == int(a.index) and car.is_free(k):
						i = k
						break
		if i < 0 or not car.is_free(i) or bool(mod.call("shut_off", car, i)):
			continue
		var p := car.to_global(at)
		var t := clampf((p - from).dot(dir), 0.1, REACH)
		if t > most + 1.2:
			continue                  # behind a wall
		on = { kind = "seat", man = man, car = car, seat = i }
		global_position = p
		return minf(t, most)
	return INF

func can_interact(_by: Node) -> bool:
	return not on.is_empty()

func get_interact_text() -> String:
	match str(on.get("kind", "")):
		"cuff":
			return "Handcuff him"
		"out":
			return "Take him out"
		"man":
			return "Let go of him" if is_instance_valid(on.man) and bool(mod.call("mine", on.man)) else "Take him along"
		"seat":
			return "Put him in here"
	return ""

func use_press(_by: Node) -> void:
	if on.is_empty() or not is_instance_valid(on.man):
		return
	match str(on.kind):
		"cuff":
			mod.call("click")
		"out":
			mod.call("ask", "out", on.man)
		"man":
			mod.call("ask", "go" if bool(mod.call("mine", on.man)) else "come", on.man)
		"seat":
			if is_instance_valid(on.car):
				mod.call("ask", "seat", on.man, on.car, int(on.seat))

func use_release(_by: Node, _tap: bool) -> void:
	pass

func get_take_off_text(_by: Node = null) -> String:
	return "Take the handcuffs off" if str(on.get("kind", "")) in ["man", "out"] else ""

func take_off_press(_by: Node) -> void:
	if get_take_off_text() != "" and is_instance_valid(on.man):
		mod.call("ask", "off", on.man)

func hand_target(_by: Node) -> Array:
	return [self, Vector3.ZERO]
