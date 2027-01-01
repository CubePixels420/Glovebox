extends "res://addons/alapok_menu/dev_tools.gd"
# The game's undo makes a new thing of the same kind. This one brings back the one that was deleted: a car with all its parts, paint,
# fuel and mods, and everything that lay in it or on it, each in its place. What was deleted by holding the key comes back together.
# In multiplayer the host keeps what's been deleted, because he's the one who can put it back.

const Things := preload("res://addons/tld_items/tld_things.gd")
const Keeper := preload("res://addons/tld_items/tld_item_keeper.gd")
const KEY := "glovebox_undo"
const TOGETHER := 600        # ms: deletes this close together are one
const KEPT := 24             # cars the host remembers for the others
const FAR := 45.0            # something further than this from where the car was has been taken by somebody
const ABOVE := 1.6
const NOT := [&"parked_in", &"parked_rel", &"carry_frozen", &"carried_by", &"carried_rel", &"thing", &"thing_new", &"spray_of", &"glovebox_size", &"tld_in_car", &"fa_fired_t", &"save_placed"]

var garage: Node
var gone := {}               # net id: what the host kept of a car or thing that's been deleted

# ---------- remembering ----------

func _host() -> bool:
	return garage != null and bool(garage.call("_host"))

func _online() -> bool:
	return garage != null and bool(garage.call("_online"))

func _world(p: Vector3) -> Vector3:
	return FloatingOrigin.to_world_of(get_tree().current_scene, p)

func _local(p: Vector3) -> Vector3:
	return FloatingOrigin.to_local_of(get_tree().current_scene, p)

func _entity(n: Node) -> Node:
	return get_node(^"/root/Net").call("entity_of", n)

func _remember_delete(n: Node) -> void:
	if not n is RigidBody3D or garage == null or get_tree().current_scene == null:
		super(n)
		return
	if not _host():
		var ent := _entity(n)
		if ent:
			_push_history({ kind = "delete", asked = int(ent.get("net_id")), ms = Time.get_ticks_msec() })
			garage.call("_net").call("send_big", 1, KEY, ["keep", int(ent.get("net_id"))])
		return
	var kept := keep(n as RigidBody3D)
	if kept.is_empty():
		super(n)
		return
	_push_history({ kind = "delete", kept = kept, ms = Time.get_ticks_msec() })

# Everything there is to know about it, and about what's on it.
func keep(n: RigidBody3D) -> Dictionary:
	if not n.is_in_group(&"vehicle"):
		var r := _record(n)
		if not r.is_empty():
			r.pos = _world(n.global_position)
			r.rot = n.global_basis.get_rotation_quaternion()
		return r
	if n.scene_file_path == "":
		return {}
	var at := str(get_tree().current_scene.get_path_to(n))
	var out := { car = garage.call("take", n), name = str(n.name), path = at, pos = _world(n.global_position), rot = n.global_basis.get_rotation_quaternion(), things = [], welds = {} }
	var ent := _entity(n)
	if ent and ent.get("spawn_data") is Dictionary:
		out.data = (ent.get("spawn_data") as Dictionary).duplicate(true)
	for b: RigidBody3D in on_it(n):
		var r := _record(b)
		if not r.is_empty():
			r.rel = n.global_transform.affine_inverse() * b.global_transform
			(out.things as Array).append(r)
	var torch := get_node_or_null(^"/root/Glovebox/weld-torch")
	var welds: Variant = torch.get("welds") if torch else null
	if welds is Dictionary:
		for a: String in welds:
			var on := str(welds[a][0])
			if on == at or on.begins_with(at + "/") or (out.things as Array).any(func(r: Dictionary) -> bool: return on == r.path):
				out.welds[a] = (welds[a] as Array).duplicate(true)
	return out

# What lies in a car, on its roof or in its bed, and what's parked on it.
func on_it(car: RigidBody3D) -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = []
	var box: AABB = car.get("_body_box") if car.get("_body_box") is AABB else AABB()
	if box.size == Vector3.ZERO:
		box = AABB(Vector3(-1.1, -0.5, -2.6), Vector3(2.2, 1.8, 5.2))
	box = box.grow(0.15)
	box.size.y += ABOVE
	var inv := car.global_transform.affine_inverse()
	var all: Array[Node] = get_tree().current_scene.get_children()
	var things := Things.of(car)
	if things:
		all.append_array(things.get_children())
	for x: Node in all:
		var b := x as RigidBody3D
		if b == null or b == car or b.is_queued_for_deletion() or b.is_in_group(&"player") or b.has_meta(&"carried_by") or b.has_meta(&"tld_slot_saved") or not b.is_visible_in_tree():
			continue
		var on: Variant = b.get_meta(&"parked_in") if b.has_meta(&"parked_in") else null
		if is_instance_valid(on):
			if is_same(on, car):
				out.append(b)
		elif box.has_point(inv * b.global_position):
			out.append(b)
	return out

func _record(b: RigidBody3D) -> Dictionary:
	var out := { path = str(get_tree().current_scene.get_path_to(b)), name = str(b.name) }
	if b.is_in_group(&"vehicle"):
		out.ride = true          # it's only lifted back. Deleted itself, it has an entry of its own
		return out
	var things := Things.of(b)
	if things and Things.is_thing(b) and b.get_parent() == things:
		var rec: Dictionary = ((things.call("record", b) as Array)[1] as Dictionary).duplicate(true)
		for k: String in ["c", "v", "w", "f", "z"]:
			rec.erase(k)
		out.thing = rec
		return out
	if b.scene_file_path == "":
		return {}
	out.scene = b.scene_file_path
	var d: Variant = b.get("data")
	if not d is Dictionary:
		var ent := _entity(b)
		d = ent.get("spawn_data") if ent else null
	out.data = _plain(d) if d is Dictionary else {}
	(out.data as Dictionary).erase("picker")
	if b.get("full") is bool:
		out.data.loaded = b.get("full")      # a rocket launcher's others learn it from here
	var parts := {}
	for n: Node in [b] + b.find_children("*", "", true, false):
		if n.is_in_group(&"saveable") and n.has_method("save_data") and n.has_method("load_data") and not n is SaveTransform:
			var at := str(b.get_path_to(n))
			var x: Variant = n.call("save_data") if not at.contains("@") else null
			if x is Dictionary and not (x as Dictionary).is_empty():
				parts[at] = (x as Dictionary).duplicate(true)
	out.parts = parts
	var metas := {}
	for m: StringName in b.get_meta_list():
		if not m in NOT and not str(m).begins_with("_") and _is_plain(b.get_meta(m)):
			metas[m] = b.get_meta(m)
	out.metas = metas
	return out

static func _is_plain(v: Variant) -> bool:
	if v is Object or v is Callable or v is Signal or v is RID:
		return false
	if v is Array:
		for x: Variant in v:
			if not _is_plain(x):
				return false
	if v is Dictionary:
		for x: Variant in v:
			if not _is_plain(x) or not _is_plain(v[x]):
				return false
	return true

static func _plain(d: Dictionary) -> Dictionary:
	var out := {}
	for k: Variant in d:
		if _is_plain(k) and _is_plain(d[k]):
			out[k] = d[k].duplicate(true) if d[k] is Dictionary or d[k] is Array else d[k]
	return out

# ---------- bringing it back ----------

func undo() -> String:
	if history.is_empty() or not history[-1].has("ms"):
		return super()
	var all := []
	var ids := []
	var ms := int(history[-1].ms)
	while not history.is_empty() and history[-1].has("ms") and ms - int(history[-1].ms) <= TOGETHER:
		var e: Dictionary = history.pop_back()
		ms = int(e.ms)
		if e.has("kept"):
			all.append(e.kept)
		else:
			ids.append(e.asked)
	if not ids.is_empty() and garage.call("_net"):
		garage.call("_net").call("send_big", 1, KEY, ["back", ids])
	if not all.is_empty():
		back(all)
	return "Undone: delete"

# The cars come first, because they know best where their things were.
func back(all: Array) -> void:
	var done := {}               # where it was: where it is now
	for k: Dictionary in all:
		if k.has("car"):
			_car_back(k, done)
	for k: Dictionary in all:
		if not k.has("car") and not done.has(k.path):
			_again(k, Transform3D(Basis(k.rot as Quaternion), _local(k.pos)), done)

# With "fresh" it's another car from the same record, so nothing in the world is taken for one of its things.
func _car_back(k: Dictionary, done: Dictionary, fresh := false) -> void:
	var sc := get_tree().current_scene as Node3D
	var xf := Transform3D(Basis(k.rot as Quaternion), _local(k.pos))
	var d: Dictionary = (k.car as Dictionary).duplicate(true)
	d.built = (k.get("data", {}) as Dictionary).merged(d.built, true)
	var car := garage.call("put", d, xf) as RigidBody3D
	if car == null:
		return
	if not fresh and not _online() and not sc.has_node(NodePath(str(k.name))):
		car.name = k.name          # its loose parts and its welds know it by that
	car.reset_physics_interpolation()
	var now := str(sc.get_path_to(car))
	done[k.path] = now
	var held := []
	for r: Dictionary in k.things:
		if done.has(r.path):
			continue
		var b := sc.get_node_or_null(NodePath(str(r.path))) as RigidBody3D if not fresh else null
		var at: Transform3D = xf * (r.rel as Transform3D)
		if b and not b.is_queued_for_deletion():
			if not _lies_about(b, xf.origin):
				continue
			done[r.path] = r.path
			for m: StringName in [&"parked_in", &"parked_rel", &"carry_frozen"]:
				if b.has_meta(m):
					b.remove_meta(m)
		elif r.has("ride"):
			continue
		else:
			if fresh and r.has("thing"):
				r = r.duplicate(true)
				r.thing.id = _new_id(str(r.thing.id))
			b = _again(r, at, done, k.path, now)
			if b == null:
				continue
		_stick(b, r, done)
		held.append([b, r.rel, b.collision_layer, b.collision_mask, b.freeze_mode])
		var ent := _entity(b)
		if _online() and ent and int(ent.get("owner_peer")) != 1:
			get_node(^"/root/Net").call("set_entity_owner", int(ent.get("net_id")), 1)
		b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		b.freeze = true
		b.collision_layer = 0
		b.collision_mask = 0
		b.global_transform = at
		b.reset_physics_interpolation()
	_settle(car, held, k, done)

# They hang in their places until the car stands there with everything on it. Then they're let go.
func _settle(car: RigidBody3D, held: Array, k: Dictionary, done: Dictionary) -> void:
	var t := 0.0
	while t < 1.3:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if not is_instance_valid(car) or not car.is_inside_tree():
			break
		for h: Array in held:
			if is_instance_valid(h[0]):
				h[0].global_transform = car.global_transform * (h[1] as Transform3D)
	for h: Array in held:
		if not is_instance_valid(h[0]):
			continue
		var b := h[0] as RigidBody3D
		if b.has_meta(&"attached_to"):
			continue             # stuck on: it's held where it is, and would only fight with the car if it were let go
		b.collision_layer = h[2]
		b.collision_mask = h[3]
		b.freeze_mode = h[4]
		b.freeze = false
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		b.sleeping = false
	var torch := get_node_or_null(^"/root/Glovebox/weld-torch")
	if torch and is_instance_valid(car):
		for a: String in k.welds:
			torch.call("_put", str(done.get(a, a)), _moved(str(k.welds[a][0]), done), k.welds[a][1])

# What was stuck to something that's called differently now, like a box on top of another one, looks for it by its new name.
func _stick(b: RigidBody3D, r: Dictionary, done: Dictionary) -> void:
	var a := b.get_node_or_null(^"Attachable")
	var d: Variant = (r.get("parts", {}) as Dictionary).get("Attachable")
	if a == null or not d is Dictionary or not done.has(str((d as Dictionary).get("target", ""))):
		return
	var x := (d as Dictionary).duplicate(true)
	x.target = done[str(x.target)]
	a.call("load_data", x)

# Items are known by their names. A copy gets one of its own, in the same form.
func _new_id(was: String) -> String:
	var things := Things.of(get_tree().current_scene)
	var made := RegEx.create_from_string("^(.+)_m\\d+_\\d+_\\d+$").search(was)
	if made and things:
		return str(things.call("new_id", made.get_string(1)))
	var out := was
	while things and things.has_node(NodePath(out)):
		var loot := RegEx.create_from_string("^(.+_)\\d{10}$").search(was)
		out = loot.get_string(1) + str(randi_range(1000000000, 2147483000)) if loot else str(things.call("new_id", was))
	return out

static func _moved(p: String, done: Dictionary) -> String:
	for was: String in done:
		if p == was or p.begins_with(was + "/"):
			return str(done[was]) + p.substr(was.length())
	return p

# Still lying about where the car was, and not in somebody's hands, pocket or car.
func _lies_about(b: RigidBody3D, at: Vector3) -> bool:
	if b.has_meta(&"carried_by") or b.has_meta(&"tld_slot_saved") or not b.is_visible_in_tree() or b.global_position.distance_to(at) > FAR:
		return false
	var on: Variant = b.get_meta(&"parked_in") if b.has_meta(&"parked_in") else null
	return not is_instance_valid(on) or (on as Node).is_queued_for_deletion()

# One that's gone, made again.
func _again(r: Dictionary, at: Transform3D, done: Dictionary, was := "", now := "") -> RigidBody3D:
	var sc := get_tree().current_scene as Node3D
	var b: RigidBody3D = null
	if r.has("thing"):
		var things := Things.of(sc)
		if things == null:
			return null
		var rec: Dictionary = (r.thing as Dictionary).duplicate(true)
		var sq: Array = things.call("square_of", at.origin)
		rec.p = sq[1]
		rec.q = at.basis.orthonormalized().get_rotation_quaternion()
		b = things.call("_make", sq[0], rec) as RigidBody3D
		if b:
			(things.get("_held") as Dictionary).erase(b)
			b.freeze = false
	elif r.has("scene") and ResourceLoader.exists(r.scene):
		b = _new_one(r, at, _renamed((r.data as Dictionary).duplicate(true), was, now))
		if b:
			_fill(b, r, at, was, now)
	if b:
		b.global_transform = Transform3D(at.basis.orthonormalized().scaled(b.global_basis.get_scale()), at.origin)
		b.reset_physics_interpolation()
		done[r.path] = str(sc.get_path_to(b))
	return b

func _new_one(r: Dictionary, at: Transform3D, data: Dictionary) -> RigidBody3D:
	if _online():
		return get_node(^"/root/Net").call("spawn", r.scene, at, 1, data) as RigidBody3D
	var sc := get_tree().current_scene
	var n := (load(r.scene) as PackedScene).instantiate()
	if n.has_method("setup"):
		n.call("setup", data)
	elif n.has_method("net_spawned") and not data.is_empty():
		n.call("net_spawned", data)
	var want := str(r.name)
	var i := 2
	while sc.has_node(NodePath(want)):
		want = "%s_%d" % [r.name, i]
		i += 1
	n.name = want
	sc.add_child(n)
	return n as RigidBody3D

func _fill(b: RigidBody3D, r: Dictionary, at: Transform3D, was: String, now: String) -> void:
	b.add_to_group(SPAWNED_GROUP)
	for m: StringName in r.metas:
		b.set_meta(m, r.metas[m])
	for p: String in r.parts:
		var n: Node = b if p == "." else b.get_node_or_null(NodePath(p))
		if n == null or not n.has_method("load_data"):
			continue
		var x: Dictionary = _renamed((r.parts[p] as Dictionary).duplicate(true), was, now)
		if n == b and x.has("position"):
			x.position = _world(at.origin)
			x.rotation = at.basis.get_rotation_quaternion()
			x.velocity = Vector3.ZERO
		n.call("load_data", x)
	var keeper := get_tree().current_scene.get_node_or_null(^"ItemKeeper")
	var state := {}
	for m: StringName in Keeper.KEEP:
		if (r.metas as Dictionary).has(m):
			state[str(m)] = r.metas[m]
	if keeper and not state.is_empty():
		keeper.call("_apply", b, state)

# A part knows its car by name, and the car may have another one now.
static func _renamed(v: Variant, was: String, now: String) -> Variant:
	if was == "" or was == now:
		return v
	if v is Dictionary:
		for k: Variant in v:
			v[k] = _renamed(v[k], was, now)
	elif v is Array and not (v as Array).is_typed():
		for i in (v as Array).size():
			v[i] = _renamed(v[i], was, now)
	elif v is String and (v == was or (v as String).begins_with(was + "/")):
		return now + (v as String).substr(was.length())
	return v

# ---------- others in the game ----------

# The delete can overtake the message about it, so the host also looks at a car as it goes away.
func going(n: RigidBody3D) -> void:
	var sc := get_tree().current_scene
	if not _host() or not _online() or not n.is_queued_for_deletion() or sc == null or sc.is_queued_for_deletion():
		return
	var ent := _entity(n)
	if ent and not gone.has(int(ent.get("net_id"))):
		note(int(ent.get("net_id")), n)

func note(id: int, n: RigidBody3D) -> void:
	var k := keep(n)
	if k.is_empty():
		return
	gone[id] = k
	while gone.size() > KEPT * 3:
		gone.erase(gone.keys()[0])

func heard(sender: int, v: Variant) -> void:
	if not _host() or not v is Array or v.size() != 2 or not v[0] is String:
		return
	var rights: Node = garage.get("glovebox").get_node_or_null("Rights")
	if rights == null or not bool(rights.call("lets", sender, "spawn")):
		return
	if v[0] == "keep" and v[1] is int:
		var ent: Variant = (get_node(^"/root/Net").get("entities") as Dictionary).get(v[1])
		var b: Variant = ent.get("body") if is_instance_valid(ent) else null
		if is_instance_valid(b) and b is RigidBody3D and int(ent.get("player_peer")) == 0:
			note(v[1], b)
	elif v[0] == "back" and v[1] is Array:
		var all := []
		for id: Variant in (v[1] as Array).slice(0, 60):
			if gone.has(id):
				all.append(gone[id])
				gone.erase(id)
		back(all)
