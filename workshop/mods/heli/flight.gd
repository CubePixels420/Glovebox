extends RefCounted
# What keeps the helicopter in the air. Space and Ctrl ask for a speed up or down, W and S for a tilt, A and D for a turn. It leans into
# turns as much as its speed needs, and without any key it levels out, brakes and holds its height.

const G := 9.8
var MOST := 3000.0         # kilos on a rope
const CLIMB := 9.0           # m/s
const SINK := 7.0
const NOSE := 0.436          # 25 degrees
const BANK := 0.61           # 35 degrees
const FAST := 61.0           # m/s with the nose all the way down
const BACK := 11.0           # m/s backwards
const SPIN_UP := 6.0         # seconds
const SPIN_DOWN := 13.0
const FREE := 8.5            # m/s it comes down without an engine
const TOP := 900.0           # metres over the ground, where it stops climbing
var HUB := Vector3(0, 3.05, 0)
var SWEEP := 4.7           # a little less than the blades are long
var TAIL := Vector3(0.36, 2.10, 6.30)
const SOFT := 4.0            # m/s, what the skids take without harm
const HIGH := 15.0           # metres. Falling from further up, it explodes
const HARD := 6.0            # m/s, if it hits the ground this hard
const RAM := 14.0            # and this hard it does from anywhere

var heli: RigidBody3D
var _load := 0.0
var _yaw := 0.0              # turning now, rad/s
var _pitch := 0.0            # where the nose should be, and how fast that changes
var _pitch_v := 0.0
var _roll := 0.0
var _roll_v := 0.0
var _az := 0.0
var _hold := NAN             # the height it keeps
var _spot := Vector3.INF     # and the place over the ground, with position hold on
var _t := 0.0
var _touch := 0.0
var _off := 0.0
var _tick := 0
var _steep := 0.0
var _calm := 1.0             # for so long a jump in speed isn't a crash
var _was := Vector3.ZERO
var _ground := 0.0           # the ground's height here
var _from := 0.0             # how high it was when it began to come down
var _shape: CylinderShape3D
var _ball: SphereShape3D

func calm(s: float) -> void:
	_calm = maxf(_calm, s)
	_hold = NAN
	_spot = Vector3.INF

func shifted(offset: Vector3) -> void:
	if not is_nan(_hold):
		_hold -= offset.y
	_ground -= offset.y
	if _spot.is_finite():
		_spot -= offset

func step(dt: float) -> void:
	_t = fmod(_t + dt, 1000.0)
	_look_down()
	var v := heli.linear_velocity
	heli.set("climb", lerpf(float(heli.get("climb")), v.y, 1.0 - exp(-dt * 5.0)))
	heli.set("air_speed", Vector2(v.x, v.z).length())
	if heli.get("_remote") == true:
		return
	var busy: bool = heli.freeze or heli.has_meta(&"carried_by") or heli.has_meta(&"on_deck") or heli.has_meta(&"on_pallet") or heli.has_meta(&"parked_in")
	_turn_rotor(dt)
	if busy:
		_was = Vector3.ZERO
		calm(0.5)
		return
	_crash(dt)
	_mind_landing(dt)
	if heli.get("landed") != true:
		_fly(dt)
		_strike()
	else:
		_yaw = 0.0
		_az = 0.0
		_hold = NAN
		_pitch = _nose()
		_roll = _lean()
		_pitch_v = 0.0
		_roll_v = 0.0
	_was = heli.linear_velocity

# ---------- what's under it ----------

func _look_down() -> void:
	var at := heli.global_position
	var y := NAN
	var from := at + Vector3.UP * 1.0
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 80.0, Layers.WORLD | Layers.VEHICLES)
	q.exclude = [heli.get_rid()]
	var hit := heli.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		y = hit.position.y
	else:
		var land: Variant = heli.get("_terrain")
		if not is_instance_valid(land):
			land = heli.get_tree().get_first_node_in_group(&"alapok_terrain")
		if is_instance_valid(land) and (land as Node).has_method("height_at"):
			y = float(land.call("height_at", at))
	_ground = y if not is_nan(y) else at.y - 200.0
	heli.set("height", at.y - _ground)

func _nose() -> float:
	return asin(clampf(-heli.global_basis.z.normalized().y, -1.0, 1.0))

func _lean() -> float:          # to the right
	return asin(clampf(-heli.global_basis.x.normalized().y, -1.0, 1.0))

# ---------- the rotor ----------

func _turn_rotor(dt: float) -> void:
	var r: float = heli.get("rotor")
	if heli.get("broken") == true:
		r = maxf(r - dt * 0.8, 0.0)
	elif _held():
		r = maxf(r - dt / 1.6, 0.0)
	elif heli.get("landed") != true and bool(heli.call("lost")):
		r = maxf(r - dt / 7.0, 0.0)
	elif heli.get("engine_on") == true:
		r = minf(r + dt / SPIN_UP, 1.0)
	elif heli.get("landed") != true and r > 0.3:
		# Nobody drives it, but falling through the air does. Pulling it up at the end uses that up.
		var fall := -heli.linear_velocity.y
		if _flares():
			r = maxf(r - dt * 0.16, 0.0)
		else:
			r = move_toward(r, 0.85, dt * 0.12) if fall > 4.0 else maxf(r - dt * 0.03, 0.0)
	else:
		r = maxf(r - dt / SPIN_DOWN * clampf(0.35 + r, 0.4, 1.0), 0.0)
	heli.set("rotor", r)

# The red lever.
func _held() -> bool:
	return heli.get("brake") == true

func _flares() -> bool:
	return (float(heli.get("collective")) > 0.1 or (heli.get("stick") as Vector2).y > 0.1) and float(heli.get("height")) < 22.0

# ---------- in the air ----------

func _fly(dt: float) -> void:
	var r: float = heli.get("rotor")
	var hurt: float = heli.get("hurt")
	var h: float = heli.get("height")
	var v := heli.linear_velocity
	var basis := heli.global_basis.orthonormalized()
	if heli.get("broken") == true or bool(heli.call("lost")):
		_drop(dt, v, h)
		return
	if _held():
		_plunge(dt, v)
		return
	if bool(heli.call("acro")):
		_free(dt, v, r)
		return
	var hold := smoothstep(0.35, 0.8, r)                    # how much the rotor does for him
	var pilot: bool = heli.call("driver") != null
	var stick: Vector2 = heli.get("stick") if pilot else Vector2.ZERO
	var keeps: bool = heli.get("hover") == true
	var lift: float = heli.get("collective") if pilot else 0.0 if keeps else -0.4      # with nobody at the stick it comes down by itself
	var runs: bool = heli.get("engine_on") == true
	var flat := Vector3(-basis.z.x, 0, -basis.z.z)
	flat = flat.normalized() if flat.length() > 0.05 else Vector3.FORWARD
	var right := flat.cross(Vector3.UP)
	var ahead := v.dot(flat)
	var aside := v.dot(right)

	# Position hold: it stops, remembers the place and keeps going back to it. Any key for a tilt takes over until you let go.
	var drift := Vector2(ahead, aside)
	if keeps and absf(stick.y) <= 0.05:
		if not _spot.is_finite() and Vector2(v.x, v.z).length() < 0.5:
			_spot = heli.global_position
		if _spot.is_finite():
			var back := _spot - heli.global_position
			back.y = 0.0
			if back.length() > 25.0:          # something took it away from there
				_spot = Vector3.INF
			var go := (back * 0.22).limit_length(3.0)
			drift -= Vector2(go.dot(flat), go.dot(right))
	else:
		_spot = Vector3.INF
	var firm := 2.6 if keeps and absf(stick.y) <= 0.05 else 1.0

	# Turning: quick on the spot, wide when it's fast.
	var most := clampf(13.0 / maxf(absf(ahead), 0.1), 0.24, 1.15)
	_yaw = move_toward(_yaw, -stick.x * most, dt * (1.9 if stick.x != 0.0 else 1.5))

	# Nose: what's pressed, or up a little to brake. Near the ground the tail wouldn't like much of it.
	var want := 0.0
	if absf(stick.y) > 0.05:
		want = stick.y * NOSE
		if want > 0.0:
			want *= 1.0 - smoothstep(BACK * 0.6, BACK, -ahead)
	else:
		want = clampf(drift.x * 0.032 * firm, -0.20, 0.20 * minf(firm, 1.6))
	want = lerpf(want, 0.3, _steep)          # a mountain it can't climb that fast
	want = clampf(want, -lerpf(0.16, NOSE, smoothstep(0.5, 6.0, h)), lerpf(0.06, NOSE, smoothstep(0.8, 7.0, h)))
	# Leaning: as much as the turn needs at this speed, and against drifting sideways.
	var lean := clampf(atan(ahead * -_yaw / G), -BANK, BANK) - clampf(drift.y * 0.030 * firm, -0.14, 0.14) * (1.0 - 0.7 * absf(stick.x))
	lean = clampf(lean, -BANK, BANK) * smoothstep(0.2, 3.0, h)
	# It's never quite still.
	var shake := (0.006 / firm + 0.03 * hurt) * smoothstep(0.3, 3.0, h)
	want += (sin(_t * 1.3) * 0.6 + sin(_t * 2.9 + 1.0) * 0.4) * shake
	lean += (sin(_t * 1.7 + 2.0) * 0.6 + sin(_t * 3.7) * 0.4) * shake
	_pitch_v += ((want - _pitch) * 5.3 - _pitch_v * 4.4) * dt
	_pitch += _pitch_v * dt
	_roll_v += ((lean - _roll) * 7.0 - _roll_v * 5.0) * dt
	_roll += _roll_v * dt

	var heading := atan2(-flat.x, -flat.z)
	var to := Basis(Vector3.UP, heading) * Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.BACK, -_roll)
	var off := (to.get_rotation_quaternion() * basis.get_rotation_quaternion().inverse()).normalized()
	if off.w < 0.0:
		off = -off
	var spin := (off.get_axis() * off.get_angle() * 6.5 if off.get_angle() > 0.0001 else Vector3.ZERO) + Vector3.UP * _yaw
	heli.angular_velocity = heli.angular_velocity.lerp(spin.limit_length(3.0), (1.0 - exp(-dt * 11.0)) * hold)

	# Up and down. The nearer the ground, the slower it comes down.
	var vy := 0.0
	_steep = 0.0
	if runs or r > 0.93:
		if lift > 0.05:
			vy = lift * _climb() * (1.0 - 0.45 * hurt) * (1.0 - smoothstep(TOP * 0.8, TOP, h))
			_hold = NAN
		elif lift < -0.05:
			vy = lift * minf(SINK, 1.3 + maxf(h, 0.0) * 0.55)
			_hold = NAN
		else:
			if is_nan(_hold) and absf(v.y) < 0.7:
				_hold = heli.global_position.y
			if not is_nan(_hold):
				# Over rising ground it goes up with it.
				_hold = maxf(_hold, _ground + minf(h, 1.2))
				vy = clampf((_hold - heli.global_position.y) * 1.1, -3.0, 4.0)
			var over := _hill(v)
			if over > vy:
				vy = over
				_hold = NAN
		vy = lerpf(-FREE, vy, smoothstep(0.55, 0.93, r))
	else:
		_hold = NAN
		vy = -1.6 - maxf(h, 0.0) * 0.12 if _flares() else -FREE
	var push := clampf((vy - v.y) * 2.2, -5.5, 6.0)
	_az = move_toward(_az, push, dt * 16.0)
	var up := basis.y
	var thrust := clampf((G + _az) / maxf(up.y, 0.55), 0.0, G * 1.9 * smoothstep(0.1, 0.75, r)) if up.y > 0.1 else 0.0
	# The air: it drags with the square of the speed, and against flying sideways.
	var k := G * tan(NOSE) / (FAST * FAST)
	var drag := -flat * ahead * absf(ahead) * k - right * aside * (0.30 + 0.45 * smoothstep(3.0, 20.0, absf(ahead)))
	heli.sleeping = false
	heli.apply_central_force((up * thrust + drag) * heli.mass + _carry(dt, r))

# How fast it climbs with the engine that's in it.
func _climb() -> float:
	return CLIMB * maxf(float(heli.call("strength")), 0.15)

# What hangs on it by a tow rope: the rotor carries that on top, up to three tons with the jet.
func _carry(dt: float, r: float) -> Vector3:
	var p: Variant = heli.get_meta(&"rope_pull") if heli.has_meta(&"rope_pull") else null
	var want := 0.0
	if p is Array and Engine.get_physics_frames() - int(p[0]) < 4 and heli.get("engine_on") == true:
		want = clampf(-(p[1] as Vector3).y, 0.0, MOST * G * float(heli.call("strength"))) * smoothstep(0.75, 0.95, r)
	_load = lerpf(_load, want, 1.0 - exp(-dt * 10.0))
	return Vector3.UP * _load

# Going somewhere without holding up or down, it goes over a hill and not into it: how fast it has to climb for that.
func _hill(v: Vector3) -> float:
	var fast := Vector2(v.x, v.z).length()
	var land: Variant = heli.get("_terrain")
	if fast < 3.0 or not is_instance_valid(land) or not (land as Node).has_method("height_at"):
		return -INF
	var out := -INF
	for t: float in [0.7, 1.5, 2.6, 4.0, 6.0, 9.0]:
		var y := float(land.call("height_at", heli.global_position + Vector3(v.x, 0, v.z) * (t + 6.0 / fast)))      # its blades are out there in front
		if not is_nan(y):
			out = maxf(out, (y + 4.0 + minf(fast * 0.1, 5.0) - heli.global_position.y) / t)
	var most := _climb()
	_steep = clampf((out - most) / most, 0.0, 1.0)
	return minf(out, most) if out > 0.0 else -INF

# The gyro is off: the stick says how fast it turns and not how far, so it stays how it is when you let go. The rotor pulls to where
# its roof points, as hard as Space and Ctrl say, and with neither just enough to carry it when it's upright.
func _free(dt: float, v: Vector3, r: float) -> void:
	var stick: Vector2 = heli.get("stick")
	var lift: float = heli.get("collective")
	var hold := smoothstep(0.35, 0.8, r)
	var b := heli.global_basis.orthonormalized()
	var spin := b * Vector3(stick.y * 1.9, -stick.x * 1.5, -float(heli.get("bank")) * 2.6)
	heli.angular_velocity = heli.angular_velocity.lerp(spin, (1.0 - exp(-dt * 8.0)) * hold)
	var pull := G * (1.0 + (0.95 * lift * float(heli.call("strength")) if lift > 0.0 else 0.9 * lift)) * smoothstep(0.1, 0.75, r) * (1.0 - 0.45 * float(heli.get("hurt")))
	var k := G * tan(NOSE) / (FAST * FAST)
	heli.sleeping = false
	heli.apply_central_force((b.y * pull - v * v.length() * k - v * 0.04) * heli.mass + _carry(dt, r))
	_yaw = 0.0
	_az = 0.0
	_hold = NAN
	_pitch = _nose()
	_roll = _lean()
	_pitch_v = 0.0
	_roll_v = 0.0

# With the rotor stopped there's nothing: no lift, and nothing that keeps it upright. The heavy nose goes down first.
func _plunge(dt: float, v: Vector3) -> void:
	_yaw = 0.0
	_az = 0.0
	_hold = NAN
	_pitch = _nose()
	_roll = _lean()
	_pitch_v = 0.0
	_roll_v = 0.0
	heli.sleeping = false
	heli.apply_central_force(-v * v.length() * 0.0035 * heli.mass)
	var to_nose := (-heli.global_basis.z).cross(Vector3.DOWN)
	heli.angular_velocity = (heli.angular_velocity + (to_nose * 0.75 + heli.global_basis.z * 0.35) * dt) * (1.0 - 0.12 * dt)

# Shot down, without its blades or without anybody in it, it falls. Nothing keeps it level any more: it spins round its mast, the heavy
# nose goes down, and it tips over one side while it turns.
func _drop(dt: float, v: Vector3, h: float) -> void:
	heli.sleeping = false
	heli.apply_central_force(Vector3(-v.x * 0.15, maxf(-v.y - 6.0, 0.0) * 1.1, -v.z * 0.15) * heli.mass)
	_yaw = 0.0
	_az = 0.0
	_hold = NAN
	_pitch = _nose()
	_roll = _lean()
	_pitch_v = 0.0
	_roll_v = 0.0
	if h <= 2.0:
		return
	var b := heli.global_basis.orthonormalized()
	var w := b.inverse() * heli.angular_velocity
	var side := 1.0 if hash(heli.name) % 2 == 0 else -1.0
	w.y = lerpf(w.y, 2.6, 1.0 - exp(-dt * 1.2))
	w.x = clampf(w.x - 0.95 * dt, -2.2, 2.2)
	w.z = clampf(w.z + side * 0.45 * dt, -1.6, 1.6)
	heli.angular_velocity = b * w

# ---------- the ground ----------

func _mind_landing(dt: float) -> void:
	var h: float = heli.get("height")
	var v := heli.linear_velocity
	var lift: float = heli.get("collective") if heli.call("driver") != null else 0.0 if heli.get("hover") == true else -0.4
	if heli.get("landed") == true:
		_off = _off + dt if h > 0.9 and not (still_(v) and (heli.get("broken") == true or heli.global_basis.y.y < 0.5)) else 0.0
		if lift > 0.1 and heli.get("engine_on") == true and float(heli.get("rotor")) > 0.93 and heli.get("broken") != true or _off > 0.25:
			heli.set("landed", false)
			_touch = 0.0
			_off = 0.0
			_pitch = _nose()
			_roll = _lean()
			_az = 0.0
		return
	# Down, slow and not asked to go up: the skids carry it.
	var still := still_(v)
	var lies: bool = heli.get("broken") == true or heli.global_basis.y.y < 0.5         # on its side the skids are nowhere near the ground
	_touch = _touch + dt if (h < 0.7 or lies) and still and (lift < -0.05 or _held() or heli.get("engine_on") != true or heli.get("broken") == true) else 0.0
	if _touch > 0.3:
		heli.set("landed", true)

static func still_(v: Vector3) -> bool:
	return absf(v.y) < 0.35 and Vector2(v.x, v.z).length() < 1.2

# ---------- what goes wrong ----------

# A jump in its speed that no force of ours made: it hit something.
func _crash(dt: float) -> void:
	_calm = maxf(_calm - dt, 0.0)
	var h: float = heli.get("height")
	_from = maxf(_from, h) if _was.y < -2.5 else h
	if _calm > 0.0 or _was == Vector3.ZERO and heli.linear_velocity.length() > 1.0:
		return
	var jump := (heli.linear_velocity - _was).length() - 30.0 * dt
	# The skids and the ground take the speed out of it in several steps, so for a fall it counts how fast it came down.
	var fell := -_was.y if jump > 2.0 and heli.linear_velocity.y > _was.y + 2.0 else 0.0
	if jump > RAM or maxf(jump, fell) > HARD and _from > HIGH:
		heli.call("explode", "%s at %.0f km/h, from %.0f m up" % ["it hit the ground" if h < 6.0 else "it hit something", maxf(jump, fell) * 3.6, _from])
		if heli.get("burnt") == true:
			return
	if jump < SOFT:
		return
	_calm = 0.25
	var hurt := minf(float(heli.get("hurt")) + (jump - SOFT) / 11.0, 1.0)
	heli.set("hurt", hurt)
	if hurt >= 1.0:
		heli.call("break_rotor", "a crash at %.0f km/h" % (jump * 3.6))

func _strike() -> void:
	_tick += 1
	if _tick % 2 == 0 or float(heli.get("rotor")) < 0.2 or heli.get("broken") == true or _calm > 0.0:
		return
	if _shape == null:
		_shape = CylinderShape3D.new()
		_shape.radius = SWEEP
		_shape.height = 0.06
		_ball = SphereShape3D.new()
		_ball.radius = 0.8
	var q := PhysicsShapeQueryParameters3D.new()
	q.collision_mask = Layers.WORLD | Layers.VEHICLES
	q.exclude = [heli.get_rid()]
	for part: Array in [[_shape, HUB, "the rotor"], [_ball, TAIL, "the tail rotor"]]:
		q.shape = part[0]
		q.transform = heli.global_transform.orthonormalized() * Transform3D(Basis(), part[1])
		var hit := heli.get_world_3d().direct_space_state.intersect_shape(q, 1)
		if not hit.is_empty():
			var what := hit[0].collider as Node
			heli.call("break_rotor", "%s hit %s" % [part[2], str(what.name) if what else "something"])
			return
