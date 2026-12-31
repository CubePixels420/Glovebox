extends RefCounted
# Small things the carpet and the furniture both need: who holds it, and where on the ground the player points.

const FAR := 3.4

# The player on this computer.
static func me(from: Node) -> Node3D:
	for p in from.get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			return p as Node3D
	return null

static func hands(from: Node) -> Node:
	var p := me(from)
	return p.get_node_or_null(^"Interactor") if p else null

static func holds(thing: Node) -> bool:
	var it := hands(thing) if thing.is_inside_tree() else null
	return it != null and is_same(it.get("held"), thing)

# Carried by anybody, or in somebody's pockets.
static func carried(b: Node) -> bool:
	return b.has_meta(&"carried_by") or b.has_meta(&"held_by_other") or b.has_meta(&"tld_slot_saved")

static func ray(from: Node3D, a: Vector3, b: Vector3, mask: int, skip: Array[RID] = []) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, mask, skip)
	return from.get_world_3d().direct_space_state.intersect_ray(q)

# Something you could take that lies on the carpet close to where you look. You nearly never hit a cup or a can exactly, and then the
# carpet under it isn't what you meant.
const CLOSE := 0.24
static func on_it(from: Node3D, a: Vector3, dir: Vector3, hit: Vector3, skip: Array[RID]) -> Node:
	var it := hands(from)
	if it == null:
		return null
	var q := PhysicsShapeQueryParameters3D.new()
	var s := CapsuleShape3D.new()
	var long := minf(a.distance_to(hit), 0.9)
	s.radius = CLOSE
	s.height = maxf(long, CLOSE * 2.0 + 0.01)
	q.shape = s
	var up := -dir.normalized()
	var x := up.cross(Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT).normalized()
	q.transform = Transform3D(Basis(x, up, x.cross(up)), hit + up * (long * 0.5 - CLOSE * 0.5))
	q.collision_mask = Layers.PROPS | Layers.INTERACT
	q.exclude = skip
	var best: Node = null
	var near := INF
	for r: Dictionary in from.get_world_3d().direct_space_state.intersect_shape(q, 24):
		var b := r.collider as Node
		if b == null or b is Handle or b.is_in_group(&"glovebox_carpet") or b.is_in_group(&"vehicle") or not b is RigidBody3D or carried(b):
			continue
		var u: Node = it.call("_usable_from", b)
		if u == null:
			continue
		# How far its shape is from where you look, not its middle: a long thing counts all along.
		var c := (b as Node3D).global_position
		var along := maxf((c - a).dot(dir.normalized()), 0.0)
		var d := (c - a - dir.normalized() * along).length()
		if d < near:
			near = d
			best = u
	return best

# How high a car's floor is at a point of the carpet. Measured from the middle of the carpet and not from the point next to it: over a
# gap in the floor that one would drop through and never come up again. Where something stands on the floor, like a wheel arch or
# a seat, the carpet goes on level and disappears in it.
const RISE := 0.12
const DIP := 0.10
static func floor_in(from: Node3D, xf: Transform3D, inv: Transform3D, p: Vector3, mid: float, near: float, mask: int) -> float:
	# A ray right on the seam between two pieces of the floor finds nothing, so it's tried beside it too.
	for o: Vector2 in [Vector2.ZERO, Vector2(0.013, 0.007), Vector2(-0.011, -0.009)]:
		var hit := ray(from, xf * Vector3(p.x + o.x, mid + 0.45, p.z + o.y), xf * Vector3(p.x + o.x, mid - DIP, p.z + o.y), mask)
		if hit.is_empty():
			continue
		var y := (inv * (hit.position as Vector3)).y
		if y <= mid + RISE:
			# The slanting foot of a wheel arch isn't floor either.
			if y > mid + 0.03 and (hit.normal as Vector3).dot(xf.basis.y.normalized()) < 0.85:
				break
			return y
		hit = ray(from, xf * Vector3(p.x + o.x, mid + RISE, p.z + o.y), xf * Vector3(p.x + o.x, mid - DIP, p.z + o.y), mask)      # under a seat
		if not hit.is_empty() and (hit.normal as Vector3).dot(xf.basis.y) > 0.5:
			return (inv * (hit.position as Vector3)).y
	return near if absf(near - mid) < 0.04 else mid

# What a carpet can lie on: the ground and buildings, or the inside of a car.
static func floors(car: Node3D) -> int:
	return Layers.VEHICLE_CARGO if car else Layers.WORLD

# A driving car isn't quite where the physics has its floor. This takes a spot from the one to the other.
static func moved(car: Node3D) -> Transform3D:
	var c := car.get("cargo") as CollisionObject3D if car else null
	if c == null or not c.is_inside_tree():
		return Transform3D()
	var at: Transform3D = PhysicsServer3D.body_get_state(c.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM)
	return at * car.global_transform.affine_inverse()

# [spot on the ground, the way the player looks], or nothing.
static func aim(thing: RigidBody3D, mask: int, near := 1.1) -> Array:
	var p := me(thing)
	if p == null or not p.has_method("aim_ray"):
		return []
	var r: Array = p.call("aim_ray")
	var way := (r[1] as Vector3) * Vector3(1, 0, 1)
	if way.length() < 0.05:
		way = -p.global_basis.z * Vector3(1, 0, 1)
	way = way.normalized()
	var skip: Array[RID] = [thing.get_rid()]
	if p is CollisionObject3D:
		skip.append((p as CollisionObject3D).get_rid())
	var hit := ray(thing, r[0], (r[0] as Vector3) + (r[1] as Vector3) * FAR, mask, skip)
	if not hit.is_empty() and (hit.normal as Vector3).y > 0.6:
		return [hit.position, way]
	if not hit.is_empty() and absf((r[1] as Vector3).y) < 0.9 and (hit.position as Vector3).distance_to(r[0]) < near:
		return []                                    # a wall right in front
	var over := (r[0] as Vector3) + way * near
	hit = ray(thing, over, over + Vector3.DOWN * 3.5, mask, skip)
	return [hit.position, way] if not hit.is_empty() and (hit.normal as Vector3).y > 0.6 else []

static func pick_up(thing: RigidBody3D, by: Node) -> void:
	var it := by.get_node_or_null(^"Interactor") if by else null
	if it and it.get("held") == null and bool(it.call("_can_carry", thing)):
		it.call("pick_up", thing)

static func toast(text: String) -> void:
	Core.toast(str((load("res://addons/tld_items/tld_controls.gd") as GDScript).call("words", TranslationServer.translate(text))))

static var _told := {}
static func hint(key: String, text: String) -> void:
	if not _told.has(key):
		_told[key] = true
		toast(text)

static var _sounds := {}
static func noise(at: Node3D, what: String, pitch: float, db := 0.0) -> void:
	if not _sounds.has(what):
		_sounds[what] = AudioStreamOggVorbis.load_from_file("res://glovebox/mods/camping/%s.ogg" % what)
	if _sounds[what] == null:
		return
	var s := AudioStreamPlayer3D.new()
	s.stream = _sounds[what]
	s.pitch_scale = pitch
	s.volume_db = db
	s.unit_size = 4.0
	s.max_distance = 40.0
	if AudioServer.get_bus_index(&"Effects") >= 0:
		s.bus = &"Effects"
	at.add_child(s)
	s.finished.connect(s.queue_free)
	s.play()

# What you aim at instead of the thing itself, so the game shows both what E does and what F does. It's on a layer only the hand looks
# at, so nothing bumps into it. A body and not an area: an area would be picked before a cup that stands on the table.
class Handle extends StaticBody3D:
	var thing: Node
	func _init() -> void:
		collision_layer = Layers.INTERACT
		collision_mask = 0
	func on(yes: bool) -> void:
		var l := Layers.INTERACT if yes else 0
		if collision_layer != l:
			collision_layer = l
	func use_press(by: Node) -> void:
		thing.call("used", by)
	func use_release(by: Node, _tap: bool) -> void:
		thing.call("let_go", by)
	func can_interact(by: Node) -> bool:
		return bool(thing.call("can_use", by))
	func get_interact_text() -> String:
		return thing.call("use_text")
	func get_take_off_text(_by: Node = null) -> String:
		return thing.call("take_text")
	func take_off_press(by: Node) -> void:
		thing.call("taken", by)

# The game asks the thing in your hands what E does.
class Held extends Node:
	func _init() -> void:
		name = "Held"
	func held_use() -> bool:
		return get_parent().call("use_held")
