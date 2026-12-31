extends Node
# The dents of one vehicle. Sheet metal gives way where it was hit, wobbles for a moment and stays bent, until somebody knocks it out
# with the window hammer. Everybody sees the same dents, and they're saved with the car.
# The bent metal is a copy of the car's own shapes with more corners where the dent is. The maths runs beside the game.

const MOST := 14
const BANG := "res://Audio/carbodyhit2.ogg"
const DEEP := 0.19           # m, as deep as a dent gets
const KEPT_OUT := ["SteeringPivot", "Transmission", "EngineSlot", "BrakeRot", "ClutchRot", "GasRot", "HandBrakeRot", "VonoHorog", "Battery", "BatteryTok"]
const LAYERS := ["GloveboxSkin", "GloveboxRoof", "GlassCrack", "BloodSpot", "GloveboxKeyhole", "GloveboxPin", "GloveboxHub", "BulletHole"]
const BENDS := ["bumper", "headlight", "plate", "light", "grill", "fender", "coolant", "radiator"]      # parts on the outside
const WOBBLE := 0.55         # seconds

var car: Node3D
var list: Array = []         # each: [where, which way, how wide, how deep, a number for its shape, the part it's on or -1]
var _until := 0
var _shown: Array = []       # what the metal looks like now
var _bent := {}              # mesh node -> [its own shape, the bent one]
var _busy := false
var _task := -1
var _t := randf()
var _seen := 0
var _first := true
var _wobbles: Array = []

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

# ---------- what happens to it ----------

# A hit at a place on the car, in the car's own space. Returns if it left a mark.
func hit(at: Vector3, way: Vector3, wide: float, deep: float) -> bool:
	if deep < 0.008 or not at.is_finite() or not way.is_finite() or way.length() < 0.1:
		return false
	way = way.normalized()
	var on := _touch(at - way * 1.1, at + way * 1.3)
	if on.is_empty():
		return false
	at = on.at
	for d: Array in list:
		if (d[0] as Vector3).distance_to(at) < maxf(d[2], wide) * 0.5 and (d[1] as Vector3).dot(way) > 0.5:
			d[3] = clampf(maxf(d[3], deep) + minf(d[3], deep) * 0.45, 0.0, DEEP)
			d[2] = maxf(d[2], wide)
			_mine()
			return true
	list.append([at, way, clampf(wide, 0.15, 1.2), clampf(deep, 0.0, DEEP), randi() % 1000, on.part])
	while list.size() > MOST:
		var least := 0
		for i in list.size():
			if list[i][3] < list[least][3]:
				least = i
		list.remove_at(least)
	_mine()
	return true

# The nearest dent along a line in the world: { dents, i, at }.
func seek(from: Vector3, to: Vector3) -> Dictionary:
	if list.is_empty():
		return {}
	var inv := car.global_transform.affine_inverse()
	var a := inv * from
	var b := inv * to
	var best := {}
	var near := INF
	for i in list.size():
		var c: Vector3 = _opened(list[i][0], list[i][5])
		var p := Geometry3D.get_closest_point_to_segment(c, a, b)
		var off := p.distance_to(c)
		if off < float(list[i][2]) * 0.6 and off + a.distance_to(p) * 0.3 < near:
			near = off + a.distance_to(p) * 0.3
			best = { dents = self, i = i, at = car.global_transform * c }
	return best

# One blow with the hammer.
func mend(i: int) -> void:
	if i < 0 or i >= list.size():
		return
	_bang(list[i])
	list[i] = list[i].duplicate()
	list[i][3] *= 0.45
	if list[i][3] < 0.022:
		list.remove_at(i)
	_mine()

func _bang(d: Array) -> void:
	if not ResourceLoader.exists(BANG):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load(BANG)
	p.pitch_scale = randf_range(1.5, 1.8)
	p.volume_db = -3.0
	p.max_distance = 60.0
	p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	car.add_child(p)
	p.position = _opened(d[0], d[5])
	p.finished.connect(p.queue_free)
	p.play()

func _mine() -> void:
	_until = Time.get_ticks_msec() + 900
	_t = 0.0
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func get_net_state() -> Array:
	return [pack(list)]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() >= 1 and s[0] is PackedInt32Array and Time.get_ticks_msec() >= _until:
		var now := unpack(s[0])
		if pack(now) != pack(list):
			# Somebody hammers on it.
			for d: Array in list:
				if not _first and not now.any(func(n: Array) -> bool: return (n[0] as Vector3).distance_to(d[0]) < 0.01 and n[3] >= d[3] - 0.001) and now.size() <= list.size():
					_bang(d)
					break
			list = now
			_t = 0.0

func save_data() -> Dictionary:
	return { dents = pack(list) } if not list.is_empty() else {}

func load_data(d: Dictionary) -> void:
	var p: Variant = d.get("dents")
	list = unpack(PackedInt32Array(p)) if p is PackedInt32Array or p is Array else []
	_first = true
	_t = 0.0

static func pack(l: Array) -> PackedInt32Array:
	var o := PackedInt32Array()
	for d: Array in l:
		for k in 3:
			o.append(roundi(d[0][k] * 1000.0))
		for k in 3:
			o.append(roundi(d[1][k] * 100.0))
		o.append_array([roundi(d[2] * 1000.0), roundi(d[3] * 1000.0), int(d[4]), int(d[5])])
	return o

static func unpack(p: PackedInt32Array) -> Array:
	var o: Array = []
	for i in mini(p.size() / 10, MOST):
		var k := i * 10
		var way := Vector3(p[k + 3], p[k + 4], p[k + 5])
		if way.length() < 10.0:
			continue
		o.append([(Vector3(p[k], p[k + 1], p[k + 2]) / 1000.0).clampf(-20.0, 20.0), way.normalized(), clampf(p[k + 6] / 1000.0, 0.15, 1.2), clampf(p[k + 7] / 1000.0, 0.0, DEEP),
				clampi(p[k + 8], 0, 1000), clampi(p[k + 9], -1, 200)])
	return o

# ---------- the metal ----------

# Where a mesh sits on the car with every door shut.
func rest(n: Node3D) -> Transform3D:
	var t := Transform3D()
	var p: Node = n
	while p and p != car:
		if p is Node3D:
			t = ((p as VehicleOpening).base if p is VehicleOpening else (p as Node3D).transform) * t
		p = p.get_parent()
	return t

# A place on a door goes along when the door is open.
func _opened(at: Vector3, part: int) -> Vector3:
	var ms: Variant = car.get("mounts")
	if ms is Array and part >= 0 and part < ms.size() and is_instance_valid(ms[part]) and ms[part] is VehicleOpening:
		var o := ms[part] as VehicleOpening
		return o.transform * o.base.affine_inverse() * at
	return at

func _part_of(n: Node) -> int:
	var ms: Variant = car.get("mounts")
	while n and n != car:
		if n is VehicleMount and ms is Array:
			return (ms as Array).find(n)
		n = n.get_parent()
	return -1

# Everything made of metal, plastic or lamp glass on the outside and right behind it.
func _metal() -> Array:
	var o: Array = []
	_look(car, o)
	return o

func _look(n: Node, o: Array) -> void:
	for c in n.get_children():
		if not c is Node3D or not (c as Node3D).visible:
			continue
		if c is VehicleWheel or c is RigidBody3D or str(c.name) in KEPT_OUT or LAYERS.any(func(l: String) -> bool: return str(c.name).begins_with(l)):
			continue
		if c is VehicleMount and not c is VehicleOpening:
			var kind := str(c.part_type).to_lower()
			if not BENDS.any(func(b: String) -> bool: return kind.contains(b)):
				continue
		if c is MeshInstance3D and c.mesh is ArrayMesh and c.skin == null and (c.mesh as ArrayMesh).get_blend_shape_count() == 0 and absf((c as Node3D).transform.basis.determinant()) > 1e-12:
			o.append(c)
		_look(c, o)

func _own(m: MeshInstance3D) -> Mesh:
	var b: Array = _bent.get(m, [])
	if not b.is_empty() and (m.mesh == b[1] or m.has_meta(&"glass_orig") and m.get_meta(&"glass_orig") == b[1]):
		return b[0]
	return m.get_meta(&"glass_orig", m.mesh)

# Which way in from the outside is the first bit of metal.
func _touch(a: Vector3, b: Vector3) -> Dictionary:
	var best := {}
	var near := INF
	for m: MeshInstance3D in _metal():
		var t := rest(m)
		if not (t * m.get_aabb()).grow(0.03).intersects_segment(a, b):
			continue
		var size := t.basis.get_scale().abs()             # a mesh in centimetres is too small for it
		var tris: TriangleMesh = VehicleMount._tri_mesh(_own(m), size)
		if tris == null:
			continue
		t = t * Transform3D(Basis.from_scale(Vector3.ONE / size), Vector3.ZERO)
		var inv := t.affine_inverse()
		var r := tris.intersect_segment(inv * a, inv * b)
		var other := tris.intersect_segment(inv * b, inv * a)
		if r.is_empty() or not other.is_empty() and (inv * a).distance_to(other.position) < (inv * a).distance_to(r.position):
			r = other
		if r.is_empty():
			continue
		var at: Vector3 = t * (r.position as Vector3)
		if a.distance_to(at) < near:
			near = a.distance_to(at)
			best = { at = at, part = _part_of(m) }
	return best

func _process(dt: float) -> void:
	_wobble(dt)
	_t -= dt
	if _t > 0.0 or _busy:
		return
	_t = 0.5
	if list.is_empty() and _bent.is_empty():
		return
	# A part that's gone takes its dents along.
	var ms: Variant = car.get("mounts")
	for i in range(list.size() - 1, -1, -1):
		var p: int = list[i][5]
		if p >= 0 and ms is Array and p < ms.size() and is_instance_valid(ms[p]) and not ms[p].mounted:
			list.remove_at(i)
	var metal := _metal()
	var sum := metal.size()
	for m: MeshInstance3D in metal:
		sum = hash([sum, m.get_instance_id(), _own(m).get_instance_id()])
	if sum == _seen and pack(list) == pack(_shown):
		return
	var all_ := sum != _seen
	_seen = sum
	_bend(metal, all_)

func _near(box: AABB, l: Array) -> bool:
	for d: Array in l:
		var c: Vector3 = d[0]
		if c.distance_to(c.clamp(box.position, box.end)) < float(d[2]):
			return true
	return false

func _bend(metal: Array, all_: bool) -> void:
	_busy = true
	var now := list.duplicate(true)
	var was := _shown
	_shown = now
	# Only what's near a dent that changed.
	var changed: Array = []
	for d: Array in now:
		if not d in was:
			changed.append(d)
	for d: Array in was:
		if not d in now:
			changed.append(d)
	var jobs: Array = []
	for m: MeshInstance3D in metal:
		var own := _own(m) as ArrayMesh
		var t := rest(m)
		if own == null or not _near(t * own.get_aabb(), now if all_ else changed):
			if own and all_ and _bent.has(m):
				_straight(m)
			continue
		if not _near(t * own.get_aabb(), now):
			_straight(m)
			continue
		var surfs: Array = []
		for s in own.get_surface_count():
			var mat := m.get_active_material(s)
			var tag := (mat.resource_path.get_file() + mat.resource_name).to_lower() if mat else ""
			surfs.append({ a = own.surface_get_arrays(s), kind = own.surface_get_primitive_type(s), glass = tag.contains("glass") and not tag.contains("keret") })
		jobs.append({ m = m, own = own, t = t, surfs = surfs })
	for m: Variant in _bent.keys():
		if not is_instance_valid(m) or not m in metal:
			if is_instance_valid(m):
				_straight(m)
			_bent.erase(m)
	if not jobs.is_empty():
		_task = WorkerThreadPool.add_task(_work.bind(jobs, now, was))
		while not WorkerThreadPool.is_task_completed(_task):
			await get_tree().process_frame
			if _task < 0:
				_busy = false
				return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		for j: Dictionary in jobs:
			if is_instance_valid(j.m) and _own(j.m) == j.own:
				_put(j)
	_first = false
	_busy = false

func _straight(m: MeshInstance3D) -> void:
	if _bent.has(m):
		_wear(m, _bent[m][0])
		_bent.erase(m)

# A window in the same mesh can be broken already, then the game draws it again without that window.
func _wear(m: MeshInstance3D, mesh: Mesh) -> void:
	if m.has_meta(&"glass_orig"):
		m.set_meta(&"glass_orig", mesh)
		var gone: Dictionary = m.get_meta(&"glass_gone", {})
		var g := get_tree().current_scene.get_node_or_null(^"Glass") if get_tree().current_scene else null
		if g and not gone.is_empty():
			g.call("_hide", m, gone.keys()[0])
			return
	m.mesh = mesh

func _put(j: Dictionary) -> void:
	var m: MeshInstance3D = j.m
	var own: ArrayMesh = j.own
	var out := ArrayMesh.new()
	out.set_meta(&"glovebox_dented", true)
	for s in own.get_surface_count():
		out.add_surface_from_arrays(j.surfs[s].kind, j.surfs[s].a)
		out.surface_set_material(s, own.surface_get_material(s))
		out.surface_set_name(s, own.surface_get_name(s))
	_wear(m, out)
	_bent[m] = [own, out]
	_wobbles = _wobbles.filter(func(w: Array) -> bool: return w[0] != m)
	if _first or DisplayServer.get_name() == "headless":
		return
	for s in own.get_surface_count():
		var w: Variant = j.surfs[s].get("move")
		if w is Array and not (w[0] as PackedInt32Array).is_empty() and m.mesh == out:
			_wobbles.append([m, out, s, (j.surfs[s].a[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate(), w[0], w[1], 0.0])

# Metal rings: it goes in too far, comes back and settles.
func _wobble(dt: float) -> void:
	for i in range(_wobbles.size() - 1, -1, -1):
		var w: Array = _wobbles[i]
		w[6] += dt
		var t: float = w[6]
		var done := t >= WOBBLE or not is_instance_valid(w[0])
		var k := 0.0 if done else (1.0 - exp(-55.0 * t)) * (1.0 + 0.55 * exp(-7.5 * t) * cos(27.0 * t)) - 1.0
		if is_instance_valid(w[0]) and (w[0] as MeshInstance3D).mesh == w[1]:
			var v: PackedVector3Array = (w[3] as PackedVector3Array).duplicate()
			var ix: PackedInt32Array = w[4]
			var by: PackedVector3Array = w[5]
			for n in ix.size():
				v[ix[n]] += by[n] * k
			(w[1] as ArrayMesh).surface_update_vertex_region(w[2], 0, v.to_byte_array())
		if done:
			_wobbles.remove_at(i)

# ---------- the maths, on its own thread ----------

static func _work(jobs: Array, now: Array, was: Array) -> void:
	for j: Dictionary in jobs:
		var t: Transform3D = j.t
		for s: Dictionary in j.surfs:
			if s.kind == Mesh.PRIMITIVE_TRIANGLES and not s.glass and s.a[Mesh.ARRAY_NORMAL] != null:
				_surface(s, t, now, was)

static func _surface(s: Dictionary, t: Transform3D, now: Array, was: Array) -> void:
	var a: Array = s.a
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var p := t * v
	var box := AABB(p[0], Vector3.ZERO)
	for q in p:
		box = box.expand(q)
	var l: Array = now.filter(func(d: Array) -> bool: return _over(box, d))
	if l.is_empty():
		return
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var tan_: Variant = a[Mesh.ARRAY_TANGENT]
	var col: Variant = a[Mesh.ARRAY_COLOR]
	var uv: Variant = a[Mesh.ARRAY_TEX_UV]
	var uv2: Variant = a[Mesh.ARRAY_TEX_UV2]
	for k in range(Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_WEIGHTS + 1):
		a[k] = null
	var ix := PackedInt32Array()
	if a[Mesh.ARRAY_INDEX] != null:
		ix = a[Mesh.ARRAY_INDEX]
	else:
		for i in v.size():
			ix.append(i)
	# More corners where it bends. An edge is cut by its own length and place only, so neighbours cut it the same way.
	for level in 5:
		var mids := {}
		var next := PackedInt32Array()
		var cuts := 0
		for i in range(0, ix.size() - 2, 3):
			var c := [ix[i], ix[i + 1], ix[i + 2]]
			var m := [-1, -1, -1]
			var many := 0
			for k in 3:
				var x: int = c[k]
				var y: int = c[(k + 1) % 3]
				var key := x * 4194304 + y if x < y else y * 4194304 + x
				var mid: int = mids.get(key, -2)
				if mid == -2:
					mid = -1
					var long := p[x].distance_to(p[y])
					if long > 0.055:
						var half := (p[x] + p[y]) * 0.5
						for d: Array in l:
							if long > clampf(d[2] * 0.2, 0.055, 0.11) and half.distance_to(d[0]) < d[2] + long * 0.5:
								mid = p.size()
								p.append(half)
								v.append((v[x] + v[y]) * 0.5)
								n.append((n[x] + n[y]).normalized())
								if tan_ != null:
									for q in 4:
										tan_.append(tan_[x * 4 + q] if q == 3 else (tan_[x * 4 + q] + tan_[y * 4 + q]) * 0.5)
								if col != null:
									col.append((col[x] as Color).lerp(col[y], 0.5))
								if uv != null:
									uv.append((uv[x] + uv[y]) * 0.5)
								if uv2 != null:
									uv2.append((uv2[x] + uv2[y]) * 0.5)
								break
					mids[key] = mid
				m[k] = mid
				many += int(mid >= 0)
			if many == 0:
				next.append_array(c)
				continue
			cuts += 1
			if many == 3:
				next.append_array([c[0], m[0], m[2], m[0], c[1], m[1], m[2], m[1], c[2], m[0], m[1], m[2]])
			elif many == 1:
				var k := 0 if m[0] >= 0 else 1 if m[1] >= 0 else 2
				next.append_array([c[k], m[k], c[(k + 2) % 3], m[k], c[(k + 1) % 3], c[(k + 2) % 3]])
			else:
				var k := 0 if m[0] < 0 else 1 if m[1] < 0 else 2           # the edge that stays whole
				var x: int = c[k]
				var y: int = c[(k + 1) % 3]
				var z: int = c[(k + 2) % 3]
				var yz: int = m[(k + 1) % 3]
				var zx: int = m[(k + 2) % 3]
				next.append_array([x, y, yz, x, yz, zx, zx, yz, z])
		ix = next
		if cuts == 0 or p.size() > 60000:
			break
	# Bend.
	var to := p.duplicate()
	var moved := PackedByteArray()
	moved.resize(p.size())
	var inv := t.affine_inverse().basis
	var who := PackedInt32Array()
	var by := PackedVector3Array()
	for i in p.size():
		var q := p[i]
		var off := _push(q, l)
		if off != Vector3.ZERO:
			moved[i] = 1
			to[i] = q + off
			v[i] += inv * off
		var old := _push(q, was) if not was.is_empty() else Vector3.ZERO
		if off.distance_squared_to(old) > 0.000004:
			who.append(i)
			by.append(inv * (off - old))
	# The light on it: how much the metal around a corner turned, on top of how it was shaded.
	var nb := t.basis.inverse().transposed()
	var groups := {}
	var of := PackedInt32Array()
	of.resize(p.size())
	of.fill(-1)
	var before: Array[Vector3] = []
	var after: Array[Vector3] = []
	for i in range(0, ix.size() - 2, 3):
		var x := ix[i]
		var y := ix[i + 1]
		var z := ix[i + 2]
		if moved[x] + moved[y] + moved[z] == 0:
			continue
		var f := (p[z] - p[x]).cross(p[y] - p[x])
		var g := (to[z] - to[x]).cross(to[y] - to[x])
		for c: int in [x, y, z]:
			var at := of[c]
			if at < 0:
				var key := [Vector3i((p[c] * 1500.0).round()), Vector3i((n[c] * 5.0).round())]
				at = groups.get(key, -1)
				if at < 0:
					at = before.size()
					groups[key] = at
					before.append(Vector3.ZERO)
					after.append(Vector3.ZERO)
				of[c] = at
			before[at] += f
			after[at] += g
	var back := nb.inverse()
	for i in p.size():
		if of[i] >= 0:
			var turn := after[of[i]].normalized() - before[of[i]].normalized()
			var w := (nb * n[i]).normalized()
			if before[of[i]].dot(w) < 0.0:
				turn = -turn
			n[i] = (back * (w + turn * 1.15)).normalized()
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TANGENT] = tan_
	a[Mesh.ARRAY_COLOR] = col
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_TEX_UV2] = uv2
	a[Mesh.ARRAY_INDEX] = ix
	s.move = [who, by]

static func _over(box: AABB, d: Array) -> bool:
	return (d[0] as Vector3).distance_to((d[0] as Vector3).clamp(box.position, box.end)) < float(d[2])

# How far a place on the car gives way. Deepest in the middle, with creases, and never the same twice.
static func _push(q: Vector3, l: Array) -> Vector3:
	var out := Vector3.ZERO
	for d: Array in l:
		var o: Vector3 = q - d[0]
		var r: float = d[2]
		if o.length_squared() > r * r:
			continue
		var way: Vector3 = d[1]
		var along := o.dot(way)
		var k := 1.0 - (o - way * along).length_squared() / (r * r) - along * along / (r * r) * 0.35
		if k <= 0.0:
			continue
		k *= k
		var h: float = d[3]
		var f := float(d[4])
		var crease := sin(o.x * 9.0 + f) * sin(o.y * 11.0 + f * 1.7) + 0.6 * sin(o.z * 10.0 + f * 2.3) * sin((o.x + o.y) * 14.0 + f)
		var side := Vector3(sin(o.y * 12.0 + f), sin(o.z * 13.0 + f * 1.3) * 0.6, sin(o.x * 11.0 + f * 2.1))
		out += way * h * k * (1.0 + 0.24 * crease) + side * h * k * (1.0 - k) * 0.4
	return out.limit_length(0.26)
