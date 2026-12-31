extends "res://addons/tld_items/tld_attach.gd"
# The game's way of sticking things to other things, with two more for the subwoofer parts. F puts a box or an amplifier flush into the
# trunk you're standing at, and a loose speaker into an empty box. A click puts it down where you look instead of throwing it.

const GROUP := &"glovebox_sub"
const LIDS := ["trunk", "tailgate", "hatch"]
const NEAR := 2.6
const GAP := 0.004
const STEP := 0.05
const MOST := 0.22           # so far it may come up into the lid, which is hollow on that side

func _input(event: InputEvent) -> void:
	var f := event.is_action_pressed(&"pick_up", false)
	if (f or event.is_action_pressed(&"throw", false)) and Core.mouse_should_be_captured() and is_instance_valid(player):
		var h := _ours()
		if h and (_insert(h) or f and (_leave_in(h) or _put_in(h)) or not f and _aimed_at_car(h)):
			get_viewport().set_input_as_handled()
			return
	super(event)

func tips() -> PackedStringArray:
	var out := super()
	var h := _ours()
	if h == null:
		return out
	if h.get("kind") == "sub" and _empty_box():
		out.insert(0, Controls.hint("{pick_up}  ") + tr("Put it in the box"))
	elif inside(h):
		out.insert(0, Controls.hint("{pick_up}  ") + tr("Leave it here"))
	elif h.get("kind") == "sub":
		pass
	else:
		var t := _trunk()
		if not t.is_empty():
			out.insert(0, Controls.hint("{pick_up}  ") + tr("Put it in the trunk") if t.open else tr("Open the trunk to put it in"))
	return out

func _ours() -> RigidBody3D:
	var h := _held_attachable()
	return h if h and h.is_in_group(GROUP) else null

func _let_go() -> void:
	if _off != null:
		_solid(_off, true)
		_off = null
	player.get_node(^"Interactor").call("drop")

# ---------- the speaker into its box ----------

func _empty_box() -> Node3D:
	var cam := get_viewport().get_camera_3d()
	var best: Node3D = null
	var near := 1.0             # how far beside it you may look
	for b: Node in get_tree().get_nodes_in_group(GROUP):
		if b.get("kind") != "box" or b.get("loaded") == true or cam == null:
			continue
		var at := (b as Node3D).to_global(Vector3(0, 0.21, 0)) - cam.global_position
		var ahead := at.dot(-cam.global_basis.z)
		var off := (at + cam.global_basis.z * ahead).length()
		if ahead > 0.0 and ahead < REACH + 1.0 and off < near:
			near = off
			best = b
	return best

# ---------- where you let go of it ----------

# The helicopter this is held into, if it is.
func inside(h: RigidBody3D) -> Vehicle:
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if c is Vehicle and c.has_method("holds_at") and (c as Node3D).global_position.distance_squared_to(h.global_position) < 60.0 and c.call("holds_at", (c as Node3D).to_local(_box_of(h) * Vector3.ZERO)):
			return c
	return null

# Nothing, then steps to the sides and up, the short ones first.
static func _around() -> Array:
	var out := []
	for y: float in [0.0, 0.04, 0.09]:
		for x in range(-4, 5):
			for z in range(-4, 5):
				out.append(Vector3(x * 0.05, y, z * 0.05))
	out.sort_custom(func(a: Vector3, c: Vector3) -> bool: return a.length_squared() < c.length_squared())
	return out

func _shape(h: RigidBody3D) -> CollisionShape3D:
	for c in h.get_children():
		if c is CollisionShape3D and not c.has_meta(&"stuck_copy") and (c as CollisionShape3D).shape:
			return c
	return null

func _box_of(h: RigidBody3D) -> Transform3D:
	var cs := _shape(h)
	return h.global_transform * cs.transform if cs else h.global_transform

# It stays where you hold it. If there's nothing right under it, it goes down onto what is.
func _leave_in(h: RigidBody3D) -> bool:
	var v := inside(h)
	var cs := _shape(h)
	if v == null or cs == null:
		return false
	_let_go()
	var up := v.global_basis.y.normalized()
	var held := h.global_transform
	var b := h.global_basis.orthonormalized()
	var q := PhysicsShapeQueryParameters3D.new()
	if cs.shape is BoxShape3D:
		var s := BoxShape3D.new()
		s.size = ((cs.shape as BoxShape3D).size - Vector3.ONE * 0.03).max(Vector3.ONE * 0.02)
		q.shape = s
	else:
		q.shape = cs.shape
	q.collision_mask = Layers.VEHICLE_CARGO | Layers.PROPS
	q.exclude = [h.get_rid(), v.get_rid()]
	var space := player.get_world_3d().direct_space_state
	if b.y.dot(up) > 0.7:                 # nearly upright: then all the way
		var z := (b.z - up * b.z.dot(up)).normalized()
		var mid := _box_of(h).origin
		b = Basis(up.cross(z).normalized(), up, z)
		h.global_transform = Transform3D(b, mid - b * cs.position)
	# Is something in the way now, like the back of a seat? Then a little to the side.
	var from := h.global_position
	var free := false
	for o: Vector3 in _around():
		h.global_position = from + v.global_basis.orthonormalized() * o
		q.transform = _box_of(h)
		if space.intersect_shape(q, 1).is_empty():
			free = true
			break
	if free:
		q.motion = -up * 1.3
		var far := space.cast_motion(q)
		if far.size() == 2 and far[0] < 1.0:
			h.global_position -= up * maxf(1.3 * far[0] - 0.015, 0.0)
	else:
		h.global_transform = held
	h.get_node(^"Attachable").call("attach_to", v, h.global_position, up, ATTACHABLE.SNAP_ORIGIN)
	var m := get_node_or_null(^"/root/Glovebox/subwoofer")
	if m:
		m.call("_noise", h)
	return true

func _insert(h: RigidBody3D) -> bool:
	if h.get("kind") != "sub":
		return false
	var b := _empty_box()
	if b == null:
		return false
	_let_go()
	h.get_node(^"Attachable").call("attach_to", b, b.to_global(Vector3(-0.115, 0.215, 0.22)), b.global_basis.z)
	return true

# ---------- a click ----------

func _aimed_at_car(h: RigidBody3D) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_basis.z * REACH, Layers.WORLD | Layers.VEHICLES | Layers.PROPS | Layers.VEHICLE_CARGO)
	q.exclude = [h.get_rid(), (player as CollisionObject3D).get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return false
	var on := _anchor_of(hit.collider)
	if on == null or not (on is Vehicle or on.is_in_group(GROUP)):
		return false
	_let_go()
	var att := h.get_node(^"Attachable")
	att.call("attach_to", on, hit.position, hit.normal, int(_snap[bool(att.get("flat"))]), hit)
	return true

# ---------- the trunk ----------

# The trunk in front of you: { car, lid, open, box } with the closed lid's outline, seen from the car.
func _trunk() -> Dictionary:
	var cam := get_viewport().get_camera_3d()
	var out := {}
	var near := NEAR
	if cam == null or player.get("seat") != null:
		return out
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var v := c as Vehicle
		if v == null or v.has_method("holds_at") or v.global_position.distance_squared_to(cam.global_position) > 100.0:
			continue
		for o in v.openings:
			var n := str(o.name).to_lower()
			if not LIDS.any(func(w: String) -> bool: return n.contains(w)):
				continue
			var box := AABB()
			for b: AABB in _boxes(o):
				box = b if box.size == Vector3.ZERO else box.merge(b)
			if box.size == Vector3.ZERO:
				continue
			var eye := v.global_transform.affine_inverse() * cam.global_position
			var d := eye.distance_to(eye.clamp(box.position, box.end))
			var to := (v.global_transform * box.get_center() - cam.global_position).normalized()
			if d < near and to.dot(-cam.global_basis.z) > 0.35:
				near = d
				out = { car = v, lid = o, open = not o.mounted or o.amount > 0.55, box = box }
	return out

static func _boxes(o: VehicleOpening) -> Array[AABB]:
	var out: Array[AABB] = []
	for b: Array in o.boxes():
		out.append((o.base * (b[1] as Transform3D)) * AABB((b[0] as Vector3) * -0.5, b[0]))
	return out

func _put_in(h: RigidBody3D) -> bool:
	if h.get("kind") == "sub":
		return false
	var t := _trunk()
	if t.is_empty():
		return false
	if not t.open:
		return false
	var at := spot(h, t.car, t.lid, t.box)
	if at.is_empty():
		get_node(^"/root/Core").call("toast", "It doesn't fit in this trunk. Put it on the back seat with G.")
		return false
	_let_go()
	var on: Node3D = at.on
	h.global_transform = (t.car as Node3D).global_transform * (at.xf as Transform3D)
	h.get_node(^"Attachable").call("attach_to", on, h.global_position, on.global_basis.y.normalized(), ATTACHABLE.SNAP_ORIGIN)
	var m := get_node_or_null(^"/root/Glovebox/subwoofer")
	if m:
		m.call("_noise", h)
	return true

# Where it stands best: low, on a flat piece of floor, in the middle, with the speaker towards you, and with the lid closing over it.
# First it feels how high the floor is everywhere under the lid and a bit further in, then it tries the thing in every place.
func spot(h: RigidBody3D, car: Vehicle, lid: VehicleOpening, box: AABB) -> Dictionary:
	var amp: bool = h.get("kind") == "amp"
	var cs: CollisionShape3D = null
	for c in h.get_children():
		if c is CollisionShape3D and not c.has_meta(&"stuck_copy") and (c as CollisionShape3D).shape is BoxShape3D:
			cs = c
			break
	if cs == null:
		return {}
	var size := (cs.shape as BoxShape3D).size
	var mid := box.get_center()
	var body: AABB = car.get("_body_box")
	var from := mid - body.get_center()
	var side := absf(from.x) / maxf(body.size.x, 0.1) > absf(from.z) / maxf(body.size.z, 0.1)
	var out := Vector3(signf(from.x), 0, 0) if side else Vector3(0, 0, 1.0 if from.z >= 0.0 else -1.0)
	var across := Vector3.UP.cross(out)
	var flat_lid := box.size.y < 0.45
	var deep := absf(box.size.dot(out)) * 0.5
	var wide := absf(box.size.dot(across)) * 0.5
	var inner := deep + (0.45 if flat_lid else 1.0)
	var top := box.position.y - 0.01 if flat_lid else box.end.y - 0.12
	# The floor: [height, what it is] by place, seen from the middle of the lid.
	var space := car.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = Layers.VEHICLE_CARGO | Layers.PROPS
	ray.exclude = [h.get_rid(), car.get_rid()]
	var nx := ceili(wide / STEP)
	var n0 := -ceili(inner / STEP)
	var n1 := ceili(deep / STEP)
	var floor_at := {}
	for i in range(-nx, nx + 1):
		for j in range(n0, n1 + 1):
			var p := mid + across * (i * STEP) + out * (j * STEP)
			var y := box.end.y + 0.12 if amp and flat_lid and j * STEP > -deep else top
			ray.from = car.to_global(Vector3(p.x, y, p.z))
			ray.to = car.to_global(Vector3(p.x, y - 1.2, p.z))
			var hit := space.intersect_ray(ray)
			for k in 3:         # not the open lid
				if hit.is_empty() or hit.collider != car.cargo or hit.shape < 0 or not car._cargo_opening(int(hit.shape)):
					break
				ray.from = hit.position - car.global_basis.y * 0.01
				hit = space.intersect_ray(ray)
			if not hit.is_empty():
				floor_at[Vector2i(i, j)] = [car.to_local(hit.position).y, _anchor_of(hit.collider)]
	var ways: Array = [[Basis(across, Vector3.UP, out), 0.0], [Basis(-across, Vector3.UP, -out), 0.1], [Basis(-out, Vector3.UP, across), 0.2], [Basis(out, Vector3.UP, -across), 0.2]]
	var lids: Array[AABB] = _boxes(lid) if lid.mounted else [] as Array[AABB]
	var q := PhysicsShapeQueryParameters3D.new()
	var s := BoxShape3D.new()
	q.shape = s
	q.collision_mask = ray.collision_mask
	q.exclude = ray.exclude
	var tried: Array = []
	for w: Array in ways:
		var b: Basis = w[0]
		var half := (Transform3D(b) * AABB(size * -0.5, size)).size * 0.5
		var hi := floori(half.dot(across.abs()) / STEP + 0.3)
		var hj := floori(half.dot(out.abs()) / STEP + 0.3)
		for i in range(-nx + hi, nx - hi + 1):
			for j in range(n0 + hj, n1 - hj + 1):
				var y := -INF
				var cells: Array = []
				for u in range(i - hi, i + hi + 1):
					for v in range(j - hj, j + hj + 1):
						var c: Variant = floor_at.get(Vector2i(u, v))
						if c != null:
							cells.append(c)
							y = maxf(y, c[0])
				if cells.size() < (hi * 2 + 1) * (hj * 2 + 1) * 0.7:
					continue
				var on: Node3D = car
				var flat := 0
				for c: Array in cells:
					if c[0] > y - 0.03:
						flat += 1
						if c[1] != car:
							on = c[1]
				if on != car and (on == null or not amp or not on.is_in_group(GROUP) or on.get("kind") != "box"):
					continue
				if flat < cells.size() * (0.95 if amp else 0.3):
					continue
				var p := mid + across * (i * STEP) + out * (j * STEP)
				p.y = y + half.y + GAP
				var own := AABB(p - half, half * 2.0)
				var bad := 0.0
				for l in lids:
					var cut := own.intersection(l.grow(-0.01))
					bad = maxf(bad, minf(cut.size.y, cut.size.dot(out.abs())))
				if bad > MOST:
					continue
				var c: float = w[1] + (y - body.position.y) * 2.0 + bad * 2.0 + absi(i) * STEP * 0.6 + (1.0 - float(flat) / cells.size()) * 0.15
				c += -j * STEP * (0.5 if amp else -0.25) + (0.0 if on == car else 0.1)
				if not body.grow(0.03).encloses(own):
					c += 0.3
				tried.append([c, b, p, on, bad])
	tried.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	# The best one where it doesn't go through anything. A bit of carpet or a trim is all right.
	for tight: float in [0.012, 0.05, 0.09]:
		s.size = Vector3(size.x - tight * 2.0, maxf(size.y - tight - 0.02, size.y * 0.5), size.z - tight * 2.0)
		for t: Array in tried.slice(0, 160):
			q.transform = car.global_transform * Transform3D(t[1], t[2] + Vector3(0, minf(0.01, size.y * 0.2), 0))
			var into := space.intersect_shape(q, 8).filter(func(r: Dictionary) -> bool: return r.collider != car.cargo or int(r.shape) < 0 or not car._cargo_opening(int(r.shape)))
			if into.is_empty():
				return { xf = Transform3D(t[1], t[2] - (t[1] as Basis) * cs.position), on = t[3], lid = t[4] }
	return {}
