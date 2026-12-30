extends Node3D
# The locks of one car. A locked door doesn't open from outside and doesn't come off, for nobody, whether they have Glovebox
# or not: the player whose game moves the car simply keeps it shut. The keyhole outside only locks. From inside it always opens.
# Whoever wants in has to shoot the lock or climb through a broken window (climb.gd). Shared and saved with the car.

const CLICK := "res://assets/items/cars/_shared/loff02.ogg"
const CLANG := "res://assets/shared/sounds/collide06.ogg"
const SPARKS := "res://addons/tld_items/tld_sparks.gd"
const REACH := 1.9
const DOWN := 0.013          # how far the pin goes down
const LOW := 0.05            # a door open less than this counts as shut

var car: Node3D
var doors: Array = []
var vehicle: Node:           # what the player ends up aiming at
	get: return self
var locked := {}             # name of the door: true
var broken := {}             # name of the door: true, its lock was shot and never works again
var _own := {}               # door: whether it can be taken off at all
var _calm := 0.0             # seconds since it was going fast
var _was := Vector3.INF
var _fit := []               # per door: { door, pin, hole, pin_at, hole_at, out }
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
		_own[o] = o.removable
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
				ring = _round(0.0125, 0.0112, 0.004, chrome), core = _round(0.0088, 0.0086, 0.0052, _metal(Color(0.62, 0.63, 0.64), 0.35, 0.85)), slot = slot,
				gap = _round(0.0062, 0.0050, 0.0012, _metal(Color(0.01, 0.01, 0.01), 1.0, 0.0)) }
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
	# Which way is outside: away from the middle of the car, straight through the door. Doors at the back face backwards.
	var body: AABB = car.get("_body_box") if car.get("_body_box") is AABB else AABB()
	var at := o.base * o.handle
	var f := { door = o, out = Vector3(signf(at.x), 0, 0) }
	_fit.append(f)
	if tm == null:
		return
	var faces := tm.get_faces()
	var size := AABB(faces[0], Vector3.ZERO)
	for v in faces:
		size = size.expand(v)
	# Everything below looks along the door's x axis. A door that's thin the other way, like one that slides, is turned first.
	var turn := Basis()
	if size.size.z < size.size.x:
		turn = Basis(Vector3.UP, PI * 0.5)
		for i in faces.size():
			faces[i] = turn * faces[i]
		tm = TriangleMesh.new()
		if not tm.create_from_faces(faces):
			return
		size = Transform3D(turn, Vector3.ZERO) * size
	var h := turn * o.handle
	var through := (o.base.basis * turn.inverse() * Vector3.RIGHT).normalized()
	through.y = 0.0
	var mid := body.get_center()
	var out := signf(through.dot((at - mid) * Vector3(1, 0, 1)))
	if out == 0.0:
		out = 1.0
	f.out = (through * out).normalized()
	var hinge := -signf(h.z - size.get_center().z)      # towards the hinge, along the door
	if hinge == 0.0:
		hinge = 1.0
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
		hole.transform = Transform3D(turn.inverse(), Vector3.ZERO) * _facing(key)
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
		pin.transform = Transform3D(turn.inverse(), Vector3.ZERO) * _facing(spot)
		f.pin = pin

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
		if o.mounted and o.amount < 0.5 and (at - o.base * o.handle).dot(f.out) > -0.03:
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
	var n := str(_aim.f.door.name)
	if broken.has(n):
		return "The lock is broken"
	var which := "all doors" if _driver_door(_aim.f) and _fit.size() > 1 else "the door"
	if _aim.inside:
		return ("Unlock " if locked.has(n) else "Lock ") + which
	return "Locked. It only opens from inside" if locked.has(n) else "Lock %s (you can't unlock it from out here)" % which

func use_press(_by: Node) -> void:
	if _aim.is_empty():
		return
	var n := str(_aim.f.door.name)
	if broken.has(n) or not _aim.inside and locked.has(n):
		_noise(_aim.f.door, 0.8)
		return
	_turn(_aim.f, not locked.has(n))

func _turn(f: Dictionary, on: bool) -> void:
	_claim()
	for e: Dictionary in (_fit if _driver_door(f) else [f]):
		if on and not broken.has(str(e.door.name)):
			locked[str(e.door.name)] = true
		else:
			locked.erase(str(e.door.name))
	_noise(f.door, 1.25 if on else 1.45)

# A bullet that goes past the keyhole or the handle breaks that lock for good.
const NEAR := 0.22
func shot(from: Vector3, dir: Vector3, at: Vector3) -> bool:
	var best: Dictionary = {}
	var bd := NEAR
	var most := from.distance_to(at) + 0.35
	for f: Dictionary in _fit:
		var o: VehicleOpening = f.door
		if not o.mounted or broken.has(str(o.name)):
			continue
		var spots := [o.global_transform * o.handle]
		if f.has("hole"):
			spots.append((f.hole as Node3D).global_position)
		for p: Vector3 in spots:
			var along := (p - from).dot(dir)
			if along > 0.0 and along < most and p.distance_to(from + dir * along) < bd:
				bd = p.distance_to(from + dir * along)
				best = f
	if best.is_empty():
		return false
	_claim()
	broken[str(best.door.name)] = true
	locked.erase(str(best.door.name))
	_burst(best)
	return true

# The shot lock nearest to this line, for the hammer that fixes it.
func broken_on(from: Vector3, to: Vector3) -> Dictionary:
	var best := {}
	var bd := 0.13
	for f: Dictionary in _fit:
		var o: VehicleOpening = f.door
		if not o.mounted or not broken.has(str(o.name)):
			continue
		for p: Vector3 in ([(f.hole as Node3D).global_position] if f.has("hole") else []) + ([(f.pin as Node3D).global_position] if f.has("pin") else []) + [o.global_transform * o.handle]:
			var d := Geometry3D.get_closest_point_to_segment(p, from, to).distance_to(p)
			if d < bd:
				bd = d
				best = { lock = self, door = str(o.name), at = p }
	return best

func mend(door: String) -> void:
	if not broken.has(door):
		return
	_claim()
	broken.erase(door)
	for f: Dictionary in _fit:
		if str(f.door.name) == door:
			_noise(f.door, 1.3)

func _burst(f: Dictionary) -> void:
	var o: VehicleOpening = f.door
	var at: Vector3 = (f.hole as Node3D).global_position if f.has("hole") else o.global_transform * o.handle
	var out: Vector3 = (f.hole as Node3D).global_basis.y if f.has("hole") else car.global_basis * (f.out as Vector3)
	if ResourceLoader.exists(SPARKS):
		(load(SPARKS) as GDScript).call("burst", get_tree().current_scene, at + out * 0.01, out, 1.0)
	_noise(o, 0.45)
	_noise(o, 0.8, CLANG)

func _noise(at: Node3D, pitch: float, file := CLICK) -> void:
	if not ResourceLoader.exists(file):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load(file)
	p.max_distance = 15.0 if file == CLICK else 45.0
	p.pitch_scale = pitch
	at.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

func hand_target(_by: Node) -> Array:
	return [self, Vector3.ZERO]

# ---------- keeping them shut ----------

# Locked, it can't be taken off either. Only a crash still tears it off.
func _hold(dt: float) -> void:
	var now := FloatingOrigin.to_world_of(car, car.global_position)
	var fast := _was.is_finite() and now.distance_to(_was) > 3.0 * dt
	_was = now
	_calm = 0.0 if fast else _calm + dt
	for o: VehicleOpening in _own:
		if is_instance_valid(o):
			o.removable = _own[o] and not (_calm > 1.5 and o.mounted and locked.has(str(o.name)))

func _physics_process(dt: float) -> void:
	_hold(dt)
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
			get_node(^"/root/Core").call("toast", "Locked. It only opens from inside.")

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
	for f: Dictionary in _fit:
		var on: bool = broken.has(str(f.door.name))
		if f.has("hole") and on != bool(f.get("wreck", false)):
			f.wreck = on
			_wreck(f.hole, on)

# Shot out: the core is gone, there's a torn black hole and the ring hangs askew.
func _wreck(hole: Node3D, on: bool) -> void:
	(hole.get_node(^"Core") as Node3D).visible = not on
	var ring := hole.get_child(0) as Node3D
	ring.rotation = Vector3(0.35, 0.0, 0.25) if on else Vector3.ZERO
	var torn := hole.get_node_or_null(^"Torn")
	if on and torn == null:
		torn = Node3D.new()
		torn.name = "Torn"
		for i in 5:
			var a := TAU * i / 5.0 + 0.4
			_add(torn, _parts().gap, Vector3(cos(a), 0, sin(a)) * 0.006 * (1.0 + 0.5 * (i % 2)) + Vector3.UP * (0.0036 + 0.0002 * i))
		hole.add_child(torn)
	elif torn:
		(torn as Node3D).visible = on

# ---------- shared and saved ----------

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func save_data() -> Dictionary:
	return { locked = locked.keys(), broken = broken.keys() } if not locked.is_empty() or not broken.is_empty() else {}

func load_data(d: Dictionary) -> void:
	_take(d.get("locked", []), d.get("broken", []), true)

# The empty one in the middle is where the names of the key holders used to be.
func get_net_state() -> Array:
	return [locked.keys(), [], broken.keys()]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() < 2 or Time.get_ticks_msec() < _until:
		return
	_take(state[0], state[2] if state.size() > 2 else [], false)

func _take(l: Variant, b: Variant, quiet: bool) -> void:
	if not l is Array or not b is Array:
		return
	var had := broken
	broken = {}
	for n: Variant in (b as Array).slice(0, 12):
		broken[str(n)] = true
	locked.clear()
	for n: Variant in (l as Array).slice(0, 12):
		if not broken.has(str(n)):
			locked[str(n)] = true
	if not quiet:
		for f: Dictionary in _fit:
			if broken.has(str(f.door.name)) and not had.has(str(f.door.name)):
				_burst(f)
