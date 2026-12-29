extends Node
# The rear-view mirror turns far enough for the passenger, and a sun visor stays where a passenger puts it.

const REACH := 0.85      # radians sideways, enough for the passenger; the game stops at 0.4
const TILT := 0.4        # up and down stays as it is

var glovebox: Node

func car_added(car: Node) -> void:
	_mirrors(car)
	_visors(car)

# The game makes the mirrors a moment after the car. Only the one in the middle turns further: side mirrors would swing off their mounts.
func _mirrors(car: Node) -> void:
	for i in 40:
		await get_tree().create_timer(0.1).timeout
		if not is_instance_valid(car):
			return
		for m: Node3D in car.get("mirrors"):
			if not m.has_meta(&"glovebox_wide"):
				m.set_meta(&"glovebox_wide", true)
				if absf(((car as Node3D).global_transform.affine_inverse() * m.global_position).x) < 0.3:
					_widen(m)
		if i > 10 and not (car.get("mirrors") as Array).is_empty():
			return

func _widen(m: Node3D) -> void:
	m.set("turn_range", maxf(float(m.get("turn_range")), REACH))
	if m.get("_hinged") != true:
		var stem: Variant = _stem(m)
		if stem != null:
			m.call("set_hinge", stem)
	# The game has one limit for both ways. This keeps the tilt where it was, before the car tells the other players.
	var others := m.get_signal_connection_list(&"turned")
	for c: Dictionary in others:
		m.disconnect(&"turned", c.callable)
	m.connect(&"turned", func() -> void:
		var base := float(m.get("base_pitch"))
		var to := clampf(float(m.get("pitch")), base - TILT, base + TILT)
		if not is_equal_approx(to, float(m.get("pitch"))):
			m.call("set_angles", m.get("yaw"), to))
	for c: Dictionary in others:
		m.connect(&"turned", c.callable)

# Where the mirror's arm ends: the point of its housing furthest from the glass, near the middle.
func _stem(m: Node3D) -> Variant:
	var inv := m.global_transform.affine_inverse()
	var size: Vector2 = m.get("size")
	var far := size.y * 0.5 + 0.02
	var ends := PackedVector3Array()
	for part: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		if part.name == "Glass" or part.mesh == null:
			continue
		var x := inv * part.global_transform
		for k in part.mesh.get_surface_count():
			for v: Vector3 in part.mesh.surface_get_arrays(k)[Mesh.ARRAY_VERTEX]:
				var p := x * v
				var d := Vector2(p.y, p.z).length()
				if absf(p.x) > 0.06 or d > 0.25:
					continue
				if d > far + 0.004:
					far = d
					ends.clear()
				if d > far - 0.004:
					ends.append(p)
	if ends.is_empty():
		return null
	var mid := Vector3.ZERO
	for p in ends:
		mid += p
	return mid / ends.size()

# The game never tells the car's owner that a passenger swung a visor to the side, so the owner's next update puts it back.
func _visors(car: Node) -> void:
	var list := []
	for o: Node in car.get("openings"):
		if o.has_meta(&"visor"):
			list.append(o)
	if not list.is_empty():
		var w := Visors.new()
		w.name = "GloveboxVisors"
		w.list = list
		w.mod = self
		car.add_child(w)

# Passes a passenger's visor on to whoever is in charge of the car. Players without Glovebox simply don't receive it.
func tell_visor(car: Node, k: int, to: float, last: bool) -> void:
	var net := get_node_or_null(^"/root/Net")
	if net == null or not bool(net.call("is_online")):
		return
	var ent: Variant = net.call("entity_of", car)
	if ent == null or int(ent.owner_peer) == multiplayer.get_unique_id():
		return
	if last:
		_visor_last.rpc_id(int(ent.owner_peer), int(ent.net_id), k, to)
	else:
		_visor.rpc_id(int(ent.owner_peer), int(ent.net_id), k, to)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _visor(id: int, k: int, to: float) -> void:
	set_visor(id, k, to)

@rpc("any_peer", "call_remote", "reliable")
func _visor_last(id: int, k: int, to: float) -> void:
	set_visor(id, k, to)

func set_visor(id: int, k: int, to: float) -> void:
	var net := get_node_or_null(^"/root/Net")
	var ent: Variant = (net.get("entities") as Dictionary).get(id) if net else null
	if ent == null or not is_instance_valid(ent.body) or not is_finite(to) or not ent.body.has_meta(&"glovebox"):
		return
	var i := 0
	for o: Node in ent.body.openings:
		if o.has_meta(&"visor"):
			if i == k:
				var v: Dictionary = o.get_meta(&"visor")
				v.target = clampf(to, float(v.tld.min_x), float(v.tld.max_x))
			i += 1

class Visors extends Node:
	const SETTLE := 1500
	var list := []
	var mine := {} # which visor -> what I set it to, what it was before, and when
	var send := 0.0
	var mod: Node

	func _init() -> void:
		process_priority = -100 # before the car moves its visors, after the network has spoken

	func _process(dt: float) -> void:
		send = maxf(send - dt, 0.0)
		var car := get_parent()
		if not bool(car.get("_remote")):
			mine.clear() # my own car: nobody overrides it
			return
		var using: Dictionary = car.get("_using")
		var held: Object = null
		if str(using.get("kind", "")) == "opening" and int(using.index) < (car.openings as Array).size():
			held = car.openings[int(using.index)]
		var now := Time.get_ticks_msec()
		for k in list.size():
			var o: Variant = list[k]
			if not is_instance_valid(o):
				continue
			var v: Dictionary = o.get_meta(&"visor")
			if o == held:
				if not mine.has(k):
					mine[k] = { was = float(v.target), want = float(v.target), at = now, told = INF }
				var m: Dictionary = mine[k]
				# use_drag moves swing and target together. If only target changed, that was the network.
				if absf(float(v.swing) - float(v.target)) < 0.01:
					m.want = float(v.target)
				m.at = now
				if send <= 0.0 and not is_equal_approx(float(m.told), float(m.want)):
					send = 0.06
					m.told = m.want
					_tell(car, k, float(m.want), false)
			if mine.has(k):
				var m: Dictionary = mine[k]
				if o != held and not m.has("done"):
					m["done"] = true
					_tell(car, k, float(m.want), true)
				if o == held:
					m.erase("done")
				var got := float(v.target)
				if now - int(m.at) > SETTLE and absf(got - float(m.want)) > 0.6 and absf(got - float(m.was)) > 0.6:
					mine.erase(k) # someone else has moved it since
				elif absf(got - float(m.want)) > 0.01:
					v.target = m.want

	func _tell(car: Node, k: int, to: float, last: bool) -> void:
		if is_instance_valid(mod):
			mod.call("tell_visor", car, k, to, last)
