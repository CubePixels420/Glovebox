extends Node3D
# One of these is on every car. It knows how high every wheel with an air bag should be, moves them there slowly, and shares and saves it.

const Bag := preload("bag.gd")
const DIR := "res://glovebox/mods/air-lift/"
const MOST := 0.5            # metres
const RATE := 0.20           # metres a second
const DEEP := 0.35           # how far it may be slammed at the most
const DROP := 1.6            # metres a second when it slams
const TILT := 20.0           # degrees of camber

var car: RigidBody3D
var bags: Array = []         # one for every wheel, also where there's none on
var want := PackedFloat32Array()
var camber := PackedFloat32Array()  # degrees for every wheel, below zero: the top leans in
var _tilt := PackedFloat32Array()   # how far they lean right now, on the way to that
var _wide := {}              # [which wheel is on, its left edge, its right edge]
var _drawn := {}
var _loose := {}             # things lying in the car that are free to slide: how long they've been still
var _shake := 0.0
var _slams := false          # on its way down in a slam
static var _slick: PhysicsMaterial
var _until := 0
var _pump: AudioStreamPlayer3D
var _hiss: AudioStreamPlayer3D
var _on := false
var _off := false            # being taken off, once the car is down
static var _sounds := {}

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	car = get_parent()
	for w: Node in (car.get("mounts") as Array).duplicate():
		if w is VehicleWheel and (w as VehicleWheel).radius > 0.15:
			var b := Bag.fit(car, w)
			b.set("gone", _gone)
			bags.append(b)
	want.resize(bags.size())
	camber.resize(bags.size())
	_tilt.resize(bags.size())

func has_any() -> bool:
	return bags.any(func(b: Node) -> bool: return b.mounted)

func has_all() -> bool:
	return not bags.is_empty() and bags.all(func(b: Node) -> bool: return b.mounted)

func _gone(b: Node) -> void:
	want[bags.find(b)] = 0.0

# ---------- which wheels ----------

# The choices on the remote: [name, wheels].
func groups() -> Array:
	var mid := 0.0
	for b: Node in bags:
		mid += b.wheel.mount.z / bags.size()
	var out := [["ALL", []], ["FRONT", []], ["BACK", []], ["LEFT", []], ["RIGHT", []]]
	var one := []
	var count := {}
	for i in bags.size():
		var b: Node = bags[i]
		if not b.mounted:
			continue
		var front: bool = b.wheel.mount.z < mid
		var left: bool = b.side < 0.0
		out[0][1].append(i)
		out[1 if front else 2][1].append(i)
		out[3 if left else 4][1].append(i)
		var n := ("FRONT " if front else "BACK ") + ("LEFT" if left else "RIGHT")
		count[n] = int(count.get(n, 0)) + 1
		one.append([n if count[n] == 1 else "%s %d" % [n, count[n]], [i]])
	out = out.filter(func(g: Array) -> bool: return not g[1].is_empty())
	return out + one if one.size() > 1 else [["ALL", one[0][1]]] if one.size() == 1 else []

func height(which: Array) -> float:
	var h := 0.0
	for i: int in which:
		h += want[i] / which.size()
	return h

func move(which: Array, by: float) -> void:
	_claim()
	# Coming up from slammed, all of them get level at 0 first.
	var deep := which.any(func(i: int) -> bool: return want[i] < 0.0)
	for i: int in which:
		if by > 0.0 and deep:
			want[i] = minf(want[i] + by, 0.0) if want[i] < 0.0 else want[i]
		else:
			want[i] = clampf(want[i] + by, minf(want[i], 0.0), MOST)

# All the way down: the bags let go and the body comes to just above the ground.
func slam(which: Array) -> void:
	_claim()
	var low: float = (car.get("_body_box") as AABB).position.y
	for i: int in which:
		var w: VehicleWheel = bags[i].wheel
		var ground: float = bags[i].own + _rise(i, camber[i]) - w.distance - w.radius
		want[i] = -clampf(low - ground - 0.02, 0.03, DEEP)

# The front or the back wheels lean by this many degrees.
func lean(front: bool, deg: float) -> void:
	_claim()
	for i in bags.size():
		if is_front(bags[i]) == front:
			var to := clampf(deg, -TILT, TILT)
			# Slammed already: it stays just above the ground.
			if want[i] < 0.0:
				want[i] = clampf(want[i] + _rise(i, to) - _rise(i, camber[i]), -DEEP, 0.0)
			camber[i] = to

# A leaning wheel stands on the edge of its tyre, and with spacers it swings up or down around the hub.
# This is how much higher its lowest point is then. The car sits that much lower.
func _rise(i: int, deg: float) -> float:
	var w: VehicleWheel = bags[i].wheel
	if deg == 0.0 or not w.mounted:
		return 0.0
	var key := [w.look_src, w.radius, w.get("_look")]
	if not _wide.has(i) or _wide[i][0] != key:
		var half := 0.1
		var mid := 0.0
		var look: Variant = w.get("_look")
		var list: Array = w.call("_own_geometry", w) if not is_instance_valid(look) else look.find_children("*", "MeshInstance3D", true, false)
		if not list.is_empty():
			var b: AABB = w.call("_bounds_in", w, w, list)
			if b.size.x > 0.05:
				half = b.size.x * 0.45
				mid = b.get_center().x
		_wide[i] = [key, mid - half, mid + half]
	var a := deg_to_rad(-deg * bags[i].side)
	var out: float = w.mount.x - bags[i].place.x
	return minf((out + _wide[i][1]) * sin(a), (out + _wide[i][2]) * sin(a)) + w.radius * (1.0 - cos(a))

func is_front(b: Node) -> bool:
	var mid := 0.0
	for q: Node in bags:
		mid += q.wheel.mount.z / bags.size()
	return b.wheel.mount.z < mid

# The game draws the wheels upright every frame, right before this.
func _process(_dt: float) -> void:
	for i in _tilt.size():
		if _tilt[i] == 0.0 and bags[i].sag == 0.0:
			continue
		var b: Node = bags[i]
		var w: VehicleWheel = b.wheel
		if _drawn.has(i) and w.transform.is_equal_approx(_drawn[i]):
			continue
		var turn := Basis(Vector3.BACK, deg_to_rad(-_tilt[i] * b.side))
		var hub := Vector3(b.place.x, w.position.y, w.position.z)
		w.transform = Transform3D(turn * w.basis, hub + turn * (w.position - hub) - Vector3(0, b.sag, 0))
		if is_instance_valid(w.hub):
			w.hub.transform = w.transform
		_drawn[i] = w.transform

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

# ---------- moving ----------

func _physics_process(dt: float) -> void:
	var goes := 0.0
	for i in bags.size():
		var b: Node = bags[i]
		var to: float = want[i] if b.mounted else 0.0
		if _tilt[i] != camber[i]:
			_tilt[i] = move_toward(_tilt[i], camber[i], 25.0 * dt)
			if car.sleeping and car.get("_remote") != true:
				car.sleeping = false
		if _tilt[i] != 0.0 or b.sag != 0.0:
			b.sink(move_toward(b.sag, _rise(i, _tilt[i]), 0.4 * dt))
		if absf(b.up - to) > 0.0005:
			_slams = _slams or to < 0.0 and to < b.up
			goes += to - b.up
			b.lift(move_toward(b.up, to, (DROP if to < 0.0 and to < b.up else RATE * 1.3) * dt))
	if goes != 0.0 and car.sleeping and car.get("_remote") != true:
		car.sleeping = false
	if goes != 0.0:
		_shake = 0.6
	var jolt := _slams and goes == 0.0
	_slams = _slams and not jolt
	if _shake > 0.0 or not _loose.is_empty():
		_cargo(dt, jolt)
	_noise(goes)
	if _off and goes == 0.0:
		_off = false
		_change(false)

# The game freezes what lies in a car to its spot, so nothing in there would notice the floor moving or tilting.
# While the lift works those things are let go. They slide, drop and tumble, and once they lie still the game holds them again.
func _cargo(dt: float, jolt := false) -> void:
	_shake -= dt
	if _slick == null:
		_slick = PhysicsMaterial.new()
		_slick.friction = 0.1
		_slick.bounce = 0.25
	var hold: Node = null
	for c in car.get_children():
		if c is VehicleCargo:
			hold = c
	if hold == null:
		return
	if _shake > 0.0:
		for b: Variant in (hold.get("riding") as Dictionary).keys():
			if is_instance_valid(b) and bool(hold.call("_ours", b)) and not (b as Node).has_meta(&"carried_by") and not (b as Node).has_meta(&"attached_to") and not (b as Node).has_meta(&"never_parked"):
				hold.call("_unpark", b)
				(b as Node).set_meta(&"never_parked", true)
				(b as Node).set_meta(&"lift_rubber", (b as RigidBody3D).physics_material_override)
				(b as RigidBody3D).physics_material_override = _slick
				_loose[b] = 0.0
	for b: Variant in _loose.keys():
		if not is_instance_valid(b):
			_loose.erase(b)
			continue
		var body := b as RigidBody3D
		if jolt:
			body.linear_velocity += car.global_basis * Vector3(randf_range(-0.7, 0.7), randf_range(1.2, 2.0), randf_range(-0.7, 0.7))
			body.angular_velocity += Vector3(randf_range(-4, 4), randf_range(-3, 3), randf_range(-4, 4))
		var still := _shake <= 0.0 and (body.linear_velocity - car.linear_velocity).length() < 0.12 and body.angular_velocity.length() < 0.6
		_loose[b] = float(_loose[b]) + dt if still else 0.0
		if float(_loose[b]) > 0.6 or not car.get("_body_box").grow(0.5).has_point(car.to_local(body.global_position)):
			_settled(body)
			_loose.erase(b)

func _exit_tree() -> void:
	for b: Variant in _loose:
		if is_instance_valid(b):
			_settled(b)

static func _settled(b: RigidBody3D) -> void:
	b.remove_meta(&"never_parked")
	if b.has_meta(&"lift_rubber"):
		b.physics_material_override = b.get_meta(&"lift_rubber")
		b.remove_meta(&"lift_rubber")

func _noise(goes: float) -> void:
	if goes == 0.0 and not _on:
		return
	_on = goes != 0.0
	if _pump == null:
		_pump = _player("pump.wav")
		_hiss = _player("hiss.wav")
	for p: Array in [[_pump, goes > 0.001], [_hiss, goes < -0.001]]:
		if p[1] and not p[0].playing:
			p[0].play()
		elif not p[1] and p[0].playing:
			p[0].stop()

func _player(file: String) -> AudioStreamPlayer3D:
	if not _sounds.has(file):
		var s := AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes(DIR + file))
		if s:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_end = int(s.get_length() * s.mix_rate)
		_sounds[file] = s
	var p := AudioStreamPlayer3D.new()
	p.stream = _sounds[file]
	p.max_distance = 40.0
	p.unit_size = 5.0
	p.volume_db = -6.0
	add_child(p)
	return p

# ---------- putting it on without tools ----------

# Whoever the car belongs to makes the change, and the game tells everyone.
func put(on: bool) -> void:
	if car.get("_remote") == true:
		_put.rpc_id(int(car.call("_owner_id")) if car.has_method("_owner_id") else 1, on)
	else:
		_put(on)

@rpc("any_peer", "call_remote", "reliable")
func _put(on: bool) -> void:
	if car.get("_remote") == true:
		return
	_off = false
	if on:
		_change(true)
	else:
		_claim()
		want.fill(0.0)
		_off = true

func _change(on: bool) -> void:
	var list: Array = car.get("mounts")
	for b: Node in bags:
		if b.mounted != on:
			car.call("_change_mount", list.find(b), on, Color.WHITE, str(Bag.data().source))

# ---------- shared and saved ----------

func save_data() -> Dictionary:
	var leans := Array(camber).any(func(c: float) -> bool: return c != 0.0)
	return { want = Array(want).map(func(h: float) -> float: return snappedf(h, 0.001)), camber = Array(camber) } if has_any() or leans else {}

func load_data(d: Dictionary) -> void:
	var l: Variant = d.get("want", [])
	if l is Array:
		var c: Variant = d.get("camber", [])
		_take(l + (c if c is Array and l.size() == want.size() else []))
		for i in bags.size():
			if bags[i].mounted:
				bags[i].lift(want[i])

func get_net_state() -> Array:
	return Array(want).map(func(h: float) -> float: return snappedf(h, 0.005)) + Array(camber).map(func(c: float) -> float: return snappedf(c, 0.5))

func apply_net_state(state: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() >= _until:
		_take(state)

func _take(l: Array) -> void:
	for i in mini(l.size(), want.size()):
		if l[i] is float or l[i] is int:
			want[i] = clampf(float(l[i]), -DEEP, MOST)
	var n := want.size()
	for i in mini(l.size() - n, n):
		if l[n + i] is float or l[n + i] is int:
			camber[i] = clampf(float(l[n + i]), -TILT, TILT)
