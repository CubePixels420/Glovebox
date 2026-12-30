extends Node3D
# The flat tires of one car. The wheel runs on a smaller radius, so the car sinks at that corner and the tire sits in the ground
# the way a flat one does. The game of whoever moves the car does the dragging. Shared with the others and saved with the car.

const LOW := 0.78            # how much of its radius is left
const DRAG := 0.06           # what it holds back, of the weight on it
const GRIP := 0.45           # sideways grip that's left
const DIR := "res://glovebox/mods/flat-tires/"

var car: Node3D
var flat := {}               # number of the wheel: true
var _is := {}                # number of the wheel: [radius it had, radius it got, side grip it had]
var _until := 0
var _flap: AudioStreamPlayer3D
var _turned := 0.0

static var _sounds := {}

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	process_physics_priority = -60       # before the car looks at its wheels

func _wheel(i: int) -> VehicleWheel:
	var l: Array = car.get("wheels")
	return l[i] as VehicleWheel if i >= 0 and i < l.size() and is_instance_valid(l[i]) else null

func _good(i: int) -> bool:
	var w := _wheel(i)
	return w != null and w.mounted and not w.has_meta(&"no_tyre")

func pop(i: int) -> bool:
	if flat.has(i) or not _good(i):
		return false
	_claim()
	flat[i] = true
	_bang(i)
	return true

func _bang(i: int) -> void:
	var w := _wheel(i)
	if w == null or sound("pop.wav", false) == null:
		return
	var a := _speaker(sound("pop.wav", false), 9.0)
	w.add_child(a)
	a.pitch_scale = randf_range(0.92, 1.08)
	a.finished.connect(a.queue_free)
	a.play()

static func _speaker(s: AudioStream, size: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = s
	a.unit_size = size
	a.max_distance = 160.0
	if AudioServer.get_bus_index(&"Effects") >= 0:
		a.bus = &"Effects"
	return a

static func sound(file: String, _loop: bool) -> AudioStreamWAV:
	if not _sounds.has(file):
		_sounds[file] = AudioStreamWAV.load_from_file(DIR + file) if FileAccess.file_exists(DIR + file) else null
	return _sounds[file]

func _here() -> bool:
	return not car.has_method("is_simulated_here") or bool(car.call("is_simulated_here"))

func _physics_process(_dt: float) -> void:
	if flat.is_empty() and _is.is_empty():
		return
	# Another wheel or tire on it: as good as new.
	for i: int in flat.keys():
		if not _good(i) and _wheel(i) != null and _here():
			_claim()
			flat.erase(i)
	for i: int in _is.keys():
		if not flat.has(i):
			var w := _wheel(i)
			if w:
				if is_equal_approx(w.radius, _is[i][1]):
					w.radius = _is[i][0]
				w.set_meta(&"side_k", _is[i][2])
			_is.erase(i)
	var weight: float = float(car.get("mass")) * 9.8 / maxf((car.get("wheels") as Array).size(), 1.0)
	var body := car as RigidBody3D
	for i: int in flat:
		var w := _wheel(i)
		if w == null or not w.mounted:
			continue
		if not _is.has(i):
			if not w.has_meta(&"own_radius"):
				w.set_meta(&"own_radius", w.radius)      # the game notes it the first time a wheel comes off, and that must not be a flat one
			_is[i] = [w.radius, w.radius * LOW, float(w.get_meta(&"side_k", 1.0))]
		elif not is_equal_approx(w.radius, _is[i][1]):
			_is[i][0] = w.radius      # the wheels mod gave it another size
			_is[i][1] = w.radius * LOW
		w.radius = _is[i][1]
		w.set_meta(&"side_k", float(_is[i][2]) * GRIP)
		if w.contact and _here() and not body.freeze:
			var at := w.global_position - body.global_position
			var v := body.linear_velocity + body.angular_velocity.cross(at - body.global_basis * body.center_of_mass)
			v -= car.global_basis.y * v.dot(car.global_basis.y)
			if v.length() > 0.3:
				body.apply_force(-v.normalized() * weight * DRAG * clampf(v.length() / 3.0, 0.0, 1.0), at)

# Somebody new in the game hears about it right away, not only when the game gets round to it.
var _many := 1
var _tell := []
func _greet(dt: float) -> void:
	var net := get_node_or_null(^"/root/Net")
	if net == null or not bool(net.call("is_online")):
		_many = 1
		return
	var n: int = (net.get("players") as Dictionary).size()
	if n > _many:
		_tell = [2.0, 6.0, 14.0]
	_many = n
	for i in _tell.size():
		_tell[i] -= dt
	if not _tell.is_empty() and _tell[0] <= 0.0:
		_tell.pop_front()
		for c in get_children():
			if "_last_sent" in c:
				c.set("_last_sent", [])

# It slaps the road once every turn.
func _process(dt: float) -> void:
	_greet(dt)
	if flat.is_empty():
		return
	var fast := 0.0
	var at: VehicleWheel = null
	for i: int in flat:
		var w := _wheel(i)
		if w and w.mounted and w.contact and absf(w.speed) > fast:
			fast = absf(w.speed)
			at = w
	if at == null or fast < 0.8:
		return
	_turned += fast / maxf(at.radius, 0.1) * dt
	if _turned < TAU:
		return
	_turned = fmod(_turned, TAU)
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(at.global_position) > 60.0 or sound("slap.wav", false) == null:
		return
	if not is_instance_valid(_flap):
		_flap = _speaker(sound("slap.wav", false), 4.0)
		_flap.max_polyphony = 3
		add_child(_flap)
	_flap.global_position = at.global_position
	_flap.volume_db = lerpf(-14.0, -3.0, clampf(fast / 14.0, 0.0, 1.0))
	_flap.pitch_scale = randf_range(0.9, 1.1)
	_flap.play()

# ---------- shared and saved ----------

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func save_data() -> Dictionary:
	return { flat = flat.keys() } if not flat.is_empty() else {}

func load_data(d: Dictionary) -> void:
	_take(d.get("flat", []), true)

func get_net_state() -> Array:
	return [flat.keys()]

var _heard := false
func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() < 1:
		return
	var first := not _heard
	_heard = true
	if Time.get_ticks_msec() < _until:
		# Shot one before knowing about the others: those stay flat too.
		if first and state[0] is Array:
			_take((state[0] as Array) + flat.keys(), true)
		return
	_take(state[0], first)

func _take(l: Variant, quiet: bool) -> void:
	if not l is Array:
		return
	var now := {}
	for i: Variant in l:
		if (i is int or i is float) and int(i) >= 0 and int(i) < 40:
			now[int(i)] = true
	if not quiet:
		for i: int in now:
			if not flat.has(i):
				_bang(i)
	flat = now
