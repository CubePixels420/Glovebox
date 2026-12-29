extends Node
# The bunk over the cab. You climb up the wooden ladder and crawl around in there, however low it is.

const LOW := 0.56            # as low as somebody on all fours

var car: Node3D
var room: AABB
var way: AABB                # the upper part of the ladder
var _was := {}

func _ready() -> void:
	var l := Ladder.new()
	l.name = "BunkLadder"
	l.duck_from = -0.48      # head down before the ceiling
	l.top_push = 2.2
	l.top_hop = 1.2
	var c := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.34, 1.55, 0.42)
	c.shape = b
	l.add_child(c)
	l.position = car.at(0.62, 1.02, 1.50)
	car.add_child(l)
	var a: Vector3 = car.at(-1.12, 2.45, 2.05)
	room = AABB(a, Vector3(2.24, 0.85, 1.50))
	way = AABB(car.at(0.30, 1.30, 0.98), Vector3(0.64, 1.7, 0.75))

func _physics_process(_dt: float) -> void:
	var inv := car.global_transform.affine_inverse()
	for p: Node3D in get_tree().get_nodes_in_group(&"player"):
		if not p.get("crouch_height") is float:
			continue
		var at := inv * p.global_position
		var up_there: bool = p.get("seat") == null and (room.has_point(at) or int(p.get("mode")) == CharacterController.Mode.LADDER and way.has_point(at))
		if up_there != _was.has(p):
			if up_there:
				_was[p] = p.get("crouch_height")
				p.set("crouch_height", LOW)
			else:
				p.set("crouch_height", _was[p])
				_was.erase(p)
			if p.get("crouched") == true:
				p.call("_set_body_height", p.get("crouch_height"))
	for p: Variant in _was.keys():
		if not is_instance_valid(p):
			_was.erase(p)
	_help(_dt)

func _exit_tree() -> void:
	for p: Variant in _was:
		if is_instance_valid(p):
			p.set("crouch_height", _was[p])

var _in := 0.0
var _t := 0.0

# Whoever ends up inside the wood or the metal is put back in the aisle, instead of being stuck in there.
func _help(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.2
	for p: Node3D in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") == true:
			continue
		var at := car.global_transform.affine_inverse() * p.global_position
		if p.get("seat") != null or p.has_meta(&"grabbing") or absf(at.x) > 1.35 or absf(at.z) > 3.7 or at.y < -0.4 or at.y > 1.6 or car.global_basis.y.y < 0.7:
			_in = 0.0
			return
		var q := PhysicsShapeQueryParameters3D.new()
		var c := CapsuleShape3D.new()
		var h: float = p.call("current_height") if p.has_method("current_height") else 1.6
		c.radius = 0.17
		c.height = maxf(h - 0.25, 0.36)
		q.shape = c
		q.collision_mask = Layers.VEHICLES
		q.transform = Transform3D(Basis(), p.global_position + Vector3.UP * (h * 0.5 + 0.06))
		var stuck := false
		for hit in p.get_world_3d().direct_space_state.intersect_shape(q, 4):
			stuck = stuck or is_same(hit.collider, car)
		_in = _in + 0.2 if stuck else 0.0
		if _in >= 0.6:
			_in = 0.0
			var to: Vector3 = car.at(0.0, clampf(-at.z, -2.2, 0.9), 0.84)
			p.call("teleport", car.global_transform * to)
		return
