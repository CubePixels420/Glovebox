extends Node
# A propane torch that welds anything to anything: a chair on a roof, a barrel on a bumper, a couch on a door.
# The host keeps the list of welds. Everybody with Glovebox holds the things in place by that list, and the host's game
# tells the others where they are.

const DIR := "res://glovebox/mods/weld-torch/"
const SCENE := DIR + "torch.tscn"
const Weld := preload("weld.gd")
const VM := preload("res://addons/alapok_vehicle/vehicle_mount.gd")
const KEY := "glovebox_welds"
const ASK := "glovebox_weld?"
const MOST := 400

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name
var welds := {}              # path of the thing: [path of what it's on, place on it]
var from_save: Variant = null
var _world: Node = null
var _t := 0.0
var _heard := false
var _asked := 0.0
var _fx_model: Dictionary = {}

func _ready() -> void:
	var r := RigidBody3D.new()
	r.name = "WeldTorch"
	r.set_script(load(DIR + "torch.gd"))
	for k in r.get_children():
		r.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(r)
	r.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("Welding torch", SCENE, "Click a thing, then click where it goes. Scroll turns it, R turns it over, Shift keeps it where it is now. Right click cuts it loose. Works on moving cars, doors and lids too.", "Weapons")
	glovebox.items[-1]["picture"] = DIR + "torch.png"
	var saves := get_node_or_null(^"/root/Saves")
	if saves:
		saves.connect(&"collecting", func(extra: Dictionary) -> void:
			if not welds.is_empty() and _host():
				extra[KEY] = welds.duplicate(true))
		saves.connect(&"opening", func(extra: Dictionary) -> void: from_save = extra.get(KEY, {}))
	var net := _net()
	if net:
		net.connect(&"big_message", _message)
		net.connect(&"welcomed", func(peer: int) -> void:
			if _host():
				_tell(peer))

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	var n := _net()
	return n != null and bool(n.call("is_online"))

func _host() -> bool:
	return not _online() or bool(_net().call("is_server"))

# ---------- the list ----------

func weld(thing: Node3D, target: Node3D, place: Transform3D) -> void:
	var sc := get_tree().current_scene
	var a := str(sc.get_path_to(thing))
	var b := str(sc.get_path_to(target))
	if _host():
		_put(a, b, place)
	else:
		_net().call("send_big", 1, ASK, [a, b, place])

func cut(thing: Node3D) -> void:
	var a := str(get_tree().current_scene.get_path_to(thing))
	if _host():
		_put(a, "", Transform3D())
	else:
		_net().call("send_big", 1, ASK, [a, "", Transform3D()])

func _put(a: String, b: String, place: Transform3D) -> void:
	if b == "":
		if not welds.erase(a):
			return
	else:
		if not may(a, b) or not place.is_finite() or welds.size() >= MOST:
			return
		welds[a] = [b, place]
	_apply()
	_tell(0)

func may(a: String, b: String) -> bool:
	var sc := get_tree().current_scene
	var t := sc.get_node_or_null(NodePath(a))
	if a == b or not thing_ok(t) or not sc.get_node_or_null(NodePath(b)) is Node3D or b.begins_with(a + "/"):
		return false
	# Not onto something that hangs on it already.
	var on := b
	for i in 60:
		if on == a or on.begins_with(a + "/"):
			return false
		var up := ""
		for w: String in welds:
			if on == w or on.begins_with(w + "/"):
				up = str(welds[w][0])
		if up == "":
			break
		on = up
	return true

static func thing_ok(n: Node) -> bool:
	return n is RigidBody3D and n.is_inside_tree() and not n.is_in_group(&"vehicle") and not n.is_in_group(&"player") and not n.has_meta(&"tld_buried") and not n.has_meta(&"carried_by") and n.get_node_or_null(^"Skeleton") == null and (n as RigidBody3D).mass < 400.0

func _tell(peer: int) -> void:
	if _online() and _host():
		_net().call("send_big", peer, KEY, welds)

func _message(sender: int, kind: String, value: Variant) -> void:
	if kind == KEY and sender == 1 and not _host() and value is Dictionary:
		_heard = true
		var now := {}
		for k: Variant in value:
			var v: Variant = value[k]
			if k is String and v is Array and v.size() == 2 and v[0] is String and v[1] is Transform3D and (v[1] as Transform3D).is_finite() and now.size() < MOST:
				now[k] = v
		welds = now
		_apply()
	elif kind == ASK and _host() and value is Array:
		if value.is_empty():
			_tell(sender)
		elif value.size() == 3 and value[0] is String and value[1] is String and value[2] is Transform3D:
			_put(value[0], value[1], value[2])

# ---------- keeping things in place ----------

func _process(dt: float) -> void:
	var sc := get_tree().current_scene
	if sc != _world:
		_world = sc
		welds.clear()
		_heard = false
		if from_save is Dictionary and _host() and sc and sc.get_node_or_null(^"Needs") != null:
			_load(from_save)
			from_save = null
	if from_save is Dictionary and _host() and sc and sc.get_node_or_null(^"Needs") != null:
		_load(from_save)
		from_save = null
	_t -= dt
	if _t > 0.0 or sc == null:
		return
	_t = 0.5
	if not _host() and not _heard and _online():
		_asked -= 0.5
		if _asked <= 0.0:
			_asked = 6.0
			_net().call("send_big", 1, ASK, [])
	_apply()

func _load(d: Dictionary) -> void:
	for k: Variant in d:
		var v: Variant = d[k]
		if k is String and v is Array and v.size() == 2 and v[0] is String and v[1] is Transform3D and (v[1] as Transform3D).is_finite():
			welds[k] = v

func _apply() -> void:
	var sc := get_tree().current_scene
	if sc == null:
		return
	for w: Node in get_tree().get_nodes_in_group(&"glovebox_welds"):
		var p := str(sc.get_path_to(w.get("body"))) if is_instance_valid(w.get("body")) and (w.get("body") as Node).is_inside_tree() else ""
		if p != "" and not welds.has(p):
			var at: Vector3 = (w.get("body") as Node3D).global_position
			w.call("free_it")
			spark(at)
	var lost := []
	for a: String in welds:
		var b := sc.get_node_or_null(NodePath(a)) as RigidBody3D
		var on := sc.get_node_or_null(NodePath(str(welds[a][0]))) as Node3D
		if b == null or on == null or b.is_queued_for_deletion():
			continue            # one of them is far away, or not here yet
		if on.get("mounted") == false:
			lost.append(a)      # that door came off
			continue
		var place: Transform3D = welds[a][1]
		var w := b.get_node_or_null(^"GloveboxWeld")
		if w and w.get("_target") == on and (w.get("place") as Transform3D).is_equal_approx(place) and bool(w.get("attached")):
			if _host() and _online():
				var ent := b.get_node_or_null(^"NetEntity")
				if ent and not bool(ent.call("is_local_owner")):
					_net().call("set_entity_owner", int(ent.get("net_id")), 1)
			continue
		var fresh := w == null
		if fresh:
			_let_lie(b)
			w = Weld.new()
			w.add_to_group(&"glovebox_welds")
			b.add_child(w)
		w.call("hold", on, place)
		if fresh:
			spark(on.global_transform * place.origin)
	if _host() and not lost.is_empty():
		for a: String in lost:
			welds.erase(a)
		_apply()
		_tell(0)

# Whatever held it before has to let go: a hand, a trunk, a hook.
func _let_lie(b: RigidBody3D) -> void:
	if b.has_meta(&"parked_in"):
		var v: Variant = b.get_meta(&"parked_in")
		var c: Node = v.get("_cargo_keeper") if is_instance_valid(v) and v.get("_cargo_keeper") is Node else null
		if c == null and is_instance_valid(v):
			for k: Node in (v as Node).get_children():
				if k.has_method("_unpark") and k.has_method("is_riding"):
					c = k
		if c and bool(c.call("is_riding", b)):
			c.call("_unpark", b)
	var att := b.get_node_or_null(^"Attachable")
	if att and bool(att.get("attached")):
		att.call("_detach")

# ---------- where it goes ----------

# What you're looking at: the body, or the door or lid of a car that's there.
static func surface(who: Node3D, reach: float, skip: Array[RID]) -> Dictionary:
	var ray: Array = who.call("aim_ray")
	var dir := (ray[1] as Vector3).normalized()
	var ex := skip.duplicate()
	if who is CollisionObject3D:
		ex.append((who as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(ray[0], (ray[0] as Vector3) + dir * reach, Layers.WORLD | Layers.VEHICLES | Layers.PROPS | Layers.VEHICLE_CARGO, ex)
	var hit := who.get_world_3d().direct_space_state.intersect_ray(q)
	var n := hit.get("collider") as Node
	var car: Node3D = null
	for v: Node in who.get_tree().get_nodes_in_group(&"vehicle"):
		if v is Node3D and (v == n or v.is_ancestor_of(n) if n else (v as Node3D).global_position.distance_to(ray[0]) < 9.0) or n and (v.get("ghost") == n or v.get("cargo") == n):
			car = v
			break
	var far: float = (hit.position as Vector3).distance_to(ray[0]) if not hit.is_empty() else reach
	if car and car.get("openings") is Array:
		var inv := car.global_transform.affine_inverse()
		var a := inv * (ray[0] as Vector3)
		var d := (inv.basis * dir).normalized()
		for o: Variant in car.get("openings"):
			if not is_instance_valid(o) or o.get("mounted") == false or not o.has_method("ray_hit"):
				continue
			var t := float(o.call("ray_hit", a, d))
			if t < far + 0.03 and t > 0.05 and t <= reach:
				far = minf(t, far)
				hit = { position = (ray[0] as Vector3) + dir * t, normal = _face(o, a, d, t, car, -dir if hit.is_empty() else hit.normal), collider = car }
				n = o
	if hit.is_empty() or n == null:
		return {}
	var on: Node3D = null
	if n is Node3D and n.has_method("ray_hit") and n.get("mounted") != null:
		on = n as Node3D
	elif car:
		on = car
	else:
		while n and not n is RigidBody3D and not n is AnimatableBody3D:
			n = n.get_parent()
		on = n as Node3D
	return { on = on, at = hit.position, normal = hit.normal, car = car }

# Which way the metal faces there, from three rays close together.
static func _face(o: Node, a: Vector3, d: Vector3, t: float, car: Node3D, otherwise: Vector3) -> Vector3:
	var s := d.cross(Vector3.UP).normalized() if absf(d.y) < 0.95 else Vector3.RIGHT
	var u := s.cross(d).normalized()
	var p := a + d * t
	var q := []
	for off: Vector3 in [s * 0.02, u * 0.02]:
		var k := float(o.call("ray_hit", a + off, d))
		if absf(k - t) > 0.05:
			return otherwise
		q.append(a + off + d * k)
	var n := ((q[0] as Vector3) - p).cross((q[1] as Vector3) - p)
	if n.length() < 1e-7:
		return otherwise
	n = n.normalized()
	if n.dot(d) > 0.0:
		n = -n
	return (car.global_basis * n).normalized()

const SIDES := [Vector3.ZERO, Vector3(PI / 2, 0, 0), Vector3(0, 0, PI / 2), Vector3(PI, 0, 0), Vector3(-PI / 2, 0, 0), Vector3(0, 0, -PI / 2)]

static func size_of(b: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for c in b.get_children():
		var cs := c as CollisionShape3D
		if cs and cs.shape and not cs.has_meta(&"stuck_copy"):
			var bb: AABB = cs.transform * cs.shape.get_debug_mesh().get_aabb()
			out = bb if first else out.merge(bb)
			first = false
	return out if not first else VM._bounds_in(b, b, [])

# It stands on the surface, turned by `turn`, with side `side` down.
static func stand(b: Node3D, at: Vector3, normal: Vector3, who: Node3D, turn: float, side: int) -> Transform3D:
	var up := normal.normalized()
	var to := who.global_position - at
	var f := to - up * to.dot(up)
	if f.length() < 0.1:
		f = Vector3.UP - up * up.y
	f = f.normalized()
	var base := Basis(up.cross(f).normalized(), up, f).orthonormalized()
	var b2 := base * Basis(Vector3.UP, turn) * Basis.from_euler(SIDES[side % SIDES.size()])
	var box := Transform3D(Basis.from_euler(SIDES[side % SIDES.size()]), Vector3.ZERO) * size_of(b)
	var mid := Basis(Vector3.UP, turn) * Vector3(box.get_center().x, 0, box.get_center().z)
	return Transform3D(b2, at + base * Vector3(-mid.x, -box.position.y - 0.004, -mid.z))

# ---------- sparks ----------

func spark(at: Vector3, long := 0.35) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(at) > 40.0 or get_tree().current_scene == null:
		return
	var p := make_sparks()
	p.one_shot = true
	p.lifetime = 0.5
	get_tree().current_scene.add_child(p)
	p.global_position = at
	p.emitting = true
	var s := sound("spark.wav", false)
	if s:
		var a := AudioStreamPlayer3D.new()
		a.stream = s
		a.unit_size = 4.0
		a.pitch_scale = randf_range(0.9, 1.1)
		p.add_child(a)
		a.play()
	get_tree().create_timer(1.6 + long).timeout.connect(p.queue_free)

static func make_sparks() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 36
	p.lifetime = 0.45
	p.explosiveness = 0.25
	p.emitting = false
	p.local_coords = false
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, 1, 0)
	m.spread = 75.0
	m.initial_velocity_min = 1.2
	m.initial_velocity_max = 3.6
	m.gravity = Vector3(0, -9.8, 0)
	m.scale_min = 0.5
	m.scale_max = 1.0
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(0.012, 0.012)
	var s := StandardMaterial3D.new()
	s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	s.albedo_color = Color(1.0, 0.82, 0.35)
	q.material = s
	p.draw_pass_1 = q
	return p

func sound(file: String, loop: bool) -> AudioStream:
	if _fx_model.has(file):
		return _fx_model[file]
	var s := AudioStreamWAV.load_from_file(DIR + file) if FileAccess.file_exists(DIR + file) else null
	if s and loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = int(s.get_length() * s.mix_rate)
	_fx_model[file] = s
	return s
