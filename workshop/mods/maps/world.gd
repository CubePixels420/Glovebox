extends Node3D
# The maps lie out in the desert, east of the house, in the same place for everybody: the place comes from the world's seed. Each player's
# game puts up the ones that somebody is near, so nothing about them has to be sent around.

const Place := preload("place.gd")
const Look := preload("look.gd")
const Shape := preload("shape.gd")
const MODIFIER := "res://addons/alapok_terrain/terrain_modifier.gd"
const FIRST := 5600.0         # m from the house to the nearest row
const APART := 2600.0
const SHAPE_NEAR := 3600.0
const NEAR := 2500.0
const FAR := 4300.0
const EDGE := 80.0            # m in which the ground goes back to how it was

var list: Array = []          # from mod.gd: { id, title, about, slot }
var gen: Object
var start := Vector3.ZERO     # the house, in the world
var slippery := false

var spots := {}               # id: { at, place, shaped, node, asked }
var _thread: Thread
var _doing := ""
var _t := 0.0
var _busy := false
var _quiet: Array[Node] = []
var _calm_until := 0
var _back := []               # where you came from
var _day: Node

func _ready() -> void:
	add_to_group(&"ground_shapers")
	add_to_group(&"solid_shapers")
	Look.ready()
	for m: Dictionary in list:
		var p := Place.new()
		if p.ground_from(m.id):
			spots[m.id] = { at = _find(m.slot, p.half), place = p, shaped = false, node = null, asked = 0, bad = false }
	_keep_clear()

func _exit_tree() -> void:
	if _thread:
		var n: Variant = _thread.wait_to_finish()
		if n is Node:
			n.free()

# The flattest bit round about its place on the grid.
func _find(slot: Array, half: Vector2) -> Vector3:
	var mid := start + Vector3(FIRST + APART * float(slot[0]), 0.0, APART * float(slot[1]))
	var best := mid
	var least := INF
	for n in 25:
		var c := mid + Vector3((n % 5 - 2) * 170.0, 0.0, (n / 5 - 2) * 170.0)
		var lo := INF
		var hi := -INF
		var sum := 0.0
		for q in 49:
			var h: float = gen.call("height", c.x + (q % 7 - 3) / 3.0 * (half.x + EDGE), c.z + (q / 7 - 3) / 3.0 * (half.y + EDGE))
			lo = minf(lo, h)
			hi = maxf(hi, h)
			sum += h
		if hi - lo < least - 0.5:
			least = hi - lo
			best = Vector3(c.x, snappedf(sum / 49.0, 0.01), c.z)
	return best

# Hills, rocks and cacti the game would put where a map is.
func _keep_clear() -> void:
	var world := get_parent()
	for n: String in ["Mountains", "Rocks"]:
		var m := world.get_node_or_null(NodePath(n))
		if m == null or not m.has_method("_spot") or not m.has_method("_cell") or not m.get("_done") is Dictionary:
			continue
		var cell: float = m.call("_cell")
		var room := 700.0 if n == "Mountains" else 130.0
		var done: Dictionary = m.get("_done")
		for id: String in spots:
			var at: Vector3 = spots[id].at
			var r: Vector2 = spots[id].place.half + Vector2.ONE * room
			for i in range(floori((at.x - r.x) / cell), floori((at.x + r.x) / cell) + 1):
				for j in range(floori((at.z - r.y) / cell), floori((at.z + r.y) / cell) + 1):
					var k := Vector2i(i, j)
					var s: Vector2 = m.call("_spot", k)
					if absf(s.x - at.x) < r.x and absf(s.y - at.z) < r.y:
						if is_instance_valid(done.get(k)):
							(done[k] as Node).queue_free()
						done[k] = null
	var lakes := world.get_node_or_null(^"Lakes")
	if lakes:
		for id: String in spots:
			var p := Node3D.new()
			p.name = "Glovebox_" + id
			p.set_meta(&"radius", (spots[id].place.half as Vector2).length() * 0.86)
			lakes.add_child(p)
			p.global_position = FloatingOrigin.to_local_of(self, spots[id].at)

func _viewers() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p in get_tree().get_nodes_in_group(&"player"):
		out.append(FloatingOrigin.to_world_of(self, (p as Node3D).global_position))
	var net := get_node_or_null(^"/root/Net")
	if net and net.has_method("player_entities"):
		for e: Variant in net.call("player_entities"):
			var b: Variant = e.get("body") if e else null
			if is_instance_valid(b) and b is Node3D:
				out.append(FloatingOrigin.to_world_of(self, (b as Node3D).global_position))
	return out

func _off(id: String, w: Vector3) -> float:
	var at: Vector3 = spots[id].at
	var h: Vector2 = spots[id].place.half
	return Vector2(maxf(absf(w.x - at.x) - h.x, 0.0), maxf(absf(w.z - at.z) - h.y, 0.0)).length()

# The game asks this before it lets go of things: is the place they lie on there yet?
func ground_ready(w: Vector3, r: float) -> bool:
	for id: String in spots:
		var s: Dictionary = spots[id]
		if s.bad or _off(id, w) > r + EDGE:
			continue
		if s.node == null or not s.node.has_meta(&"up"):
			s.asked = Time.get_ticks_msec()
			return false
	return true

func up(id: String) -> bool:
	return spots.has(id) and spots[id].node != null and spots[id].node.has_meta(&"up")

func _process(dt: float) -> void:
	if _thread and not _thread.is_alive():
		_put_up(_thread.wait_to_finish())
		_thread = null
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.25
	var who := _viewers()
	var now := Time.get_ticks_msec()
	for id: String in spots:
		var s: Dictionary = spots[id]
		if s.bad:
			continue
		var d := INF
		for w in who:
			d = minf(d, _off(id, w))
		var asked: bool = s.asked > 0 and now - int(s.asked) < 60000
		if not s.shaped and (d < SHAPE_NEAR or asked):
			_shape(id)
		if s.node == null and (d < NEAR or asked) and _thread == null:
			_doing = id
			_thread = Thread.new()
			_thread.start(_make.bind(s.place))
		elif s.node != null and d > FAR and not asked:
			s.node.queue_free()
			s.node = null
			s.place.meshes = []
	_lights(who)
	_quiet_down(who)

# The houses along the road count as "still loading" for as long as the nearest ones aren't built. For somebody on a map they never are,
# they're too far off, and cars would be held in the air for good. The ground here answers for itself, in ground_ready.
func _quiet_down(who: Array[Vector3]) -> void:
	var on := who.any(func(w: Vector3) -> bool: return on_a_map(w) != "") or Time.get_ticks_msec() < _calm_until
	if on:
		for n in get_tree().get_nodes_in_group(&"load_busy"):
			if n.has_method("planned_at"):
				n.remove_from_group(&"load_busy")
				_quiet.append(n)
	elif not _quiet.is_empty():
		for n in _quiet:
			if is_instance_valid(n):
				n.add_to_group(&"load_busy")
		_quiet = []

static func _make(p: RefCounted) -> Node3D:
	p.read()
	return p.build() if not p.meshes.is_empty() else null

func _put_up(n: Variant) -> void:
	var s: Dictionary = spots[_doing]
	if not n is Node3D:
		s.bad = true
		return
	(n as Node3D).physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(n)
	n.global_position = FloatingOrigin.to_local_of(self, s.at)
	s.node = n
	_grip(n)
	# Two steps, so the physics know about it.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if is_instance_valid(n):
		n.set_meta(&"up", true)

func _shape(id: String) -> void:
	var s: Dictionary = spots[id]
	s.shaped = true
	if not ResourceLoader.exists(MODIFIER):
		return
	var m := Node3D.new()
	m.set_script(load(MODIFIER))
	m.name = "Ground_" + id
	m.set("shape", 0)
	m.set("mode", 6)
	m.set("size", (s.place.half as Vector2) * 2.0 + Vector2.ONE * EDGE * 2.0)
	m.set("falloff", 0.0)
	m.set("priority", 20)
	m.set("form", Shape.new(s.at, s.place, EDGE))
	add_child(m)
	m.global_position = FloatingOrigin.to_local_of(self, s.at)

func set_slippery(on: bool) -> void:
	slippery = on
	for id: String in spots:
		if spots[id].node:
			_grip(spots[id].node)

# Only counts for the cars you drive yourself: each player's game works out his own.
func _grip(n: Node) -> void:
	var b := n.get_node_or_null(^"Solid_asphalt")
	if b:
		b.set_meta(&"surface", "metal" if slippery else "asphalt")

# The nearest floodlights, when it's dark.
const MOST := 14
func _lights(who: Array[Vector3]) -> void:
	if _day == null or not is_instance_valid(_day):
		_day = null
		for n in get_tree().get_nodes_in_group(&"net_sync"):
			if n.has_method("is_night") and n.has_method("hour"):
				_day = n
	var dark := _day != null and bool(_day.call("is_night"))
	Look.night(1.0 if dark else 0.0)
	var cam := get_viewport().get_camera_3d()
	var all := get_tree().get_nodes_in_group(&"glovebox_map_light")
	if all.is_empty():
		return
	if not dark or cam == null:
		for l: Light3D in all:
			l.visible = false
		return
	var at := cam.global_position - cam.global_basis.z * 20.0
	var far := []
	for l: Light3D in all:
		far.append([l.global_position.distance_squared_to(at), l])
	far.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in far.size():
		(far[i][1] as Light3D).visible = i < MOST

# ---------- going there ----------

func _me() -> Node3D:
	for p in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			return p as Node3D
	return null

func _toast(t: String) -> void:
	get_node(^"/root/Core").call("toast", t)

static func car_of(me: Node) -> Node3D:
	var s: Variant = me.get("seat")
	while is_instance_valid(s) and s is Node and not (s as Node).is_in_group(&"vehicle"):
		s = (s as Node).get_parent()
	return s as Node3D if is_instance_valid(s) and s is Node3D else null

func on_a_map(w: Vector3) -> String:
	for id: String in spots:
		if _off(id, w) < EDGE:
			return id
	return ""

func has_back() -> bool:
	return not _back.is_empty()

func go(id: String) -> void:
	var me := _me()
	if _busy or me == null or not spots.has(id):
		return
	_busy = true
	var here := FloatingOrigin.to_world_of(self, me.global_position)
	if on_a_map(here) == "":
		var c := car_of(me)
		_back = [here if c == null else FloatingOrigin.to_world_of(self, c.global_position), (c if c else me).global_rotation.y]
	var s: Dictionary = spots[id]
	s.asked = Time.get_ticks_msec()
	_t = 0.0
	for i in 1200:
		if up(id) or s.bad:
			break
		await get_tree().process_frame
	if up(id) and is_instance_valid(me):
		var at := _free_spot(s)
		await _move(me, at[0], at[1])
	else:
		_toast(tr("That map isn't there."))
	_busy = false

func back() -> void:
	var me := _me()
	if _busy or me == null or _back.is_empty():
		return
	_busy = true
	await _move(me, _back[0], _back[1])
	_back = []
	_busy = false

# The first starting place where nobody stands.
func _free_spot(s: Dictionary) -> Array:
	var all: Array = s.place.info.spawn
	var taken: Array[Vector3] = []
	for g: StringName in [&"vehicle", &"player"]:
		for n in get_tree().get_nodes_in_group(g):
			taken.append(FloatingOrigin.to_world_of(self, (n as Node3D).global_position))
	for e: Array in all:
		var w: Vector3 = s.at + Vector3(e[0], e[1], e[2])
		if not taken.any(func(t: Vector3) -> bool: return t.distance_to(w) < 4.5):
			return [w, float(e[3])]
	var r: Array = all.pick_random()
	return [s.at + Vector3(r[0], r[1] + 3.0, r[2]), float(r[3])]

# You, or the car you drive with its trailer and what lies in them.
func _move(me: Node3D, to: Vector3, yaw: float) -> void:
	_calm_until = Time.get_ticks_msec() + 15000
	var car := car_of(me)
	if car and (car.call("driver") != me or car.get("_remote") == true or not car is RigidBody3D):
		car.call("request_seat", me, -1)
		for i in 20:
			await get_tree().physics_frame
			if car_of(me) == null:
				break
		car = null
	var land := get_tree().get_first_node_in_group(&"alapok_terrain")
	if car == null:
		var firm := 0
		for n in 900:
			if not is_instance_valid(me):
				return
			var on := FloatingOrigin.to_local_of(self, to)
			me.call("teleport", on + Vector3.UP * 0.1, yaw)
			await get_tree().physics_frame
			on = FloatingOrigin.to_local_of(self, to)
			var hit := me.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(on + Vector3.UP * 1.6, on + Vector3.DOWN * 6.0, Layers.WORLD))
			var there: bool = land == null or not land.has_method("collision_settled_at") or bool(land.call("collision_settled_at", on, 4.0))
			firm = firm + 1 if there and not hit.is_empty() else 0
			if firm >= 6:
				me.call("teleport", (hit.position as Vector3) + Vector3.UP * 0.05, yaw)
				return
		return
	var body := car as RigidBody3D
	var goal := Transform3D(Basis(Vector3.UP, yaw), FloatingOrigin.to_local_of(self, to) + Vector3.UP * _stands(body))
	var all := _with(body)
	# On its own it stands up straight again. With a trailer it stays the way it is, or the two would come apart.
	var alone := not all.any(func(b: RigidBody3D) -> bool: return b != body and b.is_in_group(&"vehicle"))
	var by := goal * (body.global_transform if alone else Transform3D(Basis(Vector3.UP, body.global_rotation.y), body.global_position)).affine_inverse()
	# You first: the game puts away what's far from everybody.
	for o: Variant in body.get("occupants"):
		if is_instance_valid(o) and o is Node3D and (o as Node).get("remote") != true:
			(o as Node3D).global_position = by * (o as Node3D).global_position
	for b in all:
		b.global_transform = by * b.global_transform
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		b.reset_physics_interpolation()
		# Held by the game's own hand until the ground is there, like after loading.
		if "_load_hold" in b and "_load_vel" in b:
			b.set("_load_vel", [Vector3.ZERO, Vector3.ZERO])
			b.set("_load_asleep", false)
			b.set("_load_min", 0.3)
			b.set("_load_hold", 15.0)

# How high the car's middle is above the ground when it stands.
static func _stands(car: RigidBody3D) -> float:
	var low := 0.9
	var found := false
	for w in car.get_children():
		if w is VehicleWheel:
			var r: float = float(w.get("radius")) if "radius" in w else 0.35
			low = maxf(low, r - (w as Node3D).position.y + 0.05) if found else r - (w as Node3D).position.y + 0.05
			found = true
	return low + 0.12

func _with(car: RigidBody3D) -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = [car]
	var all := get_tree().get_nodes_in_group(&"vehicle")
	var i := 0
	while i < out.size():
		for v in all:
			var t: Variant = v.get("trailer")
			if v is RigidBody3D and not out.has(v) and is_instance_valid(t) and t is Node and is_same((t as Node).get("towed"), out[i]) and v.get("_remote") != true:
				out.append(v)
		i += 1
	for v: RigidBody3D in out.duplicate():
		var box: Variant = v.get("_body_box")
		if not box is AABB:
			continue
		var room := (box as AABB).grow(0.05)
		room.size.y += 1.6           # what's on the roof or on the deck
		var inv := v.global_transform.affine_inverse()
		for b in get_tree().current_scene.find_children("*", "RigidBody3D", true, false):
			if out.has(b) or b.freeze or not room.has_point(inv * (b as Node3D).global_position) or b.has_method("is_simulated_here") and not bool(b.call("is_simulated_here")):
				continue
			var e := b.get_node_or_null(^"NetEntity")
			if e and e.has_method("is_local_owner") and not bool(e.call("is_local_owner")):
				continue
			out.append(b)
	return out
