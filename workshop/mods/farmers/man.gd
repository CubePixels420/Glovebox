extends "res://addons/tld_items/tld_munkas.gd"
# The game's farmer, who can drive as well. On foot he's the one from the game, except that he knows how a car door works.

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
var _was_slow := 0.0
var _calm := 0.0
var _honk := 0.0

const SEATED := preload("res://addons/tld_items/tld_seated_hit.gd")
const ARM_LONG := 1.75       # from his eyes to yours, when nothing is in between
const FAST := 2.5            # a car that drives faster than this he just runs after
const CORNER := 0.75         # how far he stays off a car he runs round
const LIMP := 35.0           # km/h on a flat tire
var _knock := 0.0
var _pull := 0.0

func at_wheel() -> bool:
	return mode == Mode.SEATED and is_instance_valid(seat)

# In handcuffs he does what the handcuffs mod says.
func _cuffed(dt: float) -> bool:
	var c: Variant = get_meta(&"glovebox_cuffs") if has_meta(&"glovebox_cuffs") else null
	if not is_instance_valid(c):
		return false
	c.call("think", dt)
	return true

func _think(dt: float) -> void:
	if _cuffed(dt):
		return
	if at_wheel():
		if pilot and is_instance_valid(car):
			_drive(dt)
		return
	var shut := _his_car(_target) if doing == Do.CHASE else null
	if shut and _target.global_position.distance_to(global_position) < LOSE and not LIVING.dead(self, _target):
		_at_car(dt, shut)
		return
	super(dt)
	if pilot and is_instance_valid(car):
		_back_to_car(dt)

# ---------- you sit in a car ----------

# The car somebody sits in, when it's one with a body round him.
static func _his_car(who: Variant) -> Node3D:
	if not is_instance_valid(who) or not who is CharacterController or who.mode != Mode.SEATED or not is_instance_valid(who.seat):
		return null
	var v: Variant = who.seat.get("vehicle")
	return v as Node3D if is_instance_valid(v) and v is Vehicle and not SEATED.in_open(v) else null

# Which door is yours: the one for your seat, or else the nearest one.
static func _door_of(v: Node3D, n: int) -> int:
	var i := int(v.call("own_door", n))
	if i >= 0:
		return i
	var at: Vector3 = v.get("seats")[n].position if n >= 0 else Vector3.ZERO
	var best := 3.0
	var all: Array = v.get("openings")
	for k in all.size():
		var o := all[k] as VehicleOpening
		if o == null or not o.blocks_when_closed or o.handle == Vector3.ZERO or o.has_meta(&"lid"):
			continue
		var d := (o.base * o.handle).distance_to(at)
		if d < best:
			best = d
			i = k
	return i

func _at_car(dt: float, v: Node3D) -> void:
	_t -= dt
	_hit_t -= dt
	_talk_t -= dt
	_knock -= dt
	_pull -= dt
	intent.move = Vector2.ZERO
	intent.sprint = false
	if _act != Act.NONE:
		_act_end()
	pitch = lerpf(pitch, 0.0, 1.0 - exp(-2.5 * dt))
	if _talk_t <= 0.0:
		_talk_t = randf_range(TALK_EVERY.x, TALK_EVERY.y)
		_say("chase")
	if (v as RigidBody3D).linear_velocity.length() > FAST:
		_go_to(_target.global_position, true)
		return
	var n := int(v.call("seat_of", _target))
	var i := _door_of(v, n)
	var o: VehicleOpening = v.get("openings")[i] if i >= 0 else null
	var gone := o == null or not o.mounted
	var open := gone or o.amount > 0.55
	var me := v.to_local(global_position)
	var sit: Vector3 = v.to_local(_target.global_position)
	var goal := sit
	if o:
		var h := o.base * o.handle
		var out := signf(h.x) if absf(h.x) > 0.3 else signf(sit.x)
		# Shut, he stands by the handle. Open, he steps into the gap, right beside you.
		goal = Vector3(h.x + out * (0.42 if open else 0.62), 0.0, lerpf(h.z, sit.z, 0.85) if open else h.z)
		# Never closer than his belly allows.
		var body: AABB = v.get("_body_box")
		goal.x = maxf(goal.x, body.end.x + 0.36) if out > 0.0 else minf(goal.x, body.position.x - 0.36)
	else:
		goal = v.to_local(v.call("exit_position", maxi(n, 0)))
	var there := Vector2(goal.x - me.x, goal.z - me.z).length() < (0.7 if open else 0.45)
	var eye := eye_position_physics()
	var his: Vector3 = _target.eye_position_physics()
	var locks := v.get_node_or_null(^"GloveboxLocks")
	var locked := o != null and locks != null and (locks.get("locked") as Dictionary).has(str(o.name))
	# Through the open door. When it's locked, through a window that's down or broken.
	if there and eye.distance_to(his) < ARM_LONG and (open or locked and _free(v, eye, his)):
		_turn_to(his)
		if _hit_t <= 0.0:
			_hit_t = HIT_EVERY
			_say("attack")
			_hit(_target)
		return
	if not there:
		_step_to(v, me, goal)
		return
	_turn_to(v.to_global(o.base * o.handle) if o else his)
	if open:
		if gone and _hit_t <= 0.0 and eye.distance_to(his) < ARM_LONG + 0.5:
			_hit_t = HIT_EVERY
			_say("attack")
			_hit(_target)
		return
	if not locked and _pull <= 0.0 and o.target < 0.9:
		_pull = 1.1          # pull it shut again and he needs a moment
		v.call("set_opening", i, 1.0)
	elif locked and _knock <= 0.0:
		_knock = randf_range(0.5, 1.1)
		if _talk_t < 3.0:
			_talk_t = randf_range(4.0, 7.0)
			_say("attack")
		_bang_on(v, o)

# Nothing in between, no glass either.
func _free(v: Node3D, from: Vector3, to: Vector3) -> bool:
	if v.call("in_the_way", from, to):
		return false
	var glass := get_tree().current_scene.get_node_or_null(^"Glass")
	return glass == null or not glass.has_method("_find") or (glass.call("_find", from, to) as Dictionary).is_empty()

func _bang_on(v: Node3D, o: VehicleOpening) -> void:
	var at := o.base * o.handle + Vector3(0, 0.25, 0)
	var farmers := get_node_or_null(^"/root/Glovebox/farmers")
	if farmers:
		farmers.call("bang", v, at)

# To a place beside the car, round its corners and not through it.
func _step_to(v: Node3D, me: Vector3, goal: Vector3) -> void:
	var b: AABB = v.get("_body_box")
	var r := Rect2(b.position.x, b.position.z, b.size.x, b.size.z)
	var from := Vector2(me.x, me.z)
	var to := Vector2(goal.x, goal.z)
	var walls := r.grow(0.32)
	# The goal itself is right against the car: go by the point straight out from it.
	var side := signf(to.x) if absf(to.x) > 0.05 else 1.0
	var beside := Vector2(maxf(to.x, r.end.x + 0.4) if side > 0.0 else minf(to.x, r.position.x - 0.4), to.y)
	var next := to
	if _crosses(walls, from, beside):
		var best := INF
		var wide := r.grow(CORNER)
		var all := [wide.position, Vector2(wide.end.x, wide.position.y), wide.end, Vector2(wide.position.x, wide.end.y)]
		for i in 4:
			var c: Vector2 = all[i]
			if _crosses(walls, from, c):
				continue
			var rest := INF
			if not _crosses(walls, c, beside):
				rest = c.distance_to(beside)
			else:
				for k: int in [1, 3]:
					var c2: Vector2 = all[(i + k) % 4]
					if not _crosses(walls, c2, beside):
						rest = minf(rest, c.distance_to(c2) + c2.distance_to(beside))
			# At a corner already: on to the next one.
			if from.distance_to(c) < 0.5:
				if is_finite(rest):
					for k: int in [1, 3]:
						var c2: Vector2 = all[(i + k) % 4]
						if not _crosses(walls, c2, beside) and c.distance_to(c2) + c2.distance_to(beside) <= rest + 0.01:
							best = 0.0
							next = c2
				continue
			var d := from.distance_to(c) + rest
			if d < best:
				best = d
				next = c
	_go_to(v.to_global(Vector3(next.x, me.y, next.y)), from.distance_to(to) > 1.2)

static func _crosses(r: Rect2, a: Vector2, b: Vector2) -> bool:
	# A line from inside the edge outwards doesn't count, or he'd never get off a car he stands against.
	if r.has_point(a):
		a += (a - r.get_center()).normalized() * 0.4
		if r.has_point(a):
			return false
	for i in 9:
		if r.has_point(a.lerp(b, (i + 0.5) / 9.0)):
			return true
	return false

func _flats() -> int:
	var f := car.get_node_or_null(^"GloveboxFlats") if is_instance_valid(car) else null
	var l: Variant = f.get("flat") if f else null
	return (l as Dictionary).size() if l is Dictionary else 0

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
	# With one tire shot out he limps on, with two he's had enough.
	var flats := _flats()
	if flats > 0:
		_rage()
		pilot.box.speed = minf(pilot.box.speed, LIMP)
		pilot.halt = flats > 1
	# Only when he can't go any further does he get out.
	var slow := v.length() < 0.8 and gap < (INF if flats > 1 else AWAY if _dizzy > 0.0 or pilot.spun else NEAR)
	_was_slow = _was_slow + dt if slow else maxf(_was_slow - dt * 2.0, 0.0)
	_honk -= dt
	var ahead := side.z < -1.0 and absf(side.x) < 2.0 and gap < 22.0
	if (ahead or slow) and _honk < -0.9:
		_honk = randf_range(0.4, 0.9)
	if "horn_button" in car:
		car.set("horn_button", _honk > 0.0)
	if _was_slow > PATIENCE:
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
	_was_slow = 0.0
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
	if _calm < 4.0 or _flats() > 1:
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

# Killed at the wheel, he stays there and the car goes where it likes. Off a motorbike he falls.
const Slump := preload("slump.gd")
var _limp: Node3D
var _nohead := false         # it came off back in the car

func head_center() -> Vector3:
	return Vector3.INF if _nohead else super()

func limp() -> bool:
	return is_instance_valid(_limp)

func _die(v: Vector3, decap := false, car_speed := 0.0) -> void:
	if limp():
		_nohead = _limp.headless
		_limp.queue_free()       # pulled out, or thrown out: from here on he's like any other
		_limp = null
		doing = Do.IDLE
	elif doing != Do.DEAD and mode == Mode.SEATED and is_instance_valid(seat):
		var c: Variant = seat.get("vehicle")
		if is_instance_valid(c) and not str(c.get("vclass")).contains("bike") and not (c as Node).scene_file_path.contains("/bike") and car_speed <= 0.0:
			_stay(v, decap)
			return
		if not remote and is_instance_valid(c):
			if "horn_button" in c:
				c.set("horn_button", false)
			v += (c as RigidBody3D).linear_velocity * 1.2
			c.call("server_set_seat", self, -1)
	super(v, decap, car_speed)

func _stay(v: Vector3, decap: bool) -> void:
	doing = Do.DEAD
	_act_end()
	intent.reset()
	_voice.stop()
	var at := head_center()
	if (_blown or decap) and at != Vector3.INF:
		(load("res://addons/tld_items/tld_head_burst.gd") as GDScript).call("burst", get_tree().current_scene, at, v)
	elif not remote or not _voice.playing:
		var line := _pick("death")
		if line != "":
			_voice.stream = load(line)
			_voice.play()
	if is_instance_valid(pilot):
		pilot.set_physics_process(false)
	_limp = Slump.new()
	_limp.name = "GloveboxSlump"
	_limp.man = self
	_limp.headless = _blown or decap
	_limp.ride = seat.get("vehicle")
	add_child(_limp)

# Pulled or thrown out of the car, or the car has left the world and he with it.
func fall_out() -> void:
	if remote or not limp():
		return
	var c: Variant = seat.get("vehicle") if is_instance_valid(seat) else null
	if not is_instance_valid(seat) and mode == Mode.SEATED:
		_vanish()
		return
	if is_instance_valid(c):
		if "horn_button" in c:
			c.set("horn_button", false)
		c.call("server_set_seat", self, -1)
	_blown = _limp.headless
	_kill(Vector3.ZERO, _blown)
	_hush(self)

func _vanish() -> void:
	var net := get_node_or_null(^"/root/Net")
	var ent: Node = net.call("entity_of", self) if net and net.call("is_online") else null
	if ent:
		net.call("despawn", int(ent.get("net_id")))
	else:
		queue_free()

# He's been dead for a while. He doesn't cry out again.
static func _hush(m: Node) -> void:
	for c: Node in m.get_tree().get_nodes_in_group(&"tld_carcass"):
		if str(c.name).contains(str(m.name)):
			for a: Node in c.find_children("*", "AudioStreamPlayer3D", true, false):
				a.call("stop")
