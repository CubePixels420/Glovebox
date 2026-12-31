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
