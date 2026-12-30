extends Node3D
# The locks of one car. A locked door doesn't open from outside, for nobody, whether they have Glovebox or not: the player whose
# game moves the car simply keeps it shut. From inside it always opens. Shared with the other players and saved with the car.

const CLICK := "res://assets/items/cars/_shared/loff02.ogg"
const REACH := 1.9
const DOWN := 0.013          # how far the pin goes down
const LOW := 0.05            # a door open less than this counts as shut

var car: Node3D
var doors: Array = []
var vehicle: Node:           # what the player ends up aiming at
	get: return self
var locked := {}             # name of the door: true
var keys: Array = []         # names of the players who have the key
var _fit := []               # per door: { door, pin, hole, pin_at, hole_at, side }
var _aim := {}
var _until := 0
var _rattle := 0
var _shown := {}
var _t := 0.0

static var _mesh := {}

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	process_physics_priority = -60       # before the car moves its doors
	for o: VehicleOpening in doors:
		_place(o)

# ---------- the model, one for all cars ----------

static func _metal(c: Color, rough: float, shine: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = shine
	return m

static func _round(r0: float, r1: float, h: float, m: Material) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r1
	c.bottom_radius = r0
	c.height = h
	c.radial_segments = 20
	c.rings = 1
	c.material = m
	return c

static func _parts() -> Dictionary:
	if _mesh.is_empty():
		var chrome := _metal(Color(0.78, 0.79, 0.8), 0.22, 0.9)
		var black := _metal(Color(0.045, 0.045, 0.05), 0.45, 0.0)
		var ball := SphereMesh.new()
		ball.radius = 0.0078
		ball.height = 0.0085
		ball.radial_segments = 16
		ball.rings = 8
		ball.material = black
		var slot := BoxMesh.new()
		slot.size = Vector3(0.0022, 0.0012, 0.0095)
		slot.material = black
		_mesh = { collar = _round(0.0085, 0.0072, 0.004, chrome), stem = _round(0.0036, 0.0036, 0.022, chrome), neck = _round(0.0040, 0.0078, 0.006, black), ball = ball,
				ring = _round(0.0125, 0.0112, 0.004, chrome), core = _round(0.0088, 0.0086, 0.0052, _metal(Color(0.62, 0.63, 0.64), 0.35, 0.85)), slot = slot }
	return _mesh

static func _add(to: Node3D, m: Mesh, at := Vector3.ZERO) -> void:
	var i := MeshInstance3D.new()
	i.mesh = m
	i.position = at
	i.visibility_range_end = 25.0
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	to.add_child(i)

# ---------- finding the place ----------

# Everything is worked out from the door's own shape: where its handle is, how thick it is there and how high the ledge is.
func _place(o: VehicleOpening) -> void:
	var tm := o.call("_own_triangles") as TriangleMesh
	if tm == null:
		return
	var h := o.handle
	var side := signf((o.base * h).x)         # which side of the car
	var out := signf((o.base.basis.inverse() * Vector3(side, 0, 0)).x)      # and which way that is for the door, some are built turned round
	var size := AABB()
	var first := true
	for b: Array in o._boxes:
		var a: AABB = (b[1] as Transform3D) * AABB((b[0] as Vector3) * -0.5, b[0])
		size = a if first else size.merge(a)
		first = false
	var hinge := -signf(h.z - size.get_center().z)      # towards the hinge, along the door
	var f := { door = o, side = side }
	var p := _parts()
	# Outside: the keyhole.
	var key := _under_window(tm, h, out, out, hinge, [0.055, 0.07, 0.085, 0.10, 0.12, 0.15, 0.18])
	if not key.is_empty():
		var hole := Node3D.new()
		hole.name = "GloveboxKeyhole"
		_add(hole, p.ring, Vector3(0, 0.0012, 0))
		var core := Node3D.new()
		core.name = "Core"
		_add(core, p.core, Vector3(0, 0.0014, 0))
		_add(core, p.slot, Vector3(0, 0.0036, 0))
		hole.add_child(core)
		o.add_child(hole)
		hole.transform = _facing(key)
		f.hole = hole
	# Inside: a knob on the panel under the window, towards the back edge of the door.
	var spot := _under_window(tm, h, out, -out, hinge, [0.04, 0.055, 0.07, 0.09, 0.12, 0.15])
	if not spot.is_empty():
		var pin := Node3D.new()
		pin.name = "GloveboxPin"
		_add(pin, p.collar, Vector3(0, 0.0015, 0))
		var stem := Node3D.new()
		stem.name = "Stem"
		_add(stem, p.stem, Vector3(0, 0.008, 0))
		_add(stem, p.neck, Vector3(0, 0.0205, 0))
		_add(stem, p.ball, Vector3(0, 0.024, 0))
		pin.add_child(stem)
		o.add_child(pin)
		pin.transform = _facing(spot)
		f.pin = pin
	_fit.append(f)

static func _facing(spot: Array) -> Transform3D:
	var n: Vector3 = spot[1]
	var z := (Vector3.UP - n * n.y).normalized()
	return Transform3D(Basis(n.cross(z).normalized(), n, z).orthonormalized(), spot[0])

# Where the window ends. Glass is smooth from top to bottom; below it the metal bulges out, on every car.
static func _sill(tm: TriangleMesh, h: Vector3, out: float, z: float) -> float:
	var row: Array[float] = []
	for i in 78:
		row.append(_depth(tm, h, out, h.y + 0.42 - i * 0.01, z))
	var most := 0.0
	for i in range(3, row.size()):
		if row[i] != INF and row[i - 3] != INF:
			most = maxf(most, minf(row[i] - row[i - 3], 0.045))
	for i in range(3, row.size()):
		if most > 0.012 and row[i] != INF and row[i - 3] != INF and row[i] - row[i - 3] >= most * 0.7:
			return h.y + 0.42 - (i - 1) * 0.01
	return h.y + 0.05

# A lock goes a little under the window, where it's flat: not on the handle, not on an armrest. Gives [place, which way it faces].
static func _under_window(tm: TriangleMesh, h: Vector3, out: float, to_me: float, hinge: float, under: Array[float]) -> Array:
	var plain := []
	for along: float in [0.07, 0.10, 0.045, 0.14, 0.18, 0.23, 0.29]:
		var z := h.z + hinge * along
		var sill := _sill(tm, h, out, z)
		for d: float in under:
			var got := _flat(tm, h, to_me, sill - d, z)
			if not got.is_empty():
				return got
			if plain.is_empty():
				var hit := _look(tm, h, to_me, sill - d, z)
				if not hit.is_empty() and absf((hit.normal as Vector3).x) > 0.6:
					plain = [hit.position, (hit.normal as Vector3) * signf((hit.normal as Vector3).x * to_me)]
	return plain

static func _look(tm: TriangleMesh, h: Vector3, to_me: float, y: float, z: float) -> Dictionary:
	return tm.intersect_ray(Vector3(h.x + to_me * 0.75, y, z), Vector3(-to_me, 0, 0))

static func _depth(tm: TriangleMesh, h: Vector3, to_me: float, y: float, z: float) -> float:
	var hit := _look(tm, h, to_me, y, z)
	return ((hit.position as Vector3).x - h.x) * to_me if not hit.is_empty() else INF

static func _flat(tm: TriangleMesh, h: Vector3, to_me: float, y: float, z: float) -> Array:
	var mid := _look(tm, h, to_me, y, z)
	if mid.is_empty():
		return []
	var n: Vector3 = mid.normal
	n *= signf(n.x * to_me)
	if n.x * to_me < 0.8:
		return []
	var at: Vector3 = mid.position
	for a in 8:
		var o := Vector2.from_angle(a * TAU / 8.0) * 0.0145
		var d := _look(tm, h, to_me, y + o.x, z + o.y)
		if d.is_empty() or absf(((d.position as Vector3) - at).dot(n)) > 0.0018:
			return []
	return [at, n]

# ---------- who may ----------

func _id() -> String:
	var net := get_node_or_null(^"/root/Net")
	if net and net.call("is_online"):
		var mine: Dictionary = (net.get("players") as Dictionary).get(multiplayer.get_unique_id(), {})
		return str(mine.get("name", "me"))
	return "me"

# The key is with whoever locked it. Should none of them be around, the host has a spare one, so no car is ever lost.
func _have_key() -> bool:
	if keys.is_empty() or _id() in keys or "me" in keys and _host():
		return true
	var net := get_node_or_null(^"/root/Net")
	if net == null or not net.call("is_online"):
		return true
	for p: Dictionary in (net.get("players") as Dictionary).values():
		if str(p.get("name", "")) in keys:
			return false
	return _host()

func _host() -> bool:
	var net := get_node_or_null(^"/root/Net")
	return net == null or not net.call("is_online") or bool(net.call("is_server"))

func _driver_door(f: Dictionary) -> bool:
	var seats: Array = car.get("seats")
	if seats.is_empty():
		return false
	var at: Vector3 = (seats[0] as Node3D).position
	var best: Dictionary = {}
	var bd := INF
	for e: Dictionary in _fit:
		var o: VehicleOpening = e.door
		var d := (o.base * o.handle).distance_to(at)
		if d < bd:
			bd = d
			best = e
	return is_same(best, f)

func _inside(eye: Vector3) -> bool:
	var at := car.to_local(eye)
	for f: Dictionary in _fit:
		var o: VehicleOpening = f.door
		if o.mounted and o.amount < 0.5 and (at.x - (o.base * o.handle).x) * float(f.side) > -0.03:
			return false
	return true

# ---------- using them ----------

func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	_aim = {}
	if not is_inside_tree():
		return INF
	var best := INF
	var inside := _inside(from)
	for f: Dictionary in _fit:
		if not (f.door as VehicleOpening).mounted:
			continue
		var n: Node3D = f.get("pin" if inside else "hole")
		if n == null:
			continue
		var at := n.global_position
		if inside:
			at += n.global_basis.y * 0.015
		var along := (at - from).dot(dir)
		if along < 0.05 or along > minf(most + 0.35, REACH):
			continue
		if at.distance_to(from + dir * along) < (0.034 if inside else 0.03) and along < best:
			best = along
			_aim = { f = f, inside = inside }
			global_position = at
	return best

func can_interact(_by: Node) -> bool:
	return not _aim.is_empty()

func get_interact_text() -> String:
	if _aim.is_empty():
		return ""
	var on: bool = locked.has(str(_aim.f.door.name))
	if not _aim.inside and on and not _have_key():
		return "Locked. You don't have the key"
	return ("Unlock " if on else "Lock ") + ("all doors" if _driver_door(_aim.f) and _fit.size() > 1 else "the door")

func use_press(_by: Node) -> void:
	if _aim.is_empty():
		return
	var on: bool = locked.has(str(_aim.f.door.name))
	if not _aim.inside and on and not _have_key():
		_noise(_aim.f.door, 0.8)
		return
	_turn(_aim.f, not on)

func _turn(f: Dictionary, on: bool) -> void:
	_claim()
	for e: Dictionary in (_fit if _driver_door(f) else [f]):
		if on:
			locked[str(e.door.name)] = true
		else:
			locked.erase(str(e.door.name))
	if on and not _id() in keys:
		keys.append(_id())
	elif locked.is_empty():
		keys.clear()
	_noise(f.door, 1.25 if on else 1.45)

func _noise(at: Node3D, pitch: float) -> void:
	if not ResourceLoader.exists(CLICK):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load(CLICK)
	p.max_distance = 15.0
	p.pitch_scale = pitch
	at.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

func hand_target(_by: Node) -> Array:
	return [self, Vector3.ZERO]

# ---------- keeping them shut ----------

func _physics_process(_dt: float) -> void:
	if locked.is_empty():
		return
	for f: Dictionary in _fit:
		var o: VehicleOpening = f.door
		if o.target <= 0.0 or not locked.has(str(o.name)) or not o.mounted:
			continue
		# Somebody pulls at it. From the inside that opens the lock as well.
		var use: Variant = car.get("_using")
		var by: Variant = (use as Dictionary).get("by") if use is Dictionary else null
		var mine: bool = is_instance_valid(by) and by is Node3D and by.get("remote") != true and str((use as Dictionary).get("kind", "")) == "opening" and (car.get("openings") as Array).find(o) == int((use as Dictionary).get("index", -1))
		if mine and (int(car.call("seat_of", by)) >= 0 or by.has_method("eye_position_physics") and _inside(by.call("eye_position_physics"))):
			_claim()
			locked.erase(str(o.name))
			if locked.is_empty():
				keys.clear()
			_noise(o, 1.45)
			continue
		# A door that already stood open when it was locked can still be moved. Shut, it stays shut.
		if o.amount > LOW * 2.0 and not mine:
			continue
		o.target = 0.0
		o.amount = 0.0
		o.follow = false
		o.pose()
		if mine and Time.get_ticks_msec() > _rattle:
			_rattle = Time.get_ticks_msec() + 700
			_noise(o, 0.7)
			get_node(^"/root/Core").call("toast", "Locked. Use the keyhole by the handle." if _have_key() else "Locked.")

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.4
		for f: Dictionary in _fit:
			for k: String in ["pin", "hole"]:
				if f.has(k):
					(f[k] as Node3D).visible = (f.door as VehicleOpening).mounted
	for f: Dictionary in _fit:
		var n := str(f.door.name)
		var want := 1.0 if locked.has(n) else 0.0
		var now: float = _shown.get(n, -1.0)
		if now == want:
			continue
		now = want if now < 0.0 else move_toward(now, want, dt * 9.0)
		_shown[n] = now
		if f.has("pin"):
			(f.pin.get_node(^"Stem") as Node3D).position.y = -DOWN * now
		if f.has("hole"):
			(f.hole.get_node(^"Core") as Node3D).rotation.y = -now * PI * 0.5

# ---------- shared and saved ----------

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func save_data() -> Dictionary:
	return { locked = locked.keys(), keys = keys.duplicate() } if not locked.is_empty() else {}

func load_data(d: Dictionary) -> void:
	_take(d.get("locked", []), d.get("keys", []))

func get_net_state() -> Array:
	return [locked.keys(), keys.duplicate()]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() < 2 or Time.get_ticks_msec() < _until:
		return
	_take(state[0], state[1])

func _take(l: Variant, k: Variant) -> void:
	if not l is Array or not k is Array:
		return
	locked.clear()
	for n: Variant in (l as Array).slice(0, 12):
		locked[str(n)] = true
	keys = (k as Array).slice(0, 16).map(func(n: Variant) -> String: return str(n))
