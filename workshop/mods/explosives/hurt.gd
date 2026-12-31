extends RefCounted
# What a blast does to everything around it. Each game only touches what it looks after itself.

const SCALE := [1.0, 1.35]
const REACH := [7.0, 9.0]
const WHY := ["a grenade", "a rocket"]
const WRECK := "res://addons/tld_items/tld_car_wreck.gd"
const CHARACTER := 170.0     # to a player who stands on it. He has a hundred
const LOTS := 28             # panes of glass, at most

var mod: Node
var tree: SceneTree
var space: PhysicsDirectSpaceState3D
var at: Vector3
var r: float
var p: float
var kind: int

func run(m: Node, which: int, where: Vector3) -> Dictionary:
	mod = m
	tree = m.get_tree()
	kind = which
	at = where
	r = REACH[kind]
	p = SCALE[kind]
	var sc := tree.current_scene as Node3D
	space = sc.get_world_3d().direct_space_state
	var out := { hurt = 0.0, creatures = 0, things = 0, cars = 0, parts = 0, glass = 0, tires = 0 }
	var host: bool = mod.call("host")
	var seen := {}
	var q := PhysicsShapeQueryParameters3D.new()
	var s := SphereShape3D.new()
	s.radius = r
	q.shape = s
	q.transform = Transform3D(Basis(), at)
	q.collision_mask = Layers.PROPS | Layers.CHARACTERS | Layers.INTERACT
	q.collide_with_areas = true
	var found: Array[Node] = []
	for h: Dictionary in space.intersect_shape(q, 160):
		found.append(h.collider as Node)
	for g: StringName in [&"tld_munkas", &"tld_wheelborg", &"tld_wasp"]:
		for n in tree.get_nodes_in_group(g):
			if n is Node3D and (n as Node3D).global_position.distance_to(at) < r + 1.0:
				found.append(n)
	var smash := sc.get_node_or_null(^"Breakables")
	for f: Node in found:
		var c := _creature(f)
		if c:
			if not seen.has(c):
				seen[c] = true
				out.creatures += int(_creature_hit(c))
			continue
		var b := f as RigidBody3D
		while b == null and f and f != sc:
			f = f.get_parent()
			b = f as RigidBody3D
		if b == null or seen.has(b) or b.is_in_group(&"vehicle"):
			continue
		seen[b] = true
		out.things += int(_thing_hit(b, smash, host))
	out.chain = _chain()
	out.hurt = _me(sc)
	for v in tree.get_nodes_in_group(&"vehicle"):
		if v is RigidBody3D and (v as Node3D).is_inside_tree() and not v.has_meta(&"tld_slot_saved"):
			_car(v as RigidBody3D, host, out)
			var crash := tree.root.get_node_or_null(^"Glovebox/crash")
			if crash and crash.has_method("blast"):
				crash.call("blast", v, at, r * 0.7)
			if v.has_method("blown"):
				v.call("blown", at, kind)
	if host:
		out.glass = _glass(sc)
	return out

# Whatever else can go off close by does, one after the other from here outwards: grenades with the pin in, thrown ones that are still
# counting, loose rockets, launchers with one in it, and rockets that fly past. A thick wall in between saves them.
const CHAIN := [6.0, 8.0]
func _chain() -> int:
	var n := 0
	for x: Node in tree.get_nodes_in_group(&"glovebox_explosive"):
		var b := x as RigidBody3D
		if b == null or b.is_queued_for_deletion() or b.has_meta(&"tld_slot_saved") or b.has_meta(&"tld_buried") or not b.has_method("lit") or b.get("full") == false or not mod.call("mine", b):
			continue
		var d := b.global_position.distance_to(at)
		if d > CHAIN[kind] or d > 1.5 and not _open(b.global_position + Vector3.UP * 0.05):
			continue
		var secs := 0.06 + d * 0.035 + randf_range(0.0, 0.12)
		var left: float = b.get("fuse")
		if left < 0.0 or left > secs:
			mod.call("light", b, secs)
			n += 1
	for f: Node in tree.get_nodes_in_group(&"glovebox_rocket"):
		if f.get("own") == true and float(f.get("_t")) > 0.12 and f.get("_done") == false and (f as Node3D).global_position.distance_to(at) < CHAIN[kind] * 0.7:
			f.call_deferred("_end", (f as Node3D).global_position)
			n += 1
	return n

func _k(d: float) -> float:
	return pow(clampf(1.0 - d / r, 0.0, 1.0), 1.3)

# A wall in between stops it.
func _open(to: Vector3, skip: Array[RID] = []) -> bool:
	for up: float in [0.25, 1.0]:
		var from := at + Vector3.UP * up
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD, skip)).is_empty() and space.intersect_ray(PhysicsRayQueryParameters3D.create(at, from, Layers.WORLD)).is_empty():
			return true
	return false

func _away(to: Vector3) -> Vector3:
	var d := to - at
	return d.normalized() if d.length() > 0.05 else Vector3.UP

static func _creature(n: Node) -> Node3D:
	while n and not n is Window:
		if n.is_in_group(&"player") or n.is_in_group(&"vehicle"):
			return null
		if n is Node3D and (n.has_method("hurt") or n.has_method("hurt_hp")):
			return n as Node3D
		n = n.get_parent()
	return null

func _creature_hit(c: Node3D) -> bool:
	if c.get("remote") == true or c.get("_remote") == true or not mod.call("mine", c):
		return false
	var mid: Vector3 = c.global_position + Vector3.UP * (0.9 if c is CharacterBody3D else 0.05)
	if c.has_method("eye_position_physics") and c.get("seat") != null:
		mid = c.call("eye_position_physics") - Vector3.UP * 0.35
	var k := _k(mid.distance_to(at))
	if k < 0.06 or not _open(mid):
		return false
	if c.get("seat") != null:
		k *= 0.75
	var push := (_away(mid) + Vector3.UP * 0.5) * 11.0 * k * p
	if c.has_method("_wounded") and c.has_method("_kill"):       # people: farmers and police
		if c.has_method("is_dead") and c.call("is_dead"):
			return false
		if k * p > 0.40:
			c.call("_kill", push, false)
		else:
			c.call("_wounded", 6.0 * k * p * 1.8, push)
	elif c.has_method("hurt_hp"):
		c.call("hurt_hp", 330.0 * k * p, push)
	else:
		c.call("hurt", 5.0 * k * p, push)
	return true

func _thing_hit(b: RigidBody3D, smash: Node, host: bool) -> bool:
	if b.has_meta(&"tld_slot_saved") or not b.visible:
		return false
	var k := _k(b.global_position.distance_to(at))
	if k <= 0.02 or not _open(b.global_position + Vector3.UP * 0.05):
		return false
	if b.has_meta(&"carried_by") or b.has_meta(&"tld_buried"):
		return false
	if smash and host and k > 0.28 and b.is_in_group(&"tld_breakable") and not b.has_meta(&"smashed"):
		smash.call("smash", b, _away(b.global_position) * 9.0 * k)
		return true
	if b.freeze or not mod.call("mine", b):
		return false
	var dv := minf(15.0 * k * p, 520.0 * k * p / maxf(b.mass, 1.0))
	b.sleeping = false
	b.apply_impulse((_away(b.global_position) + Vector3.UP * 0.45).normalized() * dv * b.mass, Vector3(randf_range(-1, 1), randf_range(-0.5, 0.5), randf_range(-1, 1)) * 0.06)
	return true

func _me(sc: Node) -> float:
	var who := mod.call("me") as Node3D
	var needs := sc.get_node_or_null(^"Needs")
	if who == null or needs == null or not needs.has_method("hurt"):
		return 0.0
	var eye: Vector3 = who.call("eye_position_physics") if who.has_method("eye_position_physics") else who.global_position + Vector3.UP * 1.6
	var seated: bool = who.get("seat") != null
	var mid := eye - Vector3.UP * (0.35 if seated else 0.65)
	var d := minf(mid.distance_to(at), eye.distance_to(at))
	if not seated:
		d = minf(d, who.global_position.distance_to(at) + 0.15)
	var k := _k(d)
	if k <= 0.01 or not _open(mid) and not _open(eye):
		return 0.0
	# Metal around you, or a car between you and it, takes half.
	if seated:
		k *= 0.5
	elif not space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.2, mid, Layers.VEHICLES)).is_empty():
		k *= 0.5
	var a := CHARACTER * k * p
	if a < 1.0:
		return 0.0
	var push := (_away(mid) + Vector3.UP * 0.35) * 9.0 * k * p
	var had: Variant = needs.get("_fling")
	needs.set("_fling", push)
	needs.call("hurt", a, "a helicopter crash" if _from_heli() else WHY[kind])
	needs.set("_fling", had if had != null else Vector3.ZERO)
	if not seated and "velocity" in who:
		who.set("velocity", (who.get("velocity") as Vector3) + push * 0.6)
	return a

static func box_of(car: Node3D) -> AABB:
	var b: Variant = car.get("_body_box")
	return b if b is AABB and (b as AABB).has_volume() else AABB(Vector3(-0.8, -0.3, -1.8), Vector3(1.6, 1.3, 3.6))

func _car(car: RigidBody3D, host: bool, out: Dictionary) -> void:
	if not mod.get("hurts_cars"):
		return
	var b := box_of(car)
	var l := car.global_transform.affine_inverse() * at
	var near := car.global_transform * l.clamp(b.position, b.end)
	var d := near.distance_to(at)
	if d > r:
		return
	var k := _k(d)
	if k < 0.03 or not _open(near.lerp(car.global_transform * b.get_center(), 0.3)):
		return
	out.cars += 1
	if not car.freeze and car.get("_remote") != true and mod.call("mine", car) and not car.has_meta(&"carried_by") and not car.has_meta(&"on_deck"):
		var mid := car.global_transform * b.get_center()
		var way := mid - at
		way.y = 0.0
		way = way.normalized() if way.length() > 0.2 else Vector3.ZERO
		var dv := clampf(3.4 * k * p * sqrt(1100.0 / maxf(car.mass, 150.0)), 0.0, 5.0)
		car.sleeping = false
		car.apply_impulse((way + Vector3.UP * 0.45).normalized() * dv * car.mass, (near - car.global_position) * 0.35)
	if not host:
		return
	var flats := mod.get_node_or_null(^"/root/Glovebox/flat-tires")
	for w: Variant in car.get("wheels") if car.get("wheels") is Array else []:
		if flats and is_instance_valid(w) and w.mounted and (w as Node3D).global_position.distance_to(at) < r * 0.36 and flats.call("pop", car, w):
			out.tires += 1
	_parts(car, k, out)

func _parts(car: RigidBody3D, k: float, out: Dictionary) -> void:
	var wreck: Variant = load(WRECK) if ResourceLoader.exists(WRECK) else null
	if wreck == null or not car.has_method("server_take_off") or not car.get("mounts") is Array:
		return
	var many := roundi(k * k * 5.0 * p + randf_range(-0.4, 0.4))
	if many < 1:
		return
	var mounts: Array = car.get("mounts")
	var list := []
	for i: int in wreck.call("parts_left", car):
		var d := (wreck.call("middle", mounts[i]) as Vector3).distance_to(at)
		if str(mounts[i].part_type).begins_with("glovebox_") or str(mounts[i].part_type).to_lower().contains("engine") or d > r * 0.62:
			continue
		list.append([d * randf_range(0.8, 1.25), i])
	list.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	for e: Array in list.slice(0, many):
		if not mounts[e[1]].mounted:
			continue
		var part := wreck.call("knock_off", car, e[1]) as RigidBody3D
		if part:
			out.parts += 1
			part.sleeping = false
			part.linear_velocity += (_away(part.global_position) + Vector3.UP * 0.5) * 7.0 * k * p

func _glass(sc: Node) -> int:
	var glass := sc.get_node_or_null(^"Glass")
	if glass == null or not glass.has_method("smash") or not glass.get("_meshes") is Array:
		return 0
	var far := r * 0.85
	var list := []
	for w: Variant in glass.get("_meshes"):
		var mi := (w as WeakRef).get_ref() as MeshInstance3D if w is WeakRef else null
		if mi == null or not mi.is_visible_in_tree():
			continue
		var b := mi.global_transform * (glass.call("_box", mi) as AABB)
		if at.clamp(b.position, b.end).distance_to(at) > far:
			continue
		if not mod.get("hurts_cars") and _in_car(mi):
			continue
		var panes: Array = glass.call("_islands_of", mi)
		for i in panes.size():
			var c := mi.global_transform * (panes[i].aabb as AABB).get_center()
			if c.distance_to(at) < far:
				list.append([c.distance_to(at), mi, i, c])
	list.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var n := 0
	for e: Array in list:
		if n >= LOTS:
			break
		if is_instance_valid(e[1]) and _open((e[3] as Vector3).lerp(at, 0.12)) and glass.call("smash", e[1], e[2], _away(e[3])):
			n += 1
	return n

static func _in_car(n: Node) -> bool:
	while n:
		if n.is_in_group(&"vehicle"):
			return true
		n = n.get_parent()
	return false

func _from_heli() -> bool:
	for v: Node in tree.get_nodes_in_group(&"vehicle"):
		if v is Node3D and v.scene_file_path.ends_with("heli.tscn") and (v.get("burnt") == true or v.get("broken") == true) and (v as Node3D).global_position.distance_to(at) < 5.0:
			return true
	return false
