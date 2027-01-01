extends Node
# What you hold in your seat stays inside. The game lets it go through the car you sit in. Here it comes closer to you
# where the wall is. Nothing bumps, so it doesn't get caught behind a seat and it works as well in the air.

const NEAR := 0.3

var heli: RigidBody3D
var _it: Node
var _of: RigidBody3D         # what's held
var _want := Vector3.ZERO    # where you want it, seen from your eyes
var _set := Vector3.ZERO
var _points := PackedVector3Array()

func _ready() -> void:
	process_physics_priority = 1000

func _me() -> Node:
	for p in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true and is_instance_valid(p.get("seat")) and (p.get("seat") as Node).get("vehicle") == heli:
			return p
	return null

func _physics_process(dt: float) -> void:
	if Engine.get_physics_frames() % 15 == 0 or _it == null or not is_instance_valid(_it):
		var me := _me() if is_instance_valid(heli) else null
		_it = me.get_node_or_null(^"Interactor") if me else null
	if _it == null:
		_forget()
		return
	var b := _it.get("held") as RigidBody3D
	if b == null or b is Vehicle or _it.get("_seated_exc") != heli or b.freeze or b.collision_mask == 0 or b.has_meta(&"held_through"):
		_forget()
		return
	if b != _of:
		_forget()
		_of = b
		_want = Vector3((_it.get("_hold_offset") as Vector2).x, (_it.get("_hold_offset") as Vector2).y, -float(_it.get("_seat_hold")))
		_set = _want
		_measure()
	var me: Node = _it.get("controller")
	var eye: Vector3 = me.call("eye_position_physics")
	_find_room(me, eye, dt)

func _forget() -> void:
	if _of == null:
		return
	if is_instance_valid(_of) and _it and is_instance_valid(_it) and _it.get("held") == _of:
		_it.set("_hold_offset", Vector2(_want.x, _want.y))
		_it.set("_seat_hold", -_want.z)
	_of = null

# Its corners and the middles of its sides.
func _measure() -> void:
	_points.clear()
	var box := AABB()
	var first := true
	for c in _of.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape and not (c as CollisionShape3D).disabled:
			var a: AABB = (c as Node3D).transform * PhysicsUtil.shape_aabb((c as CollisionShape3D).shape)
			box = a if first else box.merge(a)
			first = false
	var m := box.get_center()
	_points.append(m)
	for i in 8:
		_points.append(m + (box.get_endpoint(i) - m) * 0.97)
	for i in 3:
		for s: float in [-1.0, 1.0]:
			var q := Vector3.ZERO
			q[i] = box.size[i] * 0.485 * s
			_points.append(m + q)

# How deep this point of it is in the wall, and which way is out. The seats don't count, those you can reach over.
func _in_wall(from: Vector3, to: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(from, to, Layers.VEHICLES, [_of.get_rid()])
	var hit := heli.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.collider != heli:
		return Vector3.ZERO
	var n: Vector3 = hit.normal
	if n.dot(to - from) > 0.0 or n == Vector3.ZERO:
		n = (from - to).normalized()
	return n * maxf(((hit.position as Vector3) - to).dot(n), 0.005)

# The nearest place to where you want it that's all inside.
func _find_room(me: Node, eye: Vector3, dt: float) -> void:
	var now := Vector3((_it.get("_hold_offset") as Vector2).x, (_it.get("_hold_offset") as Vector2).y, -float(_it.get("_seat_hold")))
	if not now.is_equal_approx(_set):      # the mouse wheel, or you move it
		_want += now - _set
		_want.z = clampf(_want.z, -1.1, -NEAR)
	var view: Basis = me.call("carry_basis_physics")
	var look := (_it.call("hold_frame", _of) as Basis) * (_it.get("_rel_basis") as Basis)
	var back := look * (_it.get("_hold_point") as Vector3)
	var at := eye + view * _want - back
	var best := at
	var least := INF
	for i in 10:
		var most := Vector3.ZERO
		for p in _points:
			var w := _in_wall(eye, at + look * p)
			if w.length_squared() > most.length_squared():
				most = w
		var deep := most.length()
		if deep < least:
			least = deep
			best = at
		if deep < 0.01:
			break
		at += most + most.normalized() * 0.004
	_set = now.move_toward(view.inverse() * (best + back - eye), 5.0 * dt)
	_it.set("_hold_offset", Vector2(_set.x, _set.y))
	_it.set("_seat_hold", -_set.z)
