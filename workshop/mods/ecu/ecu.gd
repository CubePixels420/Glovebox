extends Node
# What the ECU does to one car. It only works while one is bolted in. What's set is written in the ECU, so it goes with it into another car,
# it's saved, and everybody hears and sees it.
# Whoever drives works out the gears and the revs, so those only count on his machine.

const Box := preload("box.gd")
const Fire := preload("fire.gd")
const Place := preload("place.gd")
const DIR := "res://glovebox/mods/ecu/"
const STOCK := { "kind": 0, "gap": 0.16, "mess": 0.5, "long": 0.8, "from": 2800.0, "loud": 1.0, "fire": 1.0, "tone": 1.0, "off_gas": true, "shifts": false, "red": false,
	"pitch": 1.0, "volume": 1.0, "gears": 0, "own": false, "ups": [], "down": 0.0, "calm": false,
	"limit": 0.0, "hard": false, "idle": 0.0, "launch": 0.0, "speed": 0.0, "power": 1.0, "brake": 1.0, "turn": 0.0, "quick": 1.0, "far": false, "counter": 0.0, "loose": 0.0 }
const LOW := { "gap": 0.03, "mess": 0.0, "long": 0.1, "from": 1000.0, "loud": 0.1, "fire": 0.0, "tone": 0.5, "pitch": 0.5, "volume": 0.1, "down": 0.0, "limit": 0.0, "idle": 0.0, "launch": 0.0, "speed": 0.0, "power": 0.3, "brake": 0.0, "turn": 0.0, "quick": 0.2, "counter": 0.0, "loose": 0.0 }
const HIGH := { "gap": 1.5, "mess": 1.0, "long": 5.0, "from": 9000.0, "loud": 3.0, "fire": 2.5, "tone": 2.0, "pitch": 2.0, "volume": 3.0, "down": 9000.0, "limit": 12000.0, "idle": 2500.0, "launch": 9000.0, "speed": 400.0, "power": 1.5, "brake": 3.0, "turn": 65.0, "quick": 4.0, "counter": 1.5, "loose": 1.0 }
# The kinds of backfire: [name, sound, how long you have between two, how uneven, how loud, how big the fire, how long it burns]
const KINDS := [["Off", "", 0.16, 0.5, 0.0, 0.0, 0.0], ["Pops", "pop", 0.16, 0.5, -3.0, 0.8, 0.08], ["Crackle", "crackle", 0.055, 0.9, -7.0, 0.42, 0.045],
	["Bangs", "bang", 0.45, 0.35, 1.0, 1.35, 0.12], ["Burble", "burble", 0.10, 0.6, -5.0, 0.0, 0.05], ["Machine gun", "pop", 0.085, 0.0, -3.0, 0.7, 0.06]]
const SHIFT_TAKES := 0.45

static var _sounds := {}

var car: Node3D
var mount: VehicleMount      # where the ECU goes in this car
var tune := STOCK.duplicate(true)      # what counts right now: nothing without an ECU
var kept := STOCK.duplicate(true)      # what's in the ECU
var _in := false
var fires := 0               # how many so far
var _box: RefCounted
var _hold := 0.0
var _box_gas := 0.0
var _gas := 0.0
var _was_gear := 0
var _left := 0.0             # how long it still goes on
var _whole := 1.0
var _next := 0.0
var _fire: Node3D
var _players: Array[AudioStreamPlayer3D] = []
var _turn := 0
var _marks := {}
var _until := 0
var _quiet := true

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")
	process_physics_priority = -20      # before the car decides about its gears
	process_priority = 50               # after the game has set the sound

func is_stock() -> bool:
	return tune.hash() == STOCK.hash()

# ---------- settings ----------

func choose(key: String, v: Variant) -> void:
	var d := kept.duplicate(true)
	d[key] = v
	if key == "kind" and int(v) > 0:
		d.gap = KINDS[int(v)][2]
		d.mess = KINDS[int(v)][3]
	if key == "own" and bool(v) and (d.ups as Array).is_empty():
		for i in maxi(ratios().size() - 1, 0):
			d.ups.append(roundf(top() * 0.88 / 50.0) * 50.0)
	set_all(d)

func set_up(gear: int, revs: float) -> void:
	var d := kept.duplicate(true)
	while (d.ups as Array).size() < gear:
		d.ups.append(roundf(top() * 0.88 / 50.0) * 50.0)
	d.ups[gear - 1] = revs
	set_all(d)

func set_all(d: Dictionary) -> void:
	_until = Time.get_ticks_msec() + 1500
	for k in get_children():
		if k.has_method("take_control"):
			k.call("take_control")
	take(d)

# Comes from a save or from another player too, so nothing in it is taken for granted.
func take(d: Variant) -> void:
	if not d is Dictionary:
		return
	var n := STOCK.duplicate(true)
	for k: String in n:
		var v: Variant = (d as Dictionary).get(k)
		if n[k] is bool:
			if v is bool:
				n[k] = v
		elif n[k] is Array:
			if v is Array:
				for r: Variant in (v as Array).slice(0, 12):
					n[k].append(clampf(float(r), 500.0, 12000.0) if (r is float or r is int) and is_finite(float(r)) else 5000.0)
		elif (v is float or v is int) and is_finite(float(v)):
			if k == "kind":
				n[k] = clampi(int(v), 0, KINDS.size() - 1)
			elif k == "gears":
				n[k] = clampi(int(v), 0, 12)
			else:
				n[k] = clampf(float(v), LOW[k], HIGH[k])
	kept = n
	_count()

# Called by the place when an ECU is put in or comes out of a save.
func fitted(d: Dictionary) -> void:
	if Time.get_ticks_msec() >= _until:
		take(d)

func _count() -> void:
	_in = mount != null and mount.mounted
	if not _in:
		kept = STOCK.duplicate(true)
	tune = kept
	_quiet = is_stock()
	_fit_box()
	_steer()
	if _in:
		var d := {}
		for k: String in kept:
			if kept[k] != STOCK[k]:
				d[k] = kept[k]
		if Place.tune_of(mount.look_src).hash() != JSON.parse_string(JSON.stringify(d)).hash():
			mount.look_src = Place.src_of(d)      # so it comes off with what's in it

func save_data() -> Dictionary:
	return kept.duplicate(true) if _in else {}

func load_data(d: Dictionary) -> void:
	if not d.is_empty():
		take(d)

func get_net_state() -> Array:
	return [kept] if _in else []

func apply_net_state(state: Array, _age := 0.0) -> void:
	if _in and state.size() == 1 and state[0] is Dictionary and Time.get_ticks_msec() >= _until and (state[0] as Dictionary).hash() != kept.hash():
		take(state[0])

# ---------- what the car has ----------

func info(key: String, otherwise: float) -> float:
	var w: Variant = car.get("works")
	var e: Variant = (w as Object).get("engine_info") if w is Object and is_instance_valid(w) else null
	return float((e as Dictionary).get(key, otherwise)) if e is Dictionary else otherwise

func red() -> float:
	return info("max_rpm", 5500.0)

func top() -> float:
	return float(tune.limit) if float(tune.limit) > 0.0 else red()

func ratios() -> Array:
	var w: Variant = car.get("works")
	return (w as Object).call("forward_ratios") if w is Object and is_instance_valid(w) and w.has_method("forward_ratios") else []

func gears() -> int:
	var n := ratios().size()
	return mini(int(tune.gears), n) if int(tune.gears) > 0 else n

func revs() -> float:
	return float(car.get("rpm")) if car.get("rpm") != null else 0.0

func has_gearbox() -> bool:
	return ratios().size() > 1 and "_gear_hold" in car and car.has_method("_gearing") and car.has_method("_up_at")

func _needs_box() -> bool:
	return float(tune.limit) + float(tune.idle) + float(tune.launch) + float(tune.speed) > 0.0 or bool(tune.hard) or float(tune.power) != 1.0 or float(tune.brake) != 1.0

func _fit_box() -> void:
	if _box == null and _needs_box() and car.get("driveline") != null:
		_box = Box.new()
		_box.set("ecu", self)
	if _box and car.get("driveline") != _box and _needs_box():
		car.set("driveline", _box)

# ---------- steering ----------

var _own := {}               # what the car itself has: key -> [as we left it, its own]

# How far the front wheels turn, in degrees, without an ECU.
func own_turn() -> float:
	return rad_to_deg(float((_own["max_steer"] as Array)[1] if _own.has("max_steer") else car.get("max_steer"))) if "max_steer" in car else 0.0

# On everybody's machine, because the steering wheel you see is worked out from it too.
func _steer() -> void:
	if _quiet and _own.is_empty() or not "max_steer" in car:
		return
	for k: String in ["max_steer", "steer_fade_speed"]:
		var now := float(car.get(k))
		var mine: float = (_own[k] as Array)[1] if _own.has(k) and is_equal_approx(now, (_own[k] as Array)[0]) else now
		var want := mine
		match k:
			"max_steer":
				want = deg_to_rad(maxf(float(tune.turn), 5.0)) if float(tune.turn) > 0.0 else mine
			"steer_fade_speed":
				want = 100000.0 if bool(tune.far) else mine
		if not is_equal_approx(want, now):
			car.set(k, want)
		_own[k] = [want, mine]
	if _quiet:
		_own.clear()

# The car works out its own speed for this in every step, slow at first and faster while you hold the key. The game multiplies that with
# what you set for your keyboard, and that's where this goes. It's one number for all cars, so only the one you drive yourself touches it.
static var _keys := [0.0, 1.0]      # [as we left it, what the game wanted]
func _hurry() -> void:
	var me: bool = not _quiet and float(tune.quick) != 1.0 and car.has_method("driver") and car.call("driver") != null and car.has_method("_local_occupant") and car.call("_local_occupant") == car.call("driver") and not by_wheel()
	if not me:
		_let_go()
		return
	if not _hurried or not is_equal_approx(Vehicle.key_steer, _keys[0]):
		_keys[1] = Vehicle.key_steer
	_hurried = true
	Vehicle.key_steer = float(_keys[1]) * float(tune.quick)
	_keys[0] = Vehicle.key_steer
var _hurried := false

# A real steering wheel, or your hands on the one in VR: the wheels go where your hands are, and the car gives no advice.
# Steering with the mouse looks the same to the game, but that isn't a wheel.
func by_wheel() -> bool:
	if car.get("_steer_direct") != true:
		return false
	# The wheel and VR each hand on to whoever was there before them, and the first one is the mouse.
	var m: Object = Vehicle.driver_extra.get_object() if Vehicle.driver_extra.is_valid() else null
	for i in 4:
		if m == null or str((m.get_script() as Script).resource_path if m.get_script() else "").ends_with("/tld_mouse_drive.gd"):
			break
		var next: Variant = m.get("_before") if m.get("_before") is Callable else m.get("_prev")
		m = (next as Callable).get_object() if next is Callable and (next as Callable).is_valid() else null
	return m == null or m.get("on") != true or Input.is_action_pressed(&"head_move")

# The back of the car steps out, and the front wheels turn to where the car is really going, the way a good driver does it. Your own keys
# still count on top. Everything here happens just before the car works out its tyres for this step.
const SLIDES := Vector2(3.5, 11.0)      # degrees the back has to be off: from here on a little, and from there on all of it
var _base := 0.0             # where your keys alone would have the wheels
var _help := 0.0             # what we add
var _at := INF               # which way the car is going, seen from where it points
var _swing := 0.0            # and how fast that changes
const AHEAD := 0.24          # seconds
func _counter(dt: float) -> void:
	var much := 0.0
	var fwd := 0.0
	var body := car as RigidBody3D
	if not _quiet and float(tune.counter) > 0.0 and body and not body.freeze and car.has_method("driver") and car.call("driver") != null and car.get("vclass") != "bike" and not by_wheel():
		fwd = -body.linear_velocity.dot(body.global_basis.z.normalized())
		much = float(tune.counter) * smoothstep(3.0, 7.0, fwd)
	if much <= 0.0 and absf(_help) < 0.002:
		_help = 0.0
		return
	var most := float(car.get("max_steer"))
	var want := 0.0
	if much > 0.0:
		var side := body.linear_velocity.dot(body.global_basis.x.normalized())
		var turn := body.angular_velocity.dot(body.global_basis.y.normalized())
		var back := rad_to_deg(absf(atan2(side + turn * _tail(), fwd)))
		# To where it will be going in a moment: when the slide gets bigger it's ahead of it, and when the car comes back it lets go in time
		# instead of throwing it over to the other side. In a steady drift it just holds.
		var at := atan2(-side, maxf(fwd, 0.5))
		var change := clampf(angle_difference(_at, at) / dt, -4.0, 4.0) if _at != INF else 0.0
		_at = at
		_swing = lerpf(_swing, change, 1.0 - exp(-dt * 22.0))
		want = clampf((at + _swing * AHEAD) * much * smoothstep(SLIDES.x, SLIDES.y, maxf(back, rad_to_deg(absf(_swing)) * 0.12)), -most, most)
	else:
		_at = INF
		_swing = 0.0
	if _help == 0.0:
		_base = float(car.get("steer"))
	_help = lerpf(_help, want, 1.0 - exp(-dt * 20.0))
	var fade := clampf(1.0 - absf(fwd) / maxf(float(car.get("steer_fade_speed")), 1.0), 0.35, 1.0)
	_base = move_toward(_base, float(car.get("steer_input")) * most * fade, dt * float(car.get("steer_speed")) * Vehicle.key_steer)
	car.set("steer", clampf(_base + _help, -most, most))

# On the gas the back tyres hold less sideways, the way spinning wheels do. Off the gas they grip again and the car comes back.
const ANGLE := Vector2(20.0, 42.0)      # degrees
const LEAST := 0.30          # of the sideways grip, with all of it and the gas down
var _slack := 0.0
var _slid: Array[Node] = []
func _slip_back(dt: float) -> void:
	var much := 0.0
	if not _quiet and float(tune.loose) > 0.0 and car.get("vclass") != "bike" and car.has_method("driver") and car.call("driver") != null and float(car.call("forward_speed")) > 2.0:
		var v := (car as RigidBody3D).linear_velocity
		var off := rad_to_deg(absf(atan2(v.dot(car.global_basis.x), maxf(-v.dot(car.global_basis.z), 0.01))))
		# The further round it is, the more they hold again, so a drift finds its angle instead of ending in a spin.
		much = float(tune.loose) * lerpf(0.25, 1.0, clampf(float(car.get("throttle_input")), 0.0, 1.0)) * (1.0 - 0.9 * smoothstep(ANGLE.x, ANGLE.y, off))
	_slack = move_toward(_slack, much, dt * (3.0 if much > _slack else 4.0))
	if _slack <= 0.001:
		for w in _slid:
			if is_instance_valid(w):
				w.remove_meta(&"side_k")
		_slid.clear()
		return
	for w: Variant in car.get("wheels") if car.get("wheels") is Array else []:
		if is_instance_valid(w) and w is Node and w.get("steers") != true and (_slid.has(w) or not (w as Node).has_meta(&"side_k")):
			(w as Node).set_meta(&"side_k", lerpf(1.0, LEAST, _slack))
			if not _slid.has(w):
				_slid.append(w)

# How far behind the middle of the car its back wheels are.
var _behind := -1.0
func _tail() -> float:
	if _behind < 0.0:
		_behind = 1.2
		for w: Variant in car.get("wheels") if car.get("wheels") is Array else []:
			if is_instance_valid(w) and w is Node3D and w.get("steers") != true:
				_behind = maxf(_behind, (car as Node3D).to_local((w as Node3D).global_position).z)
	return _behind

func _let_go() -> void:
	if _hurried:
		_hurried = false
		if is_equal_approx(Vehicle.key_steer, _keys[0]):
			Vehicle.key_steer = _keys[1]

func _exit_tree() -> void:
	_let_go()

# ---------- gears ----------

func _shifts_itself() -> bool:
	return bool(tune.own) or float(tune.down) > 0.0 or int(tune.gears) > 0 and gears() < ratios().size() or float(tune.limit) > 0.0 and float(tune.limit) < red()

func _physics_process(dt: float) -> void:
	if mount and mount.mounted != _in:
		if mount.mounted:
			_in = true
			take(Place.tune_of(mount.look_src))
		else:
			_count()
	_steer()
	_hurry()
	if _quiet or car.get("_remote") == true:
		return
	_counter(dt)
	_slip_back(dt)
	_fit_box()
	if not has_gearbox():
		return
	var most := gears()
	if int(car.get("gear")) > most:
		car.set("gear", most)
	if not _shifts_itself() or car.get("by_hand") == true or car.call("driver") == null:
		return
	var g := int(car.get("gear"))
	var gas := clampf(float(car.get("throttle_input")), 0.0, 1.0)
	_box_gas = maxf(gas, _box_gas - dt / 2.5)
	_hold = maxf(_hold - dt, 0.0)
	if g <= 0:
		return      # neutral and reverse stay the car's own business
	car.set("_gear_hold", maxf(float(car.get("_gear_hold")), 0.1))      # the car keeps its hands off
	if _hold > 0.0:
		return
	var gr: Dictionary = car.call("_gearing")
	var v := absf(float(car.call("forward_speed")))
	var wheel := v / (TAU * maxf(float(car.get("_wheel_r")), 0.1)) * 60.0 * float(gr.diff)
	var now := wheel * float(gr.ratios[g - 1])
	if g < most and gas > 0.05 and (now > up_at(g, gr) or now > top() * 0.7 and v > float(car.get("max_speed")) * 0.97):
		_shift(g + 1)
	elif g > 1:
		var lower := wheel * float(gr.ratios[g - 2])
		var point := up_at(g - 1, gr)
		var down := float(tune.down) if float(tune.down) > 0.0 else (car.call("_shift_revs", red()) as Vector2).x
		if (now < down or gas > 0.8) and lower < point * 0.82:
			_shift(g - 1)

func up_at(g: int, gr: Dictionary) -> float:
	var hi := (car.call("_shift_revs", red()) as Vector2).y
	var at := float(car.call("_up_at", g, gr, hi, _box_gas))
	if bool(tune.own) and g <= (tune.ups as Array).size():
		at = float(tune.ups[g - 1])
		if bool(tune.calm):
			at = lerpf(minf(at, top() * 0.45), at, smoothstep(0.3, 0.8, _box_gas))
	return minf(at, top() * 0.955)

func _shift(to: int) -> void:
	car.set("gear", to)
	car.set("_shift_t", 0.3)
	_hold = SHIFT_TAKES

# ---------- what you hear and see ----------

# The hard limiter took the spark away for a moment.
func cut() -> void:
	if bool(tune.red):
		_go_on(0.12)

func _go_on(t: float) -> void:
	if int(tune.kind) > 0 and t > _left:
		_left = t
		_whole = t

func _process(dt: float) -> void:
	if not _in and _marks.is_empty():
		return
	if _quiet and _marks.is_empty():
		return
	_sound()
	if int(tune.kind) <= 0:
		_left = 0.0
		return
	var runs: bool = car.get("engine_on") == true
	var gas := absf(float(car.call("pedal_input"))) if car.has_method("pedal_input") else absf(float(car.get("throttle_input")))
	var g := int(car.get("gear")) if car.get("gear") != null else 0
	var at := revs()
	_next = maxf(_next - dt, 0.0)
	_left -= dt
	if not runs:
		_left = minf(_left, 0.0)
	else:
		if bool(tune.off_gas) and _gas > 0.5 and gas < 0.2 and at > float(tune.from):
			_go_on(float(tune.long) * randf_range(0.8, 1.2))
			_gas = 0.0
		if bool(tune.shifts) and g > _was_gear and _was_gear > 0 and gas > 0.3 and at > float(tune.from) * 0.8:
			_go_on(0.15)
			_next = 0.0
		if bool(tune.red):
			var held := float(car.call("rev_shown")) if car.has_method("rev_shown") else 0.0
			if gas > 0.6 and at > top() * 0.96 or float(tune.launch) > 0.0 and held > 0.3 and at > float(tune.launch) * 0.9:
				_go_on(0.12)
		if gas > 0.35 and _whole > 0.2:
			_left = minf(_left, 0.0)      # back on the gas
	_was_gear = g
	_gas = gas if gas > _gas else maxf(gas, _gas - dt * 2.5)
	if _left > 0.0 and _next <= 0.0:
		bang(0.55 + 0.45 * clampf(_left / _whole, 0.0, 1.0))
		_next = float(tune.gap) * lerpf(1.0, randf_range(0.25, 1.9), float(tune.mess))

func bang(strong := 1.0) -> void:
	var k: Array = KINDS[clampi(int(tune.kind), 1, KINDS.size() - 1)]
	fires += 1
	if _fire == null:
		_fire = Fire.new()
		_fire.name = "Backfire"
		_fire.set("car", car)
		add_child(_fire)
		for i in 5:
			var p := AudioStreamPlayer3D.new()
			p.unit_size = 13.0
			p.max_distance = 300.0
			p.max_db = 12.0
			if AudioServer.get_bus_index(&"Effects") >= 0:
				p.bus = &"Effects"
			_fire.add_child(p)
			p.top_level = true
			_players.append(p)
	var big := randf_range(0.7, 1.2) * strong
	var s := _pick(str(k[1]))
	if s:
		var p := _players[_turn % _players.size()]
		_turn += 1
		p.stream = s
		p.global_position = (_fire.call("pipe") as Transform3D).origin
		p.pitch_scale = clampf(float(tune.tone) * randf_range(0.88, 1.14), 0.1, 4.0)
		p.volume_db = float(k[4]) + linear_to_db(maxf(float(tune.loud) * big, 0.01)) + (randf_range(-7.0, 1.0) if int(tune.kind) == 2 else 0.0)
		p.play()
	var f := float(tune.fire) * float(k[5]) * big
	if f > 0.05:
		_fire.call("burn", f, float(k[6]))

static func _pick(n: String) -> AudioStream:
	if not _sounds.has(n):
		_sounds[n] = []
		for i in 4:
			var s := AudioStreamOggVorbis.load_from_file("%s%s%d.ogg" % [DIR, n, i + 1])
			if s:
				_sounds[n].append(s)
	return (_sounds[n] as Array).pick_random() if not (_sounds[n] as Array).is_empty() else null

# The game sets these again and again. Every time it does, ours goes on top.
func _sound() -> void:
	var s := car.get_node_or_null(^"Sounds")
	if s == null:
		return
	for n: String in ["_idle", "_rev", "_layer"]:
		var p := s.get(n) as AudioStreamPlayer3D
		if p == null:
			continue
		var m: Array = _marks.get(n, [0.0, 0.0, 1.0, 0.0])      # [pitch and volume as we left them, and what the game wanted]
		if p.pitch_scale != m[0]:
			m[2] = p.pitch_scale
		if p.volume_db != m[1]:
			m[3] = p.volume_db
		p.pitch_scale = clampf(float(m[2]) * float(tune.pitch), 0.05, 6.0)
		p.volume_db = float(m[3]) + linear_to_db(float(tune.volume))
		p.max_db = 3.0 + maxf(linear_to_db(float(tune.volume)), 0.0)
		_marks[n] = [p.pitch_scale, p.volume_db, m[2], m[3]]
	if _quiet:
		_marks.clear()
