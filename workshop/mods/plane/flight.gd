extends RefCounted
# What the air does to the plane. Its wings carry it as long as air flows over them at a small angle, and let go when it's too slow or
# pulled too hard. Without the gyro nothing limits you: loops and rolls work. With it A and D turn it, and it can't end upside down.

const G := 9.8
const AIR := 0.55            # half the density
const WING := 17.0           # square metres
const LIFT0 := 0.35          # what the wings lift with the nose on the horizon
const LIFTS := 4.8           # and more for every radian
const STALL := 0.29          # radians, where the air lets go of them
const DRAG := 0.045
const PULL := 3500.0         # newtons, standing still, with the V8
const POWER := 112000.0      # watts that end up in the air
const TOP := 1500.0          # metres over the ground, where the air gets too thin for it
const HUB := Vector3(0, 1.24, -2.62)
const SOFT := 4.5            # m/s, what the legs take without harm
const RAM := 13.0            # hitting something this hard, it explodes
const NOSE := 0.62           # with the gyro: 35 degrees up and down
const BANK := 1.05           # and 60 to the side

var plane: RigidBody3D
var _calm := 1.0             # for so long a jump in speed isn't a crash
var _was := Vector3.ZERO
var _off := 0.0
var _on := 0.0
var _pitch := NAN            # with the gyro: where the nose stays
var _tick := 0
var _disc: CylinderShape3D
var _hand := Vector3.ZERO    # the controls don't jump from one end to the other
var _since := 9.0            # since a wheel was on the ground

static var quick := 1.0      # the slider in the settings

func calm(s: float) -> void:
	_calm = maxf(_calm, s)
	_pitch = NAN

func step(dt: float) -> void:
	_look_down()
	var v := plane.linear_velocity
	plane.set("climb", lerpf(float(plane.get("climb")), v.y, 1.0 - exp(-dt * 5.0)))
	plane.set("air_speed", v.length())
	if plane.get("_remote") == true:
		return
	if plane.freeze or plane.has_meta(&"carried_by") or plane.has_meta(&"on_deck") or plane.has_meta(&"on_pallet") or plane.has_meta(&"parked_in"):
		_was = Vector3.ZERO
		calm(0.5)
		return
	_crash(dt)
	_mind_ground(dt)
	_fly(dt)
	_strike()
	_was = plane.linear_velocity

func _look_down() -> void:
	var at := plane.global_position
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN * 80.0, Layers.WORLD | Layers.VEHICLES)
	q.exclude = [plane.get_rid()]
	var hit := plane.get_world_3d().direct_space_state.intersect_ray(q)
	var y := NAN
	if not hit.is_empty():
		y = hit.position.y
	else:
		var land: Variant = plane.get("_terrain")
		if not is_instance_valid(land):
			land = plane.get_tree().get_first_node_in_group(&"alapok_terrain")
		if is_instance_valid(land) and (land as Node).has_method("height_at"):
			y = float(land.call("height_at", at))
	plane.set("altitude", at.y - y if not is_nan(y) else 200.0)

func _touching() -> int:
	var n := 0
	for w: Variant in plane.get("wheels"):
		n += int(is_instance_valid(w) and w.get("contact") == true)
	return n

# How hard it may brake without going over.
func nose_room() -> float:
	return smoothstep(-0.05, 0.03, -plane.global_basis.z.y)

func near_ground() -> bool:
	return _since < 0.6 and float(plane.get("altitude")) < 1.5

func _mind_ground(dt: float) -> void:
	_since = 0.0 if _touching() > 0 else _since + dt
	var on := _touching() > 0 or plane.global_basis.y.y < 0.5 and plane.linear_velocity.length() < 1.5
	_off = 0.0 if on else _off + dt
	_on = _on + dt if on else 0.0
	if plane.get("landed") == true:
		if _off > 0.2:
			plane.set("landed", false)
	elif _on > 0.25:
		plane.set("landed", true)

# How much the wings lift at this angle to the air.
static func lift_at(a: float) -> float:
	var c := LIFT0 + LIFTS * a
	if a > STALL:
		c = lerpf(LIFT0 + LIFTS * STALL, 0.95 * sin(2.0 * a), smoothstep(STALL, STALL + 0.13, a))
	elif a < -0.24:
		c = lerpf(LIFT0 - LIFTS * 0.24, 0.95 * sin(2.0 * a), smoothstep(0.24, 0.37, -a))
	return c

func _fly(dt: float) -> void:
	var v := plane.linear_velocity
	var speed := v.length()
	var b := plane.global_basis.orthonormalized()
	var fwd := -b.z
	var ahead := v.dot(fwd)
	var hurt: float = plane.get("hurt")
	var burnt: bool = plane.get("burnt") == true
	# The propeller pulls, hardest when it stands still.
	if plane.get("engine_on") == true and plane.get("broken") != true:
		var r: float = plane.get("rotor")
		var s: float = plane.call("strength")
		var t := minf(PULL * s, POWER * s / maxf(ahead, 1.0)) * clampf((r * r - 0.05) / 0.76, 0.0, 1.25)
		t *= (1.0 - 0.5 * hurt) * (1.0 - 0.8 * smoothstep(TOP * 0.75, TOP, float(plane.get("altitude"))))
		plane.sleeping = false
		plane.apply_central_force(fwd * t)
	if speed < 0.5:
		return
	var q := AIR * v.length_squared()
	var way := v / speed
	var a := atan2(-v.dot(b.y), ahead)               # how steep the air comes from below
	var side := atan2(v.dot(b.x), maxf(absf(ahead), 0.1)) if ahead > -1.0 else 0.0
	var stop: float = plane.get("brakes")
	var c := lift_at(a) * (1.0 - 0.75 * stop) if not burnt else 0.0      # braking, it presses itself onto its wheels
	var up := b.x.cross(way)
	if up.length() > 0.05:
		up = up.normalized()
		var most := plane.mass * G * 6.5
		plane.apply_central_force(up * clampf(q * WING * c * (1.0 - 0.3 * hurt), -most, most))
	var drag := DRAG + 0.055 * c * c + 1.3 * pow(sin(a), 2.0) + 0.5 * absf(sin(side)) + (0.02 if plane.get("engine_on") != true else 0.0) + 0.12 * stop
	plane.apply_central_force(-way * minf(q * WING * drag, plane.mass * speed / dt * 0.5))
	plane.apply_central_force(-b.x * clampf(q * WING * 0.55 * clampf(side, -0.6, 0.6), -plane.mass * 25.0, plane.mass * 25.0))
	plane.set("stalls", plane.get("landed") != true and a > STALL - 0.03 and absf(a) < 1.6)
	if burnt:
		return
	_steer(dt, b, v, ahead, a, side)

func _steer(dt: float, b: Basis, v: Vector3, ahead: float, a: float, side: float) -> void:
	var want_: Vector3 = plane.get("held") if plane.call("driver") != null else Vector3.ZERO
	for i in 3:                                          # they need a moment to get there, and less to get back
		_hand[i] = move_toward(_hand[i], want_[i], dt * (2.2 if absf(want_[i]) > absf(_hand[i]) else 4.0) * lerpf(quick, 1.0, 0.4))
	var held := _hand
	var dead: bool = plane.call("tail_dead")
	if dead:
		held.y = 0.0
		held.z = 0.0
	var speed := v.length()
	# The controls need air: from flying, or a bit of it from the propeller.
	var wash := float(plane.get("rotor")) if plane.get("engine_on") == true and plane.get("broken") != true else 0.0
	var works := smoothstep(7.0, 27.0, ahead)
	var tail := maxf(works, 0.30 * wash * wash)
	var spin := b.inverse() * plane.angular_velocity      # x: nose up, y: to the left, z: rolls to the left
	if plane.get("landed") == true:
		# On its wheels they carry it. The elevator lifts the tail or holds it down, the rudder helps the little wheel.
		var nose := asin(clampf(b.z.y * -1.0, -1.0, 1.0))
		var push := held.y * tail * 2.4
		if push < 0.0:
			push *= smoothstep(-0.07, 0.02, nose)         # not onto the propeller
		elif push > 0.0:
			push *= 1.0 - smoothstep(0.17, 0.26, nose)
		spin.x += push * dt * 2.0
		if nose < -0.05:                                    # nor when it brakes hard
			spin.x = maxf(spin.x, 0.0) + (-0.05 - nose) * 6.0 * dt
		var stop: float = plane.get("brakes")
		if stop > 0.0 and nose < 0.12:                      # braking wants to throw it on its nose, the elevator holds the tail down
			spin.x = lerpf(spin.x, (0.12 - nose) * 3.5, (1.0 - exp(-dt * 14.0)) * stop)
		spin.x *= 1.0 - minf(1.2 * dt, 1.0)
		spin.y += (-held.z * 0.9 - side * 2.0) * works * dt * 2.0
		spin.y *= 1.0 - minf((1.0 + 2.0 * works) * dt, 1.0)
		spin.z += (-held.x * 1.2 * works * float(speed > 18.0) + b.x.y * 5.0 * works * -1.0) * dt
		spin.z *= 1.0 - minf(2.5 * works * dt, 1.0)
		plane.angular_velocity = b * spin
		_pitch = NAN
		return
	var want := Vector3.ZERO
	if plane.get("gyro") == true and not dead:
		want = _level(dt, b, speed, ahead, a, held)
	else:
		_pitch = NAN
		# The harder the wings already work, the less the elevator gets out of them. It's still enough to make them let go.
		want.x = held.y * minf(0.62 * quick, 46.0 / maxf(speed, 20.0)) * tail * (1.0 if held.y < 0.0 else lerpf(1.0, 0.22, smoothstep(STALL - 0.09, STALL, a)))
		want.z = -held.x * 1.15 * quick * works
		# Hands off it finds back to level by itself from a small lean, and the nose sinks before it gets too slow.
		var lean := atan2(-b.x.y, b.y.y)
		if held.x == 0.0 and absf(lean) < 0.45:
			want.z += lean * 0.45 * works
		if held.y == 0.0 and b.y.y > 0.3:
			want.x -= 0.22 * (1.0 - smoothstep(25.0, 32.0, ahead)) * works
		want.y = -held.z * 0.32 * quick * tail
	# It points where it flies, like an arrow, and more so the faster it goes.
	var arrow := smoothstep(3.0, 30.0, speed)
	want.y -= side * 2.6 * arrow
	var over := a - (STALL + 0.02) if a > STALL + 0.02 else a + 0.22 if a < -0.22 else 0.0
	want.x -= clampf(over * 3.2, -1.6, 1.6) * arrow
	if a > STALL and absf(a) < 1.5:         # and one wing drops first
		want.z += (0.45 if hash(plane.name) % 2 == 0 else -0.45) * smoothstep(STALL + 0.03, STALL + 0.18, a) * (0.2 if plane.get("gyro") == true else 1.0)
	if dead:
		want.x -= 0.25
	var hurt: float = plane.get("hurt")
	want += Vector3(sin(_t * 2.1), sin(_t * 1.3 + 1.0) * 0.6, sin(_t * 1.7 + 2.0)) * (0.012 + 0.10 * hurt) * arrow
	_t = fmod(_t + dt, 1000.0)
	plane.sleeping = false
	plane.angular_velocity = b * spin.lerp(want, 1.0 - exp(-dt * lerpf(0.8, 6.5, maxf(arrow, tail))))

var _t := 0.0

# With the gyro: A and D turn it and it leans as much as that needs, W and S move the nose, and it stays inside what's safe.
func _level(dt: float, b: Basis, speed: float, ahead: float, a: float, held: Vector3) -> Vector3:
	var nose := asin(clampf(-b.z.y, -1.0, 1.0))
	var lean := atan2(-b.x.y, b.y.y)                     # to the right, all the way round
	if is_nan(_pitch):
		_pitch = clampf(nose, -NOSE, NOSE)
	if absf(held.y) > 0.05:
		_pitch = clampf(move_toward(_pitch, signf(held.y) * NOSE, absf(held.y) * 0.42 * quick * dt), nose - 0.35, nose + 0.35)
	else:                                                # hands off it stops climbing or sinking
		_pitch = move_toward(_pitch, clampf(nose - 1.15 * asin(clampf(plane.linear_velocity.y / maxf(speed, 1.0), -1.0, 1.0)), -0.45, 0.35), 0.40 * dt)
	var most := NOSE
	if a > STALL - 0.09 or ahead < 27.0:                 # before the wings let go, the nose goes down
		most = lerpf(NOSE, -0.18, maxf(smoothstep(STALL - 0.09, STALL, a), 1.0 - smoothstep(21.0, 27.0, ahead)))
	# The nearer the ground, the slower it may sink, so it comes down softly on all three wheels.
	var h := maxf(float(plane.get("altitude")), 0.0)
	var may := asin(clampf((0.9 + h * 0.26) / maxf(speed, 1.0), 0.0, 1.0))
	var climbs := asin(clampf(plane.linear_velocity.y / maxf(speed, 1.0), -1.0, 1.0))
	most = maxf(most, lerpf(0.15, -0.18, smoothstep(2.0, 10.0, h)))
	_pitch = clampf(_pitch, clampf(nose - climbs - may, -NOSE, most), most)
	var turn := held.x * minf(0.45 * minf(quick, 1.4), G * tan(BANK) / maxf(speed, 15.0))
	if absf(held.z - held.x) > 0.01:
		turn += held.z * 0.10
	var to := clampf(atan(speed * turn / G), -BANK, BANK)
	var roll := clampf(wrapf(to - lean, -PI, PI) * 1.9, -0.85 * quick, 0.85 * quick)
	# Turning round the way up is partly the nose going up and partly the rudder, however it leans.
	var spin := b.inverse() * (Vector3.UP * -turn)
	spin.x += clampf((_pitch - nose) * 2.6, -0.7, 0.7) * cos(lean)
	spin.z -= roll
	return spin

# ---------- what goes wrong ----------

# A jump in its speed that no force of ours made: it hit something.
func _crash(dt: float) -> void:
	_calm = maxf(_calm - dt, 0.0)
	if _calm > 0.0 or _was == Vector3.ZERO and plane.linear_velocity.length() > 1.0:
		return
	var jump := (plane.linear_velocity - _was).length() - 75.0 * dt
	# The legs take the speed out of it in several steps, so for a hard landing it counts how fast it came down.
	var fell := -_was.y if jump > 0.7 and _was.y < -SOFT and plane.linear_velocity.y > _was.y + 0.7 and float(plane.get("altitude")) < 3.0 else 0.0
	if jump > RAM or fell > RAM:
		plane.call("explode", "it hit %s at %.0f km/h" % ["the ground" if float(plane.get("altitude")) < 6.0 else "something", _was.length() * 3.6])
		if plane.get("burnt") == true:
			return
	if maxf(jump, fell) < SOFT:
		return
	_calm = 0.25
	var hurt := minf(float(plane.get("hurt")) + (maxf(jump, fell) - SOFT) / 9.0, 1.0)
	plane.set("hurt", hurt)
	if hurt >= 1.0:
		plane.call("break_rotor", "a crash at %.0f km/h" % (_was.length() * 3.6))

func _strike() -> void:
	_tick += 1
	if _tick % 2 == 0 or float(plane.get("rotor")) < 0.15 or plane.get("broken") == true or _calm > 0.0:
		return
	if _disc == null:
		_disc = CylinderShape3D.new()
		_disc.radius = 0.93
		_disc.height = 0.06
	var q := PhysicsShapeQueryParameters3D.new()
	q.collision_mask = Layers.WORLD | Layers.VEHICLES
	q.exclude = [plane.get_rid()]
	q.shape = _disc
	q.transform = plane.global_transform.orthonormalized() * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), HUB)
	var hit := plane.get_world_3d().direct_space_state.intersect_shape(q, 1)
	if not hit.is_empty():
		var what := hit[0].collider as Node
		plane.call("break_rotor", "it hit %s" % (str(what.name) if what else "something"), plane.linear_velocity.length() > 14.0 or float(plane.get("rotor")) > 0.55)
