extends "res://addons/tld_items/tld_munkas.gd"
# The game's farmer, who can drive as well. On foot he's exactly the one from the game.

const NEAR := 10.0           # closer than this and in his way: you're the one who stopped him
const PATIENCE := 1.2        # seconds he has to stand still before he gets out
const SPIN := 0.8            # radians away from where he was going: he has lost it and brakes
const AWAY := 60.0           # you may be this far off when he comes to a stop after a hit

var car: Node3D
var pilot: Node3D            # only where the game runs him
var angry := false           # you've hit him or shot at him: he drives faster
var hits := 0                # how often he was rammed
var _dizzy := 0.0            # seconds since the last hit during which a spin is your doing
var _hit_rest := 0.0
var _v_was: Array[Vector3] = []
var _stood := 0.0
var _calm := 0.0
var _honk := 0.0

func at_wheel() -> bool:
	return mode == Mode.SEATED and is_instance_valid(seat)

func _think(dt: float) -> void:
	if at_wheel():
		if pilot and is_instance_valid(car):
			_drive(dt)
		return
	super(dt)
	if pilot and is_instance_valid(car):
		_back_to_car(dt)

func _drive(dt: float) -> void:
	intent.move = pilot.intent.move
	intent.jump = pilot.intent.jump
	intent.sprint = false
	_hit_t -= dt
	_talk_t -= dt
	var v: Vector3 = car.linear_velocity
	var who := _nearest_player()
	var gap := who.global_position.distance_to(car.global_position) if who else INF
	# He looks at you when you're beside him.
	var side := car.to_local(who.global_position) if who else Vector3.FORWARD
	var turn := clampf(atan2(-side.x, -side.z), -1.3, 1.3) if gap < 14.0 else 0.0
	yaw = lerp_angle(yaw, turn, 1.0 - exp(-4.0 * dt))
	pitch = lerpf(pitch, 0.0, 1.0 - exp(-4.0 * dt))
	# Rammed from behind he just steps on it.
	_hit_rest -= dt
	_dizzy -= dt
	_v_was.append(v)
	var push := v - _v_was[0] if _v_was.size() > 9 else Vector3.ZERO      # over the last 0.15 seconds
	if _v_was.size() > 9:
		_v_was.pop_front()
	var spin: float = car.angular_velocity.y
	if gap < NEAR and _hit_rest <= 0.0 and (push.length() > 1.7 or gap < 6.5 and absf(spin) > 0.45 and push.length() > 0.6):
		_hit_rest = 0.5
		hits += 1
		_dizzy = 12.0
		_say("attack")
		_rage()
		if absf(spin) > 0.3:
			pilot.startled = 0.8
	if doing != Do.IDLE:
		doing = Do.IDLE      # shot at or hit through the window
		_rage()
	if _dizzy > 0.0 and not pilot.spun and v.length() > 1.5:
		var flat := v * Vector3(1, 0, 1)
		if absf(flat.signed_angle_to(-car.global_basis.z, Vector3.UP)) > SPIN:
			pilot.spun = true
	# Only when he can't go any further does he get out.
	var slow := v.length() < 0.8 and gap < (AWAY if _dizzy > 0.0 or pilot.spun else NEAR)
	_stood = _stood + dt if slow else maxf(_stood - dt * 2.0, 0.0)
	_honk -= dt
	var ahead := side.z < -1.0 and absf(side.x) < 2.0 and gap < 22.0
	if (ahead or slow) and _honk < -0.9:
		_honk = randf_range(0.4, 0.9)
	if "horn_button" in car:
		car.set("horn_button", _honk > 0.0)
	if _stood > PATIENCE:
		pilot.halt = true
		_get_out(who)
	elif gap < 25.0 and _talk_t <= 0.0:
		_talk_t = randf_range(TALK_EVERY.x, TALK_EVERY.y) * 1.5
		_say("chase" if angry else "idle")

func _rage() -> void:
	if not angry:
		angry = true
		pilot.box.speed = minf(pilot.box.speed * 1.35 + 5.0, 110.0)

func _get_out(who: Node3D) -> void:
	_stood = 0.0
	if "horn_button" in car:
		car.set("horn_button", false)
	car.call("server_set_seat", self, -1)
	_floored = true
	home = global_position
	_goal = home
	_calm = 0.0
	_say("notice")
	if who:
		_target = who
		doing = Do.CHASE
		_talk_t = 1.0

# With nobody left to fight he walks back and drives on.
func _back_to_car(dt: float) -> void:
	if not doing in [Do.IDLE, Do.WALK] or car.call("driver") != null or car.global_position.distance_to(global_position) > 70.0:
		_calm = 0.0
		return
	_calm += dt
	if _calm < 4.0:
		return
	var door: Vector3 = car.call("exit_position", 0)
	if door.distance_to(global_position) > 1.6 and _calm < 60.0:
		_go_to(door, car.global_position.distance_to(global_position) > 12.0)
		return
	sit(car)

func sit(c: Node3D) -> void:
	car = c
	doing = Do.IDLE
	_target = null
	_act_end()
	_floored = true
	c.call("server_set_seat", self, 0)
	yaw = 0.0
	pitch = 0.0
	_v_was.clear()
	if pilot:
		pilot.halt = false
		pilot.stuck = false
		pilot.spun = false
		pilot.startled = 0.0
	hits = 0
	_dizzy = 0.0
	angry = false

func _reach_out() -> void:
	if not at_wheel():
		super()

# His own car doesn't run him over.
func _on_hit(b: Node3D) -> void:
	if not at_wheel():
		super(b)

func run_over_by(c: Node, v: Vector3) -> bool:
	return false if at_wheel() else super(c, v)

# Killed at the wheel, he's out of the seat first. Otherwise nobody could sit there any more.
func _die(v: Vector3, decap := false, car_speed := 0.0) -> void:
	if at_wheel() and not remote and doing != Do.DEAD:
		var c: Node3D = seat.get("vehicle")
		if "horn_button" in c:
			c.set("horn_button", false)
		c.call("server_set_seat", self, -1)
	super(v, decap, car_speed)
