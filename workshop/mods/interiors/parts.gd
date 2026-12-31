extends RefCounted
# Finds gloveboxes, windows and rear seats in a finished car and makes them work.

const OPENING := preload("res://addons/alapok_vehicle/vehicle_opening.gd")
const WINDER := preload("winder.gd")
const STORE := preload("store.gd")
const EDGE := preload("sill.gd")
const TURNS := TAU * 3.0
const MOUNT := preload("res://addons/alapok_vehicle/vehicle_mount.gd")
const CLICK := "res://assets/items/cars/_shared/loff02.ogg"
const LID_OPEN := 1.3

static func fit(car: Node3D, opts: Dictionary) -> Dictionary:
	var out := { seats = 0, gloveboxes = 0, windows = 0 }
	var body := car.get_node_or_null(^"Body") as Node3D
	if opts.seats and body:
		out.seats = _seats(car, body)
	if opts.gloveboxes:
		out.gloveboxes = _gloveboxes(car, body)
	if opts.windows:
		out.windows = _windows(car, body)
	return out

# ---------- helpers ----------

static func rel(n: Node, to: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	while n and n != to:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t

static func meshes_of(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for m in n.find_children("*", "MeshInstance3D", true, false):
		if (m as MeshInstance3D).mesh:
			out.append(m)
	return out

static func shown(n: Node3D, top: Node) -> bool:
	var c: Node = n
	while c and c != top:
		if c is Node3D and not (c as Node3D).visible:
			return false
		c = c.get_parent()
	return true

static func box_in(list: Array, frame: Transform3D, car: Node) -> AABB:
	var out := AABB()
	var first := true
	for m: MeshInstance3D in list:
		if not m.visible:
			continue
		var b := (frame * rel(m, car)) * m.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out

static func key_of(path: String) -> String:
	var out := ""
	for ch in path.get_file().get_basename().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
	return out

static func move_meshes(list: Array, to: Node3D, car: Node) -> void:
	var inv := to.transform.affine_inverse()
	for m: MeshInstance3D in list:
		var x := inv * rel(m, car)
		m.get_parent().remove_child(m)
		to.add_child(m)
		m.transform = x

# The game keeps wear and paint by part, so moved pieces are filed under their new part.
static func move_wear(car: Node, to: Node) -> void:
	var cond: Variant = car.get("_cond")
	if not cond is Dictionary or not (cond as Dictionary).has("Body"):
		return
	var mine := []
	var rest := []
	for e: Variant in cond["Body"]:
		(mine if e is Array and is_instance_valid(e[0]) and to.is_ancestor_of(e[0]) else rest).append(e)
	if not mine.is_empty():
		cond["Body"] = rest
		cond[str(to.name)] = mine

static func in_mount(n: Node, car: Node) -> bool:
	n = n.get_parent()
	while n and n != car:
		if n is VehicleMount:
			return true
		n = n.get_parent()
	return false

static func click(car: Node, at: Node3D) -> void:
	if car.is_inside_tree() and ResourceLoader.exists(CLICK):
		var a := AudioStreamPlayer3D.new()
		a.stream = load(CLICK)
		a.finished.connect(a.queue_free)
		at.add_child(a)
		a.play()

static func spot(on_: Node3D, at: Vector3, r: float, nm: String, text: String, car: Node) -> Usable:
	var area := Area3D.new()
	area.name = nm
	area.collision_layer = Layers.INTERACT
	area.collision_mask = 0
	area.monitoring = false
	var cs := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = r
	cs.shape = s
	area.add_child(cs)
	on_.add_child(area)
	area.position = at
	var u := Usable.new()
	u.mode = Usable.Mode.TOGGLE
	# Most cars save these switches themselves. The starter car doesn't, so its switches save on their own.
	u.saveable = not car.has_method("_toggle_spots")
	u.text = text
	area.add_child(u)
	return u

# ---------- rear seats ----------

static func _seats(car: Node3D, body: Node3D) -> int:
	var n := 0
	var by_seat := {}
	for node in body.find_children("*", "Node3D", true, false):
		var f := str(node.scene_file_path).to_lower()
		if not f.contains("/parts/") or not f.get_file().contains("seat") or not shown(node, body):
			continue
		var list := meshes_of(node)
		if list.is_empty():
			continue
		var slot := str(node.get_parent().name)
		var where := str(body.get_path_to(node)) + "/"
		var x := rel(node, car)
		var m: VehicleMount = MOUNT.new()
		m.name = "Part_" + slot
		m.part_type = "tld_" + key_of(f)
		m.title = "Rear seat"
		m.part_mass = 12.0
		m.transform = Transform3D(x.basis.orthonormalized(), x.origin)
		m.vehicle = car
		car.add_child(m)
		move_meshes(list, m, car)
		var box := box_in(list, m.transform.affine_inverse(), car)
		m.add_box(box.size.max(Vector3.ONE * 0.04), box.get_center(), false)
		# The seat's own collision goes away with it and comes back with it.
		for cs in car.get_children():
			if cs is CollisionShape3D and str(cs.get_meta(&"tld", "")).begins_with(where):
				m._shapes.append([cs, m.transform.affine_inverse() * (cs as Node3D).transform])
		m.base = m.transform
		car.mounts.append(m)
		move_wear(car, m)
		var room := (m.transform * box).grow(0.12)
		for i in car.seats.size():
			var s: Node3D = car.seats[i]
			if room.has_point(s.position + s.cushion_offset):
				by_seat[i] = m
		n += 1
	car.set_meta(&"glovebox_seats", by_seat)
	return n

# ---------- gloveboxes ----------

static func _is_glove(t: String) -> bool:
	return t.contains("kesztyutarto") or t.contains("glovestore") or t.contains("glovebox")

static func _gloveboxes(car: Node3D, body: Node3D) -> int:
	var n := 0
	# Lids that already come off: give them a switch, the same way the game does for the one car it finished.
	for m in car.get_children():
		if m is VehicleMount and not m is VehicleOpening and _is_glove(str(m.part_type)) and m.find_children("Spot_glovebox*", "Area3D", true, false).is_empty():
			n += _lid_switch(car, m)
		elif m is VehicleMount and not m is VehicleOpening and _is_glove(str(m.part_type)):
			var u: Usable = null
			for a in m.find_children("Spot_glovebox*", "Area3D", true, false):
				for c in a.get_children():
					if c is Usable:
						u = c
			var box := box_in(meshes_of(m), Transform3D.IDENTITY, car)
			if u and box.size.length() > 0.05:
				STORE.fit(car, m, box, func() -> bool: return u.on)
	if body == null:
		return n
	# Lids that were left fixed to the dashboard: turn them into openings, like the doors.
	for node in body.find_children("*", "Node3D", true, false):
		if not _is_glove(key_of(str(node.scene_file_path))) or not shown(node, body) or in_mount(node, car):
			continue
		var list := meshes_of(node)
		if list.is_empty():
			continue
		var pivot := rel(list[0].get_parent(), car).origin
		var all := box_in(list, Transform3D.IDENTITY, car)
		var from_top := pivot.y > all.get_center().y
		pivot = Vector3(all.get_center().x, all.end.y if from_top else all.position.y, clampf(pivot.z, all.position.z, all.end.z))
		var o: VehicleOpening = OPENING.new()
		o.name = "Glovebox"
		o.title = "Glovebox"
		o.part_type = "tld_" + key_of(str(node.scene_file_path))
		o.part_mass = 1.0
		o.vehicle = car
		o.axis = Vector3.RIGHT
		o.open_angle = - LID_OPEN if from_top else LID_OPEN
		o.blocks_when_closed = false
		o.use_from_inside = true
		o.transform = Transform3D(Basis(), pivot)
		car.add_child(o)
		o.set_meta(&"tld_node", str(body.get_path_to(node)))
		move_meshes(list, o, car)
		var box := box_in(list, o.transform.affine_inverse(), car)
		o.add_box(box.size.max(Vector3.ONE * 0.04), box.get_center(), false)
		o.handle = box.get_center() * 1.6
		o.base = o.transform
		o.pose()
		car.openings.append(o)
		car.mounts.append(o)
		move_wear(car, o)
		STORE.fit(car, o, all, func() -> bool: return o.amount > 0.6)
		n += 1
	return n

static func _lid_switch(car: Node3D, m: VehicleMount) -> int:
	var lid := []
	for c in meshes_of(m):
		lid.append([c, c.transform, c.get_parent()])
	if lid.is_empty():
		return 0
	var box := box_in(lid.map(func(e: Array) -> Node: return e[0]), Transform3D.IDENTITY, car)
	var pivot := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var front := Vector3(box.get_center().x, box.get_center().y, box.end.z)
	var u := spot(m, m.transform.affine_inverse() * front, 0.09, "Spot_glovebox", "Open the glovebox", car)
	u.toggled.connect(func(on: bool) -> void:
		var turn := Transform3D(Basis(), pivot) * Transform3D(Basis(Vector3.RIGHT, LID_OPEN if on else 0.0), Vector3.ZERO) * Transform3D(Basis(), - pivot)
		var inner := m.transform.affine_inverse() * turn * m.transform
		for e: Array in lid:
			if is_instance_valid(e[0]):
				var up := rel(e[2], m)
				(e[0] as Node3D).transform = up.affine_inverse() * inner * up * (e[1] as Transform3D)
		u.text = "Close the glovebox" if on else "Open the glovebox"
		click(car, m))
	STORE.fit(car, m, box, func() -> bool: return u.on)
	_watch(car).lids.append([u.get_parent(), m])
	return 1

# ---------- windows ----------

static func _mat_file(m: MeshInstance3D) -> String:
	var x := m.get_active_material(0)
	if x == null:
		return ""
	return x.resource_path.get_file() if x.resource_path != "" else x.resource_name.trim_prefix("p_")

static func _named(n: Node, names: Array) -> Node3D:
	if n:
		for c in n.find_children("*", "Node3D", true, false):
			if str(c.name) in names:
				return c
	return null

static func _windows(car: Node3D, body: Node3D) -> int:
	var n := 0
	for o: VehicleOpening in car.openings:
		var id := str(o.name).to_lower()
		if not (id.contains("door") and (id.contains("fl") or id.contains("fr") or id.contains("rl") or id.contains("rr"))):
			continue
		var inv := o.base.affine_inverse()
		var src: Node = body.get_node_or_null(NodePath(str(o.get_meta(&"tld_node", "-")))) if body else null
		var panes := []
		var rims := []
		var small := []
		for m in o.get_children():
			if not m is MeshInstance3D or (m as MeshInstance3D).mesh == null:
				continue
			var b := (m as MeshInstance3D).transform * (m as MeshInstance3D).get_aabb()
			var f := _mat_file(m)
			if f.contains("keret"):
				rims.append([m, b])
			elif f.begins_with("glass") or f.contains("sunglass"):
				_group(panes, m, b)
			elif b.size.length() < 0.2:
				small.append([m, b])
		if panes.is_empty():
			continue
		var k := 0
		for w: Array in [["WFStart", "WFEnd"], ["WRStart", "WREnd"]]:
			var a := _named(src, [w[0]])
			var z := _named(src, [w[1]])
			if a and z:
				# Vans: each half slides sideways behind the other.
				var from := inv * rel(a, car).origin
				var p := _nearest(panes, from)
				_make(car, o, p, _rims_of(p, rims), (inv * rel(z, car).origin) - from, (p.box as AABB).get_center(), [], "Spot_glovebox_window_%s%d" % [id, k], true)
				k += 1
				n += 1
		if k > 0:
			continue
		var h := _named(src, ["Handle", "RollHandle"])
		var at := inv * rel(h, car).origin if h else Vector3.INF
		if h == null:
			for s: Array in small:
				if str(s[0].name).contains("HANDLE"):
					at = (s[1] as AABB).get_center()
		if at == Vector3.INF:
			continue
		var pane := _moving(panes, rims)
		var turning := []
		for s: Array in small:
			if (s[1] as AABB).get_center().distance_to(at) < 0.12:
				turning.append(s[0])
		_make(car, o, pane, _rims_of(pane, rims), _down(car, o, pane), at, turning, "Spot_glovebox_window_" + id, false, float(src.get_meta(EDGE.SILL, NAN)) if src else NAN)
		n += 1
	return n

static func _group(panes: Array, m: MeshInstance3D, b: AABB) -> void:
	for p: Dictionary in panes:
		if (p.box as AABB).get_center().distance_to(b.get_center()) < 0.07:
			p.list.append(m)
			p.box = (p.box as AABB).merge(b)
			return
	if maxf(b.size.x, b.size.z) > 0.12 or b.size.y > 0.2:
		panes.append({ list = [m], box = b })

static func _nearest(panes: Array, at: Vector3) -> Dictionary:
	var best: Dictionary = panes[0]
	for p: Dictionary in panes:
		if (p.box as AABB).get_center().distance_to(at) < (best.box as AABB).get_center().distance_to(at):
			best = p
	return best

static func _fits(p: Dictionary, r: AABB) -> bool:
	var b: AABB = p.box
	return b.grow(0.08).has_point(r.get_center()) and absf(maxf(b.size.x, b.size.z) - maxf(r.size.x, r.size.z)) < 0.12

static func _rims_of(p: Dictionary, rims: Array) -> Array:
	return rims.filter(func(r: Array) -> bool: return _fits(p, r[1])).map(func(r: Array) -> Node: return r[0])

# The pane that winds down is the one with its own rim. Without a rim it's the biggest.
static func _moving(panes: Array, rims: Array) -> Dictionary:
	var best: Dictionary = panes[0]
	var top := -1.0
	for p: Dictionary in panes:
		var s: Vector3 = (p.box as AABB).size
		var score := s.y * maxf(s.x, s.z) + (10.0 if rims.any(func(r: Array) -> bool: return _fits(p, r[1])) else 0.0)
		if score > top:
			top = score
			best = p
	return best

# Windows lean inwards at the top, so they slide down along their own slope and into the door.
static func _down(_car: Node3D, o: VehicleOpening, p: Dictionary) -> Vector3:
	var m: MeshInstance3D = p.list[0]
	var x := o.base * m.transform
	var pts := PackedVector3Array()
	for s in m.mesh.get_surface_count():
		pts.append_array(m.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX])
	var mid := Vector3.ZERO
	var lo := INF
	var hi := - INF
	for i in pts.size():
		pts[i] = x * pts[i]
		mid += pts[i]
		lo = minf(lo, pts[i].y)
		hi = maxf(hi, pts[i].y)
	mid /= maxf(pts.size(), 1.0)
	var xy := 0.0
	var yy := 0.0
	for q in pts:
		xy += (q.x - mid.x) * (q.y - mid.y)
		yy += (q.y - mid.y) * (q.y - mid.y)
	var h := maxf(hi - lo, 0.1)
	return o.base.basis.inverse() * Vector3(- (xy / maxf(yy, 0.0001)) * h, - h, 0.0)

static func _make(car: Node3D, o: VehicleOpening, p: Dictionary, rims: Array, move: Vector3, at: Vector3, turning: Array, nm: String, slides: bool, sill := NAN) -> void:
	var glass := []
	for m: MeshInstance3D in p.list + rims:
		glass.append([m, m.transform.origin])
	var wind := []
	for m: MeshInstance3D in turning:
		wind.append([m, m.transform])
	var side := (o.base.basis.inverse() * Vector3.RIGHT).normalized()
	var st := { t = 0.0, hid = [] }
	var u: Area3D = WINDER.new()
	u.name = nm
	u.collision_layer = 0
	u.collision_mask = 0
	u.monitoring = false
	u.slides = slides
	u.way = move
	var cs := CollisionShape3D.new()
	var ball := SphereShape3D.new()
	ball.radius = 0.07
	cs.shape = ball
	u.add_child(cs)
	o.add_child(u)
	u.position = at
	# The hand goes to the end of the handle.
	var grip := Vector3.ZERO
	for w: Array in wind:
		var c: Vector3 = (w[1] as Transform3D) * (w[0] as MeshInstance3D).get_aabb().get_center() - at
		if c.length() > grip.length():
			grip = c * 1.4
	var cut := EDGE.cut(o.base, sill, glass) if not is_nan(sill) else Callable()
	var pose := func(t: float) -> void:
		st.t = t
		for g: Array in glass:
			if is_instance_valid(g[0]):
				(g[0] as Node3D).transform.origin = (g[1] as Vector3) + move * t
		var turn := Basis(side, t * TURNS)
		for w: Array in wind:
			if is_instance_valid(w[0]):
				(w[0] as Node3D).transform = Transform3D(Basis(), at) * Transform3D(turn, Vector3.ZERO) * Transform3D(Basis(), - at) * (w[1] as Transform3D)
		if cut.is_valid():
			cut.call(t)
		if slides:
			return
		# Fully down, the glass is inside the door, so it isn't drawn.
		if t > 0.985 and st.hid.is_empty():
			for g: Array in glass:
				if is_instance_valid(g[0]) and (g[0] as Node3D).visible:
					(g[0] as Node3D).visible = false
					st.hid.append(g[0])
		elif t <= 0.985 and not st.hid.is_empty():
			for m: Variant in st.hid:
				if is_instance_valid(m):
					(m as Node3D).visible = true
			st.hid.clear()
	u.knob = func() -> Vector3: return Basis(side, float(st.t) * TURNS) * grip
	u.moved.connect(pose)
	_watch(car).panes.append([u, o])

# ---------- which switches can be reached ----------

static func _watch(car: Node3D) -> Node:
	var w := car.get_node_or_null(^"GloveboxReach")
	if w == null:
		w = Reach.new()
		w.name = "GloveboxReach"
		car.add_child(w)
	return w

# Windows and lids work from inside the car. Outside, those spots are switched off so they never get in the way of the door.
class Reach extends Node:
	var panes := []
	var lids := []
	var wait := 0.0

	func _process(dt: float) -> void:
		wait -= dt
		if wait > 0.0:
			return
		wait = 0.15
		var car := get_parent() as Node3D
		var me: Node3D = null
		for p in get_tree().get_nodes_in_group(&"player"):
			if p is Node3D and not bool(p.get("remote")):
				me = p
		if me == null:
			return
		var far := me.global_position.distance_to(car.global_position) > 7.0
		var sat := not far and car.has_method("seat_of") and int(car.call("seat_of", me)) >= 0
		var eye := car.global_transform.affine_inverse() * (me.call("eye_position") as Vector3 if me.has_method("eye_position") else me.global_position + Vector3.UP * 1.6)
		for e: Array in panes:
			if not is_instance_valid(e[1]) or not is_instance_valid(e[0]):
				continue
			var o := e[1] as VehicleOpening
			var at := o.transform * (e[0] as Node3D).position
			var inside := sat or absf(eye.x) < absf(at.x) - 0.02 or o.amount > 0.35
			(e[0] as Area3D).collision_layer = Layers.INTERACT if o.mounted and not far and inside else 0
		for e: Array in lids:
			if not is_instance_valid(e[1]) or not is_instance_valid(e[0]):
				continue
			(e[0] as Area3D).collision_layer = Layers.INTERACT if (e[1] as VehicleMount).mounted and not far else 0
