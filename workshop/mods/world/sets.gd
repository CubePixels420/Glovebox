extends "res://addons/tld_items/tld_buildings.gd"
# The game places buildings along the road in slots. This only changes how far apart the slots are.

static var often := { Buildings = 1.0, Others = 1.0 }
const OTHERS := [&"Towers", &"WaterTowers", &"Shacks"]

func _often() -> float:
	if name == &"Buildings":
		return often.Buildings
	return often.Others if name in OTHERS else 1.0

func _spacing() -> float:
	var k := _often()
	return super() / k if k > 0.0 else super()

func _seg0(j: int) -> int:
	if is_equal_approx(_often(), 1.0):
		return super(j)
	return roundi(float(j) * _spacing()) if name == &"Buildings" else roundi((float(j) + 0.5) * _spacing())

# Slots that are close together may move about less, so they never meet.
func _seg_first(j: int) -> int:
	if _often() <= 1.0:
		return super(j)
	return _seg0(j) + roundi((_rand(j, 2) * 2.0 - 1.0) * minf(JITTER, _spacing() * 0.3))

func _crowded() -> bool:
	return name in OTHERS and (often.Buildings > 1.0 or often.Others > 1.0)

func _near_slots(seg: int) -> Array:
	var b := get_parent().get_node_or_null(^"Buildings") if get_parent() else null
	if b == null or often.Buildings <= 0.0:
		return []
	var j0 := roundi(float(seg) / float(b.call("_spacing")))
	return range(j0 - 1, j0 + 2).filter(func(n: int) -> bool: return n != 0)

func _place_ready(j: int) -> bool:
	if not super(j):
		return false
	if _crowded():
		for n: int in _near_slots(_segment_of(j)):
			if not bool(get_node(^"../Buildings").call("_place_ready", n)):
				return false
	return true

# Slots the game would leave empty. Ours: all of them at 0, and shacks or towers that would stand in a building.
func _at_junction(j: int) -> bool:
	if _often() <= 0.0 or super(j):
		return true
	if _crowded():
		var seg := _segment_of(j)
		for n: int in _near_slots(seg):
			if absi(int(get_node(^"../Buildings").call("_segment_of", n)) - seg) <= 1:
				return true
	return false

# ---------- things from the mods, out in the world ----------

const OURS := 900000000
const NEAR_US := 150.0
const FAR_US := 450.0

static var amount := 1.0        # 0: none, 1: as often as the game's own
static var cars: Array = []     # [scene, fits in a garage]
static var finds: Array = []    # [how likely, [things to put down], big]
static var keep: Array = []     # so the cars are only read from disk once

var _lying := {}                # building: [[node, where it was put], ...]
var _look_t := 0.0

# The game has 22 cars, so ours get a little help: each is twice as likely as one of those.
func _car_pick(j: int, k: int) -> String:
	var p := super(j, k)
	if p == "" or p.ends_with(FORKLIFT) or amount <= 0.0:
		return p
	var garage := k >= 310 and k < 330
	var ours := cars.filter(func(c: Array) -> bool: return bool(c[1]) or not garage)
	var share := ours.size() * amount * 2.0
	var r := _rand(j, k + 3000) * (_car_list.size() + share)
	return p if r >= share else str(ours[int(r / share * ours.size()) % ours.size()][0])

func _process(dt: float) -> void:
	super(dt)
	_look_t -= dt
	if _look_t > 0.0:
		return
	_look_t = 0.7
	var net := get_node_or_null(^"/root/Net")
	if finds.is_empty() or net and net.call("is_online") and not net.call("is_server"):
		return
	var who := _viewers()
	for j: int in _built:
		var b: Variant = _built[j]
		if not is_instance_valid(b) or not (b as Node).has_meta(&"up"):
			continue
		var d := INF
		for v in who:
			d = minf(d, v.global_position.distance_to((b as Node3D).global_position))
		if d < NEAR_US and not _lying.has(j):
			_lying[j] = _lay_out(j, b)
		elif d > FAR_US and _lying.has(j):
			_pick_up(j)

# What nobody touched goes away with the building, and it's back when somebody comes by again.
func _pick_up(j: int) -> void:
	var left := 0
	var had: Array = _lying[j]
	for e: Array in had:
		var n: Variant = e[0]
		if is_instance_valid(n) and (n as Node3D).is_inside_tree() and not (n as Node).has_meta(&"carried_by") and FloatingOrigin.to_world_of(self, (n as Node3D).global_position).distance_to(e[1]) < 1.0:
			var net := get_node_or_null(^"/root/Net")
			var ent: Node = net.call("entity_of", n) if net else null
			if net and net.call("is_online") and ent:
				net.call("despawn", int(ent.get("net_id")))
			else:
				(n as Node).queue_free()
		else:
			left += 1
	_lying.erase(j)
	if left == 0:
		_cars_done.erase(OURS + j)

func _find_for(j: int, i: int) -> Array:
	if _rand(j, 8000 + i) >= [0.6, 0.25][i] * amount:
		return []
	var total := 0.0
	for f: Array in finds:
		total += float(f[0])
	var r := _rand(j, 8010 + i) * total
	for f: Array in finds:
		r -= float(f[0])
		if r < 0.0:
			return f
	return []

func _lay_out(j: int, b: Node3D) -> Array:
	var out := []
	if _cars_done.has(OURS + j):
		return out
	for i in 2:
		var f := _find_for(j, i)
		if f.is_empty():
			continue
		var all: Array = f[1]
		var spots := _outside(j, b, all.size(), i) if f[2] else _shelves(j, b, all.size(), i)
		for n in mini(all.size(), spots.size()):
			var made := _make_ours(all[n], spots[n])
			if made:
				out.append([made, FloatingOrigin.to_world_of(self, (spots[n] as Transform3D).origin)])
	if not out.is_empty():
		_cars_done[OURS + j] = true
	return out

func _make_ours(what: Variant, xf: Transform3D) -> Node3D:
	if what is Callable:
		what = (what as Callable).call()
	var data := {}
	if what is Dictionary:
		data = (what.get("data", {}) as Dictionary).duplicate(true)
		what = what.scene
	if what is String:
		what = load(what) if ResourceLoader.exists(what) else null
	if not what is PackedScene:
		return null
	var net := get_node_or_null(^"/root/Net")
	if net and net.call("is_online"):
		return net.call("spawn", (what as PackedScene).resource_path, xf, 1, data) as Node3D
	var n := (what as PackedScene).instantiate() as Node3D
	if n.has_method("setup"):
		n.call("setup", data)
	var home := get_tree().current_scene
	var base := str(n.name)
	var k := 2
	while home.has_node(NodePath(str(n.name))):
		n.name = "%s_%d" % [base, k]
		k += 1
	home.add_child(n)
	n.global_transform = xf
	n.reset_physics_interpolation()
	return n

# Small things lie where the game puts its own loot, in the places it left empty.
func _shelves(j: int, b: Node3D, count: int, i: int) -> Array:
	var used := {}
	for e: Array in _loot_plan(j):
		used[str(e[0])] = true
	var keys: Array = (_spawns.get(_kind(j), {}) as Dictionary).keys().filter(func(p: String) -> bool: return not used.has(p) and b.get_node_or_null(NodePath(p)) is Node3D)
	keys.sort()
	var out := []
	while out.size() < count and not keys.is_empty():
		var n := int(_rand(j, 8100 + i * 50 + out.size() + keys.size()) * keys.size()) % keys.size()
		var spot := b.get_node(NodePath(keys[n])) as Node3D
		keys.remove_at(n)
		if _room(b, spot.global_position + Vector3.UP * 0.16, Vector3(0.16, 0.2, 0.16)):
			out.append(Transform3D(Basis(Vector3.UP, _rand(j, 8200 + out.size()) * TAU), spot.global_position + Vector3.UP * 0.08))
	return out if out.size() == count else _outside(j, b, count, i)

# Big things lie outside, next to each other by the wall.
func _outside(j: int, b: Node3D, count: int, i: int) -> Array:
	var box := _box(b)
	if box.size.length() < 2.0:
		return []
	var space := b.get_world_3d().direct_space_state
	for t in 40:
		var side := int(_rand(j, 8300 + i * 100 + t) * 4.0) % 4
		var along := _rand(j, 8301 + i * 100 + t * 3) * 0.8 + 0.1
		var out_by := 1.0 + t * 0.12
		var at: Vector3
		if side < 2:
			at = Vector3(box.position.x - out_by if side == 0 else box.end.x + out_by, 0.0, lerpf(box.position.z, box.end.z, along))
		else:
			at = Vector3(lerpf(box.position.x, box.end.x, along), 0.0, box.position.z - out_by if side == 2 else box.end.z + out_by)
		var row := Vector3.BACK if side < 2 else Vector3.RIGHT
		var got := []
		for n in count:
			var p := b.to_global(at + row * n * 1.0)
			p.y = b.global_position.y
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.5, p + Vector3.DOWN * 6.0, Layers.WORLD))
			if hit.is_empty() or (hit.normal as Vector3).y < 0.85 or not _room(b, (hit.position as Vector3) + Vector3.UP * 0.65, Vector3(0.9, 0.9, 0.9)):
				break
			got.append(Transform3D(Basis(Vector3.UP, _rand(j, 8400 + n) * TAU), (hit.position as Vector3) + Vector3.UP * 0.45))
		if got.size() == count:
			return got
	return []

func _room(b: Node3D, at: Vector3, size: Vector3) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var s := BoxShape3D.new()
	s.size = size
	q.shape = s
	q.transform = Transform3D(Basis(), at)
	q.collision_mask = Layers.WORLD | Layers.PROPS | Layers.VEHICLES
	return b.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
