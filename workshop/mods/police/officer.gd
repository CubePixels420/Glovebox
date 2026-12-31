extends "res://glovebox/mods/farmers/man.gd"
# A police officer. In the game of the host he's this instead of a farmer. He drives by, and when somebody's wanted he goes after him.

const EVERY := 1.2           # seconds between two shots
const AIM := 0.25            # how many of them hit at ten metres
const HURT := 30.0
const FAR_SHOT := 32.0       # from this close he shoots
const RUN := 3.4

var mod: Node
var quarry: Node3D
var _fire_t := 1.0
var _left := 6
var _see := false
var _see_t := 0.0
var _slow := 0.0
var _stuck := 0.0
var _round := 0.0
var _round_a := 0.0
var _home_t := 0.0
var shots := 0               # for tests
var struck := 0

func on_duty() -> bool:
	return doing != Do.DEAD

func _init() -> void:
	super()
	walk_speed = 1.5
	sprint_speed = RUN

func _reach_out() -> void:
	pass          # his hands are on the gun

func _prey_v() -> Vector3:
	return mod.get("_farmers").call("_moving", quarry) if is_instance_valid(quarry) else Vector3.ZERO

func _think(dt: float) -> void:
	if _cuffed(dt):
		return
	_talk_t -= dt
	_fire_t -= dt
	_see_t -= dt
	doing = Do.IDLE
	if not is_instance_valid(quarry):
		quarry = null
	if pilot and is_instance_valid(pilot):
		pilot.set("quarry", quarry)
	if at_wheel():
		_at_the_wheel(dt)
	else:
		_on_foot(dt)

func _at_the_wheel(dt: float) -> void:
	if not is_instance_valid(pilot) or not is_instance_valid(car):
		intent.move = Vector2.ZERO
		return
	intent.move = pilot.intent.move
	intent.jump = pilot.intent.jump
	intent.sprint = false
	var turn := 0.0
	if quarry:
		var l: Vector3 = car.to_local(quarry.global_position)
		turn = clampf(atan2(-l.x, -l.z), -1.3, 1.3)
	yaw = lerp_angle(yaw, turn, 1.0 - exp(-4.0 * dt))
	pitch = lerpf(pitch, 0.0, 1.0 - exp(-4.0 * dt))
	if quarry == null:
		_slow = 0.0
		pilot.halt = false
		return
	# He's got him: both of them stand, or he's on foot. Out of the car.
	var d := quarry.global_position.distance_to(global_position)
	var stands: bool = _prey_v().length() < 1.5
	pilot.halt = stands and d < 17.0
	_slow = _slow + dt if stands and d < 26.0 and (car as RigidBody3D).linear_velocity.length() < 1.2 else 0.0
	# Or his car's stuck and it isn't far.
	_stuck = _stuck + dt if stands and d < 70.0 and (car as RigidBody3D).linear_velocity.length() < 1.2 else 0.0
	if _slow > 0.7 or _stuck > 3.0:
		_slow = 0.0
		_stuck = 0.0
		pilot.halt = true
		car.call("server_set_seat", self, -1)
		_floored = true
		_fire_t = randf_range(1.0, 1.6)
		_say("notice")

func _on_foot(dt: float) -> void:
	intent.move = Vector2.ZERO
	intent.sprint = false
	if _act != Act.NONE:
		_act_end()
	var ride: bool = is_instance_valid(car) and is_instance_valid(pilot) and car.call("driver") == null and car.global_position.distance_to(global_position) < 90.0
	if quarry == null:
		_home_t += dt
		pitch = lerpf(pitch, 0.0, 1.0 - exp(-3.0 * dt))
		if ride and _home_t > 2.5:
			_back(dt)
		return
	_home_t = 0.0
	var his: Vector3 = quarry.call("eye_position_physics")
	var d := his.distance_to(eye_position_physics())
	if _see_t <= 0.0:
		_see_t = 0.3
		_see = d < FAR_SHOT + 6.0 and clear(his)
	# He drives off: back to the car and after him.
	if ride and (_prey_v().length() > 4.0 and d > 14.0 or d > 80.0):
		_back(dt)
		return
	if _see and d < FAR_SHOT:
		_turn_to(his)
		pitch = lerpf(pitch, clampf(asin((his.y - eye_position_physics().y) / maxf(d, 0.5)), -1.0, 1.0), 1.0 - exp(-8.0 * dt))
		if d > 13.0 and _fire_t > 0.35:
			_go_to(quarry.global_position, false)
		if _fire_t <= 0.0:
			_fire(his, d)
	else:
		pitch = lerpf(pitch, 0.0, 1.0 - exp(-3.0 * dt))
		_fire_t = maxf(_fire_t, 0.45)
		if d > 11.0:
			_go_to(quarry.global_position, true)
			_round = 0.0
		else:
			_go_round(dt)
	if _talk_t <= 0.0:
		_talk_t = randf_range(TALK_EVERY.x, TALK_EVERY.y)
		_say("chase")

# Something's between them and he's close: he walks round until he has a clear line.
func _go_round(dt: float) -> void:
	var out := (global_position - quarry.global_position) * Vector3(1, 0, 1)
	if _round <= 0.0:
		_round = 2.2
		_round_a = atan2(out.x, out.z) + (0.9 if get_instance_id() % 2 == 0 else -0.9)
	_round -= dt
	_go_to(quarry.global_position + Vector3(sin(_round_a), 0, cos(_round_a)) * 5.5, true)

func _back(_dt: float) -> void:
	var door: Vector3 = car.call("exit_position", 0)
	if door.distance_to(global_position) > 1.4:
		_go_to(door, true)
		return
	sit(car)
	pilot.halt = false

# ---------- shooting ----------

func gun_at() -> Vector3:
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	return global_position + Vector3.UP * (height - 0.22) + b * Vector3(0.05, 0.0, -0.75)

# Walls and bodywork stop a bullet. Glass doesn't, and he knows it.
func clear(to: Vector3) -> bool:
	return is_equal_approx(_reach(gun_at(), to), 1.0)

# How much of the way a bullet gets.
func _reach(from: Vector3, to: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var skip: Array[RID] = [get_rid()]
	var most := from.distance_to(to)
	var dir := (to - from) / maxf(most, 0.01)
	if quarry is CollisionObject3D:
		skip.append((quarry as CollisionObject3D).get_rid())
	var t := most
	for i in 5:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD | Layers.PROPS, skip))
		if hit.is_empty():
			break
		if hit.collider is RigidBody3D and (hit.collider as RigidBody3D).mass < 25.0:
			skip.append(hit.rid)
			continue
		t = from.distance_to(hit.position)
		break
	var f: Node = mod.call("guns")
	for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var c := (v as Node3D).global_position
		if Geometry3D.get_closest_point_to_segment(c, from, to).distance_to(c) > 5.0:
			continue
		if f and f.has_method("_seen_on"):
			var s: Dictionary = f.call("_seen_on", v, from, dir, most)
			t = minf(t, float(s.t) if s.man == null else INF)
		elif v.has_method("in_the_way") and v.call("in_the_way", from, to):
			t = minf(t, most * 0.8)
	# And no partition lets one through.
	for n: Node in get_tree().get_nodes_in_group(&"glovebox_shield"):
		var part: float = n.call("stops_shot", from, to)
		if part < 1.0:
			return minf(part, minf(t / most, 0.98))
	return 1.0 if t > most - 0.35 else t / most

func _fire(his: Vector3, d: float) -> void:
	_fire_t = EVERY * randf_range(0.9, 1.15)
	_left -= 1
	if _left <= 0:
		_left = 6
		_fire_t = 3.4
	shots += 1
	var from := gun_at()
	var fast := maxf(_prey_v().length(), Vector3((quarry as CharacterController).velocity.x, 0, (quarry as CharacterController).velocity.z).length() if quarry is CharacterController else 0.0)
	var chance := clampf(AIM * pow(10.0 / maxf(d, 3.0), 0.8), 0.0, 0.4) / (1.0 + fast / 5.0)
	var hits := randf() < chance
	var to := his + Vector3.DOWN * 0.15
	if not hits:
		var side := (to - from).normalized().cross(Vector3.UP).normalized()
		var a := randf() * TAU
		to += (side * cos(a) + Vector3.UP * sin(a) * 0.7) * randf_range(0.45, 0.6 + d * 0.06)
		to = from + (to - from).normalized() * (d + 40.0)
	var got := _reach(from, to)
	var dir := (to - from).normalized()
	var end := from.lerp(to, got)
	mod.call("bang", from, end)
	var f: Node = mod.call("guns")
	var glass := get_tree().current_scene.get_node_or_null(^"Glass")
	if glass:
		glass.call("strike", from, end, 1.0, 0.0)
	if hits and got > 0.99:
		struck += 1
		var needs := get_tree().current_scene.get_node_or_null(^"Needs")
		if needs:
			needs.call("hurt_peer", int(mod.call("peer_of", quarry)), HURT, "the police")
		if f:
			f.call("_hit_fx", f.get("HIT_FLESH"), end, dir, 0.6)
	elif f and got < 0.99:
		f.call("_mark_all", end, -dir, dir, 1.0)

func _wounded(damage: float, push: Vector3) -> void:
	super(damage, push)
	if doing != Do.DEAD:
		doing = Do.IDLE

func _flee_from(_p: Node3D) -> void:
	pass

# ---------- the end ----------

func _die(v: Vector3, decap := false, car_speed := 0.0) -> void:
	var first := doing != Do.DEAD and not remote
	var at := global_transform.translated_local(Vector3(0.4, 1.0, -0.4))
	if mode == Mode.SEATED and is_instance_valid(seat):
		at = seat.global_transform.translated_local(Vector3(0.45, -0.15, -0.05))       # beside him
	super(v, decap, car_speed)
	if not first or mod == null:
		return
	mod.call("officer_died", self)
	const GUN := "res://assets/items/pickupable/firearm/revolver/revolver.tscn"
	var sc := get_tree().current_scene
	if sc.has_method("new_item") and ResourceLoader.exists(GUN):
		var g := sc.call("new_item", GUN, "revolver", at) as RigidBody3D
		if g:
			var n := randi_range(1, 4)
			g.set_meta(&"fa_chambers", [n > 0, n > 1, n > 2, n > 3, false, false])
			var f: Node = mod.call("guns")
			if f and f.has_method("_send_state"):
				f.call("_send_state", g, true)
	var cuffs := get_node_or_null(^"/root/Glovebox/handcuffs")
	if cuffs and not has_meta(&"glovebox_cuffs"):       # those he wears himself fall off him anyway
		cuffs.call("drop", at.translated(Vector3.UP * 0.12))
