extends Node
# What the steering wheel does to your hands: the tyres pull it straight, more the faster you go, and it gets light when the front starts to
# slide. Bumps knock it, sand and gravel shake it, a crash hits it, and standing still it's heavy.

var mod: Node
var link: Node
var strength := 0.6          # the slider
var flip := false
var _push := 0.0
var _hit := 0.0
var _hit_way := 1.0
var _was := Vector3.ZERO
var _low := [0.0, 0.0]
var _car: Node

func _physics_process(dt: float) -> void:
	if link == null or not link.call("alive"):
		return
	var car := _mine()
	var spring := 0.10
	var damper := 0.10
	var shake := 0.0
	var hz := 30.0
	var push := 0.0
	if car != _car:
		_car = car
		_was = Vector3.ZERO
		_hit = 0.0
	if car:
		var b := car as RigidBody3D
		var fast := absf(float(car.call("forward_speed")))
		var side := b.global_basis.x.normalized()
		var pull := 0.0
		var slide := 0.0
		var on := 0
		var bump := 0.0
		var loose := 0.0
		for w: Variant in car.get("wheels"):
			if not is_instance_valid(w) or w.get("steers") != true:
				continue
			var left := (w as Node3D).position.x < 0.0
			var c := float(w.get("compression"))
			var i := 0 if left else 1
			bump += (c - float(_low[i])) / maxf(dt, 0.001) * (1.0 if left else -1.0)
			_low[i] = c
			if w.get("contact") != true:
				continue
			on += 1
			pull += (w.get("tyre_force") as Vector3).dot(side)
			slide = maxf(slide, float(w.get("slip")))
			loose = maxf(loose, { "sand": 0.8, "dirt": 0.7, "mud": 0.6, "gravel": 1.0, "grass": 0.45, "rock": 0.9 }.get(str(w.get("surface")), 0.0))
		if on > 0:
			# The road pushes the front to one side, and the wheel the other way. Sliding tyres have nothing left to push with.
			push = -clampf(pull / maxf(b.mass * 4.9, 1.0), -1.3, 1.3) * 0.75 * (1.0 - 0.75 * smoothstep(0.25, 1.1, slide))
			push += clampf(bump * 0.10, -0.35, 0.35) * smoothstep(2.0, 12.0, fast)
			spring = lerpf(0.05, 0.42, smoothstep(1.0, 30.0, fast)) * (1.0 - 0.6 * smoothstep(0.3, 1.2, slide))
			damper = lerpf(0.55, 0.12, smoothstep(0.0, 6.0, fast))
			shake = loose * 0.16 * smoothstep(1.5, 16.0, fast)
			hz = clampf(8.0 + fast * 1.3, 8.0, 55.0)
		else:
			spring = 0.04            # in the air it turns by itself
			damper = 0.05
		if car.get("engine_on") == true and shake < 0.02:
			shake = 0.018
			hz = 24.0
		var jump := (b.linear_velocity - _was).length() if _was != Vector3.ZERO else 0.0
		if jump > 2.5 and jump < 60.0:
			_hit = 0.22
			_hit_way = signf((b.linear_velocity - _was).dot(side)) if absf((b.linear_velocity - _was).dot(side)) > 0.4 else (1.0 if randf() < 0.5 else -1.0)
		_was = b.linear_velocity
	if _hit > 0.0:
		_hit -= dt
		push += _hit_way * (1.0 if fmod(_hit, 0.09) > 0.045 else -1.0)
	# Turned further than the car's wheels go, it stops you.
	var over := absf(float(mod.call("turned"))) - 1.0
	_push = lerpf(_push, push, 1.0 - exp(-dt * 28.0))
	var all := _push * strength
	if over > 0.0:
		all -= signf(float(mod.call("turned"))) * clampf(over * 7.0, 0.0, 1.0)
	link.set("push", clampf(-all if flip else all, -1.0, 1.0))
	link.set("spring", spring * minf(strength * 1.4, 1.0))
	link.set("damper", damper * minf(strength * 1.4, 1.0))
	link.set("shake", shake * strength)
	link.set("shake_hz", hz)

# The car whose wheel you have in your hands.
func _mine() -> Node:
	if get_tree().paused:
		return null
	for p in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") == true:
			continue
		var n: Variant = p.get("seat")
		while n is Node and not n is Vehicle:
			n = (n as Node).get_parent()
		if n is Vehicle and n.call("driver") == p and not "collective" in n:
			return n
	return null
