extends "res://addons/tld_items/tld_firearm.gd"
# The game's guns, also while they're carried loosely.

const Hold := preload("hold.gd")

static var loose_on := true
const KICK := 1.6        # how hard a shot throws the gun back in your hands, for each kilogram

func _loose() -> RigidBody3D:
	var it := _interactor()
	if not loose_on or it == null or not is_instance_valid(it.held) or it.held_mode != Interactor.CarryMode.PHYSICS or it.held.has_meta(&"climb_hidden"):
		return null
	return it.held if kind_of(it.held) != "" else null

func _held() -> RigidBody3D:
	var b := super()
	return b if b else _loose()

# Where it's carried is up to the player, so it isn't put in shooting position. The hands do go where they belong on it.
func _pose(b: RigidBody3D, dt: float) -> void:
	if b != _loose():
		super(b, dt)
	elif Hold.can(self, b):
		_hands(b, _grip(b, "RHPos", Vector3.ZERO))

# Backwards along the barrel, which is how the game asks for it.
func cam_fwd() -> Vector3:
	var b := _loose()
	return b.global_basis.z.normalized() if b else super()

func _ray(b: RigidBody3D, from: Vector3, dir: Vector3, energy: float, first: bool) -> void:
	var cam := get_viewport().get_camera_3d()
	if b == _loose() and cam:
		dir = (b.global_basis.orthonormalized() * (cam.global_basis.orthonormalized().inverse() * dir)).normalized()
		var g := _root(b)
		var muzzle := g.get_node_or_null(NodePath(str(_w(b).muzzle))) as Node3D if g else null
		from = muzzle.global_position if muzzle else b.global_position
		if first:
			b.apply_impulse(-dir * b.mass * KICK, from - b.global_position)
	var car := _my_car()
	if car:
		from = _out_of(car, b, from, dir)
	super(b, from, dir, energy, first)

# ---------- shooting from inside your own car ----------
# The game shoves whatever a bullet hits, very hard. From inside that was your own car: it took off. A bullet can't push
# the car it was fired in, and it does go out through a window.

func _my_car() -> Node3D:
	if player == null:
		return null
	var seat: Variant = player.get("seat")
	var v: Variant = seat.get("vehicle") if is_instance_valid(seat) else null
	if not is_instance_valid(v) and player.has_method("standing_on"):
		v = player.call("standing_on")
	return _car_of(v) if is_instance_valid(v) else null

func _car_of(o: Variant) -> Node3D:
	var n := o as Node
	while n:
		if n.is_in_group(&"vehicle"):
			return n as Node3D
		n = n.get_parent()
	for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if o != null and is_same(v.get("ghost"), o):
			return v as Node3D
	return null

func _hit(o: Node, at: Vector3, normal: Vector3, dir: Vector3, energy: float) -> void:
	if o is RigidBody3D and o != null:
		var car := _my_car()
		if car and _car_of(o) == car and not o.has_method("shot") and not o.has_method("hurt"):
			_hit_fx(HIT_HARD, at, dir, 0.0)
			return
	super(o, at, normal, dir, energy)

const OUT := 3.5
static var _tris := {}

# Where the shot leaves the car, when there's only glass or air in the way. Otherwise where it began.
func _out_of(car: Node3D, b: RigidBody3D, from: Vector3, dir: Vector3) -> Vector3:
	if not SEATED.along(player, from, from + dir * OUT, true).is_empty():
		return from      # somebody sits there
	var glass := get_tree().current_scene.get_node_or_null(^"Glass")
	var pane := {}
	if glass and glass.has_method("_find"):
		pane = glass.call("_find", from, from + dir * OUT)
		if not pane.is_empty() and not car.is_ancestor_of(pane.mi):
			pane = {}
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or not m.is_visible_in_tree() or b.is_ancestor_of(m) or player.is_ancestor_of(m):
			continue
		var inv := m.global_transform.affine_inverse()
		var a := inv * from
		var z := inv * (from + dir * OUT)
		if not m.mesh.get_aabb().grow(0.01).intersects_segment(a, z):
			continue
		if not _tris.has(m.mesh):
			_tris[m.mesh] = m.mesh.generate_triangle_mesh()
		var t := _tris[m.mesh] as TriangleMesh
		var step := a
		for i in 6:
			var hit := t.intersect_segment(step, z) if t else {}
			if hit.is_empty():
				break
			if pane.is_empty() or (m.global_transform * (hit.position as Vector3)).distance_to(pane.at) > 0.05:
				return from      # metal
			step = (hit.position as Vector3) + (z - a).normalized() * 0.004
	# Past the car's own shape, which doesn't have holes where the windows are.
	var out := from
	var space := player.get_world_3d().direct_space_state
	for i in 12:
		var q := PhysicsRayQueryParameters3D.create(out, from + dir * OUT, Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CHARACTERS, [b.get_rid(), (player as CollisionObject3D).get_rid()])
		var hit := space.intersect_ray(q)
		if hit.is_empty() or _car_of(hit.collider) != car:
			break
		out = (hit.position as Vector3) + dir * 0.02
	if not pane.is_empty():
		glass.call("strike", from, (pane.at as Vector3) + dir * 0.03, 1.0)
		if from.distance_to(out) < from.distance_to(pane.at):
			out = (pane.at as Vector3) + dir * 0.03
	return out
