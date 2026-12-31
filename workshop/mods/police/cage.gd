extends Node3D
# The back of a police car: a steel partition behind the front seats with a net above it, bars on the rear side windows,
# and a bolt on the outside of the rear doors. Bolted, nobody in the back gets out by himself.
# Whether it's bolted is kept by livery.gd, which shares and saves it. Everything here only follows that.
# The net and the bars are MultiMeshes with one copy: that way spray paint and the door's own shape don't know them.
# No bullet gets through the partition, net and window included (loose-guns/shield.gd). Between the bars it does.

const CLICK := "res://assets/items/cars/_shared/loff02.ogg"
const RATTLE := "res://assets/shared/sounds/collide06.ogg"
const RAIL := 0.40           # up to here it's solid
const LOW := -0.15
const PIPE := 0.012
const HATCH := Rect2(-0.15, 0.48, 0.30, 0.22)   # the little window in the middle
const AJAR := 0.05
const DOORS: Array[StringName] = [&"Rrdoor", &"Rldoor"]
# The inside of this car, right behind its front seats: how far the partition goes to the side, and how high there.
const EDGE: PackedVector2Array = [Vector2(0.0, 0.893), Vector2(0.09, 0.889), Vector2(0.18, 0.884), Vector2(0.27, 0.877), Vector2(0.36, 0.869), Vector2(0.45, 0.857),
		Vector2(0.54, 0.831), Vector2(0.595, 0.812), Vector2(0.612, 0.786), Vector2(0.627, 0.75), Vector2(0.650, 0.65), Vector2(0.671, 0.55), Vector2(0.690, 0.45), Vector2(0.656, 0.36), Vector2(0.656, LOW)]   # room for the window's handle to turn

var car: Node3D
var badge: Node3D            # livery.gd
var vehicle: Node:           # what the player ends up aiming at: the bolt
	get: return self

var _latches: Array = []     # { door, node, bolt }
var _at: Dictionary = {}
var _says: Says
var _wall: CollisionShape3D
var _heads: Array = []       # [seat, head_min, head_max] as they were
var _t := 0.0
var _down := 0.0             # seconds on its roof or its side
var _rattled := 0
var _shown := -1.0

static var _mesh := {}

# What you aim at in the back instead of the door or the window's handle.
class Says extends Node3D:
	var cage: Node
	var text := ""
	func can_interact(_by: Node) -> bool:
		return true
	func get_interact_text() -> String:
		return text
	func use_press(_by: Node) -> void:
		cage.call("rattle", global_position)
	func use_release(_by: Node, _tap: bool) -> void:
		pass
	func hand_target(_by: Node) -> Array:
		return [self, Vector3.ZERO]

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")
	add_to_group(&"glovebox_shield")

func _ready() -> void:
	process_physics_priority = 60        # after the hands have picked what they're on
	_says = Says.new()
	_says.name = "Says"
	_says.cage = self
	add_child(_says)
	if _mesh.is_empty():
		_mesh = _model()
	_show(self, _mesh.frame)
	_show(self, _mesh.net)
	_show(self, _mesh.pane)
	var plate := MeshInstance3D.new()
	plate.name = "Plate"
	plate.mesh = _mesh.plate
	plate.set_meta(&"tld_no_wear", true)
	plate.set_meta(&"no_cargo", true)
	add_child(plate)
	for o: VehicleOpening in _doors():
		var side := signf((o.base * o.handle).x)
		var bars := _show(o, _mesh.bars)
		bars.name = "GloveboxBars"
		# Made for the right side; on the left it's the same thing in a mirror.
		bars.transform = o.base.affine_inverse() * Transform3D(Basis.from_scale(Vector3(side, 1, 1)), Vector3.ZERO)
		_latch(o, side)
	for i in _seats().size():
		var s: VehicleSeat = _seats()[i]
		_heads.append([s, s.head_min, s.head_max])
	_rooms(true)

func _exit_tree() -> void:
	_rooms(false)
	if is_instance_valid(_wall):
		_wall.queue_free()

func _seats() -> Array:
	return car.get("seats")

func _doors() -> Array:
	return (car.get("openings") as Array).filter(func(o: Variant) -> bool: return is_instance_valid(o) and DOORS.has((o as Node).name))

# ---------- where things are ----------

# It leans back a little, like the seats in front of it.
static func at_z(y: float) -> float:
	return 0.165 + 0.115 * y

static func _top(x: float) -> float:
	x = absf(x)
	for i in range(1, EDGE.size()):
		if x <= EDGE[i].x:
			return lerpf(EDGE[i - 1].y, EDGE[i].y, inverse_lerp(EDGE[i - 1].x, EDGE[i].x, x))
	return RAIL

static func _wide(y: float) -> float:
	for i in range(1, EDGE.size()):
		if y >= EDGE[i].y:
			return lerpf(EDGE[i - 1].x, EDGE[i].x, clampf(inverse_lerp(EDGE[i - 1].y, EDGE[i].y, y), 0.0, 1.0))
	return EDGE[-1].x

static func _behind(p: Vector3) -> bool:
	return p.z > at_z(p.y)

# Does a line in the car's own frame go through the partition?
static func crosses(a: Vector3, b: Vector3) -> bool:
	return _cross(a, b) < 1.0

# How much of the way it gets, or INF.
static func _cross(a: Vector3, b: Vector3) -> float:
	var da := a.z - at_z(a.y)
	var db := b.z - at_z(b.y)
	if da * db >= 0.0:
		return INF
	var p := a.lerp(b, da / (da - db))
	return da / (da - db) if p.y > LOW - 0.1 and p.y < 0.90 and absf(p.x) < _wide(p.y) + 0.06 else INF

func shield_car() -> Node3D:
	return car

func stops_shot(from: Vector3, to: Vector3) -> float:
	if badge.get("on") != true:
		return INF
	var inv := car.global_transform.affine_inverse()
	return minf(_cross(inv * from, inv * to), _pane(from, to))

# The first of this car's windows in the way that isn't broken yet (tough.gd).
func _pane(from: Vector3, to: Vector3) -> float:
	var sc := get_tree().current_scene
	var glass := sc.get_node_or_null(^"Glass") if sc else null
	if glass == null or not "_hits" in glass or Geometry3D.get_closest_point_to_segment(car.global_position, from, to).distance_to(car.global_position) > 3.5:
		return INF
	var most := from.distance_to(to)
	var dir := (to - from) / maxf(most, 0.001)
	var at := from
	for i in 4:
		var p: Dictionary = glass.call("_find", at, to)
		if p.is_empty():
			return INF
		if car.is_ancestor_of(p.mi):
			return from.distance_to(p.at) / maxf(most, 0.001)
		at = (p.at as Vector3) + dir * 0.03
	return INF

func is_net(at: Vector3) -> bool:
	return (car.global_transform.affine_inverse() * at).y > RAIL

# Through the bars of a rear window? They move with their door.
func _barred(a: Vector3, b: Vector3) -> bool:
	for o: VehicleOpening in _doors():
		if not o.mounted:
			continue
		var back := o.base * o.transform.affine_inverse()
		var p := back * a
		var q := back * b
		var side := signf((o.base * o.handle).x)
		p.x *= side
		q.x *= side
		var dp := p.x - _bar_x(p.y)
		var dq := q.x - _bar_x(q.y)
		if dp * dq >= 0.0:
			continue
		var h := p.lerp(q, dp / (dp - dq))
		if h.y > 0.40 and h.y < 0.80 and h.z > 0.0 and h.z < 0.89:
			return true
	return false

static func _bar_x(y: float) -> float:
	return 0.678 - (y - 0.40) * 0.205

# The window ends in a slope at the back.
const BEND := 0.61
static func _bar_top(z: float) -> float:
	return 0.768 if z < BEND else lerpf(0.768, 0.425, (z - BEND) / (0.83 - BEND))

func in_back(who: Node) -> bool:
	var s := int(car.call("seat_of", who))
	return s >= 0 and _behind((_seats()[s] as Node3D).position)

# Nobody's head goes through it, nor out between the bars.
func _rooms(on: bool) -> void:
	for h: Array in _heads:
		if not is_instance_valid(h[0]):
			continue
		var s := h[0] as VehicleSeat
		s.head_min = h[1]
		s.head_max = h[2]
		if not on:
			continue
		var p := s.position
		if _behind(p):
			s.head_min.z = maxf(s.head_min.z, at_z(p.y) + 0.14 - p.z)
			s.head_min.x = maxf(s.head_min.x, minf(-0.52 - p.x, 0.0))
			s.head_max.x = minf(s.head_max.x, maxf(0.52 - p.x, 0.0))
		else:
			s.head_max.z = minf(s.head_max.z, at_z(p.y) - 0.12 - p.z)

# ---------- who's stuck ----------

func bolted() -> bool:
	return badge.get("on") == true and badge.get("bolt") == true

func _open() -> bool:
	for o: VehicleOpening in _doors():
		if not o.mounted or o.amount > 0.25:
			return true
	return _doors().size() < DOORS.size()

# On its roof for a while, or in pieces: then nothing holds any more.
func _wrecked() -> bool:
	if _down > 4.0:
		return true
	var gone := 0
	for m: Variant in car.get("mounts"):
		if is_instance_valid(m) and not m.mounted and (str(m.name).to_lower().contains("bumper") or m is VehicleOpening and m.blocks_when_closed or str(m.name) in ["Hood", "Trunk"]):
			gone += 1
	return gone >= 4

func stuck(who: Node) -> bool:
	return bolted() and in_back(who) and not _open() and not _wrecked()

func _me() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is Node3D and p.get("remote") != true:
			return p as Node3D
	return null

static func _hands(me: Node) -> Node:
	for c in me.get_children():
		if "target" in c and "held" in c and c.has_signal(&"target_changed"):
			return c
	return null

# The car itself lets you out when you press the key and look at nothing. This comes first.
func _input(e: InputEvent) -> void:
	var key: StringName = car.get("action_exit")
	if not e.is_action_pressed(key, false) or not Core.mouse_should_be_captured():
		return
	var me := _me()
	if me == null:
		return
	# Whatever his hands think they're on: there's no way to a front seat from here.
	if in_back(me) and car.has_method("aim_of"):
		var a: Dictionary = car.call("aim_of", me)
		if a.get("kind", "") == "seat" and not _behind((_seats()[int(a.index)] as Node3D).position):
			var h := _hands(me)
			print("[Glovebox] Police car: stopped a way to the front. Hands on ", h.get("target") if h else "nothing", ", bolt ", badge.get("bolt"), ", aims ", (car.get("_aims") as Dictionary).size())
			rattle(car.to_global(Vector3(0.0, 0.5, 0.25)))
			get_viewport().set_input_as_handled()
			return
	if not stuck(me):
		return
	var it := _hands(me)
	var on: Variant = it.get("target") if it else null
	if is_same(on, _says):
		return
	if (on == null or is_same(on, it.get("held")) or bool(it.call("exit_first"))) and bool(car.call("exit_looking", me)):
		rattle(car.to_global(Vector3(signf(car.to_local(me.global_position).x) * 0.7, 0.4, 0.6)))
		get_viewport().set_input_as_handled()

func rattle(at: Vector3) -> void:
	if Time.get_ticks_msec() < _rattled:
		return
	_rattled = Time.get_ticks_msec() + 900
	_noise(self, 1.5, RATTLE, -14.0, at)
	var me := _me()
	if me and stuck(me):
		get_node(^"/root/Core").call("toast", "The back doors only open from outside.")
	elif me and in_back(me):
		get_node(^"/root/Core").call("toast", "You can't get through the partition.")

# ---------- hands don't go through it ----------

func _physics_process(dt: float) -> void:
	if badge.get("on") != true:
		return
	_down = _down + dt if car.global_basis.y.normalized().y < 0.35 else 0.0
	var me := _me()
	if me == null or me.global_position.distance_to(car.global_position) > 6.0:
		return
	var it := _hands(me)
	if it == null or not is_instance_valid(it.get("target")) or is_same(it.get("target"), self):
		return
	var was: Node = it.get("target")
	var to: Variant = _instead(me, was)
	if is_same(to, was):
		return
	it.set("target", to)
	it.emit_signal(&"target_changed", to, _says.text if to != null else "")

# What he gets for what he's aiming at: that, one of our own answers, or nothing.
func _instead(me: Node3D, on: Node) -> Variant:
	var ray: Array = me.call("aim_ray")
	var inv := car.global_transform.affine_inverse()
	var eye: Vector3 = inv * (ray[0] as Vector3)
	var dir := (inv.basis * (ray[1] as Vector3)).normalized()
	var door: VehicleOpening = null
	var at := Vector3.INF
	var ours := on == car or car.is_ancestor_of(on)
	if on == car:
		var a: Dictionary = (car.get("_aims") as Dictionary).get(me.get_instance_id(), {})
		match a.get("kind", ""):
			"seat":
				var s := _seats()[a.index] as VehicleSeat
				at = s.position + s.cushion_offset
			"opening":
				var o := (car.get("openings") as Array)[a.index] as VehicleOpening
				at = o.base * o.handle if o.handle != Vector3.ZERO else o.position
				if DOORS.has(o.name):
					door = o
			"part":
				at = ((car.get("mounts") as Array)[a.index] as Node3D).position
			"mirror":
				at = inv * ((car.get("mirrors") as Array)[a.index] as Node3D).global_position
	else:
		var n: Node = on
		while n and not n is Node3D:
			n = n.get_parent()
		if n:
			at = inv * (n as Node3D).global_position
	if at == Vector3.INF:
		return on
	var far := maxf((at - eye).dot(dir), 0.05)
	var hit := eye + dir * far
	var mine := int(car.call("seat_of", me)) if me.get("seat") != null else -1
	# The handle of the rear window is so close to the partition that its own place doesn't tell.
	var on_door := ours and on != car and _doors().any(func(o: Node) -> bool: return o.is_ancestor_of(on))
	if mine >= 0:
		var back := _behind((_seats()[mine] as Node3D).position)
		var there := true if on_door else _behind(at) if absf(at.x) < 0.95 and at.z > -1.35 and at.z < 1.35 else back
		if ours and back != there or not ours and (crosses(eye, hit) or crosses(eye, at)):
			return null
		if not back:
			return on
		if not ours:
			return null if _barred(eye, hit) else on
		if not stuck(me):
			return on
		if door != null and door.amount <= AJAR:
			# Looking out of the window isn't trying the door.
			var x := absf(eye.x + dir.x * ((0.68 * signf(at.x) - eye.x) / dir.x)) if absf(dir.x) > 0.01 else 0.0
			var y := eye.y + dir.y * (x - absf(eye.x)) / maxf(absf(dir.x), 0.01)
			if y > 0.42:
				return null
			return _say("Locked. The back doors only open from outside", inv.affine_inverse() * (door.base * door.handle))
		if str(on.name).begins_with("Spot_glovebox_window"):
			return _say("Locked. The back windows don't go down", (on as Node3D).global_position)
		return on
	# From outside, or leaning in: the partition and the bars are in the way there too.
	if crosses(eye, hit) or _behind(eye) != _behind(at) and crosses(eye, at):
		return null
	if door == null and absf(at.x) < 0.66 and at.y > -0.1 and _barred(eye, hit):
		return null
	return on

func _say(text: String, at: Vector3) -> Node:
	_says.text = text
	_says.global_position = at
	return _says

# ---------- the bolt on the outside ----------

func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	_at = {}
	if badge.get("on") != true or not is_inside_tree():
		return INF
	var best := INF
	for l: Dictionary in _latches:
		var n := l.node as Node3D
		if not (l.door as VehicleOpening).mounted or dir.dot(n.global_basis.y) > 0.25:
			continue
		var at := n.global_position
		var along := (at - from).dot(dir)
		if along < 0.05 or along > minf(most + 0.35, 2.2) or at.distance_to(from + dir * along) > 0.055 or along > best:
			continue
		best = along
		_at = l
	return best

func can_interact(_by: Node) -> bool:
	return not _at.is_empty()

func get_interact_text() -> String:
	return "" if _at.is_empty() else ("Unlock" if badge.get("bolt") == true else "Lock") + " the rear doors for the inside"

func use_press(_by: Node) -> void:
	if _at.is_empty():
		return
	badge.call("set_bolt", badge.get("bolt") != true)
	_noise(_at.door, 0.85 if badge.get("bolt") == true else 1.05, CLICK, 0.0)

func use_release(_by: Node, _tap: bool) -> void:
	pass

func hand_target(_by: Node) -> Array:
	return [_at.node, Vector3.ZERO] if not _at.is_empty() else [self, Vector3.ZERO]

func _noise(on: Node3D, pitch: float, file: String, db: float, at := Vector3.INF) -> void:
	if not ResourceLoader.exists(file):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load(file)
	p.max_distance = 18.0
	p.pitch_scale = pitch
	p.volume_db = db
	on.add_child(p)
	if at != Vector3.INF:
		p.global_position = at
	p.finished.connect(p.queue_free)
	p.play()

# And if somebody still gets from the back to the front, the host's game puts him back.
var _sat := {}
func _watch() -> void:
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")) and not bool(net.call("is_server")) or badge.get("on") != true:
		_sat.clear()
		return
	var now := {}
	var all: Array = car.get("occupants")
	for i in all.size():
		if is_instance_valid(all[i]):
			var id: int = (all[i] as Object).get_instance_id()
			now[id] = i
			if _sat.has(id) and _behind((_seats()[_sat[id]] as Node3D).position) and not _behind((_seats()[i] as Node3D).position):
				print("[Glovebox] Police car: somebody got from the back to the front, and was put back.")
				car.call("server_set_seat", all[i], _sat[id])
				now[id] = _sat[id]
	_sat = now

func _process(dt: float) -> void:
	_watch()
	_t -= dt
	if _t <= 0.0:
		_t = 0.4
		visible = badge.get("on") == true
		for l: Dictionary in _latches:
			(l.node as Node3D).visible = visible and (l.door as VehicleOpening).mounted
		_keep_wall()
	var want := 1.0 if bolted() else 0.0
	if _shown == want:
		return
	_shown = want if _shown < 0.0 else move_toward(_shown, want, dt * 6.0)
	for l: Dictionary in _latches:
		(l.bolt as Node3D).position.z = lerpf(-0.012, 0.010, _shown)

# What lies loose in the car doesn't slide through. The car makes this shape of its inside anew whenever a door comes off.
func _keep_wall() -> void:
	var inside: Variant = car.get("cargo")
	if is_instance_valid(_wall) and not _wall.is_queued_for_deletion() or not is_instance_valid(inside) or not visible:
		return
	var pts := PackedVector3Array()
	for e in EDGE:
		for x: float in [e.x, -e.x]:
			for d: float in [-0.015, 0.015]:
				pts.append(Vector3(x, e.y, at_z(e.y) + d))
	var sh := ConvexPolygonShape3D.new()
	sh.points = pts
	_wall = CollisionShape3D.new()
	_wall.name = "GloveboxPartition"
	_wall.shape = sh
	(inside as Node).add_child(_wall)

# ---------- the model ----------

static func _show(on: Node3D, m: Mesh) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = m
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D())
	var i := MultiMeshInstance3D.new()
	i.multimesh = mm
	i.visibility_range_end = 60.0
	on.add_child(i)
	return i

static func _metal(c: Color, rough: float, shine: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = shine
	return m

func _latch(o: VehicleOpening, side: float) -> void:
	var to := o.base.affine_inverse()
	var tm := o.call("_own_triangles") as TriangleMesh
	var at := Vector3(0.82 * side, 0.195, 0.775)
	var n := Vector3(side, 0, 0)
	if tm:
		var hit := tm.intersect_ray(to * Vector3(1.2 * side, at.y, at.z), (to.basis * Vector3(-side, 0, 0)).normalized())
		if not hit.is_empty():
			at = o.base * (hit.position as Vector3)
			n = (o.base.basis * (hit.normal as Vector3)).normalized()
			n *= signf(n.x * side)
	var z := (Vector3.BACK - n * n.z).normalized()
	var l := Node3D.new()
	l.name = "GloveboxBolt"
	_show(l, _mesh.hasp)
	var bolt := _show(l, _mesh.bolt)
	bolt.name = "Bolt"
	o.add_child(l)
	l.transform = to * Transform3D(Basis(n.cross(z).normalized(), n, z).orthonormalized(), at)
	_latches.append({ door = o, node = l, bolt = bolt })

static func _pipe(st: SurfaceTool, a: Vector3, b: Vector3, r: float, sides := 8) -> void:
	var d := (b - a).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := d.cross(u)
	for i in sides:
		var n0 := u * cos(TAU * i / sides) + v * sin(TAU * i / sides)
		var n1 := u * cos(TAU * (i + 1) / sides) + v * sin(TAU * (i + 1) / sides)
		for q: Array in [[n0, a], [n1, a], [n1, b], [n0, a], [n1, b], [n0, b]]:
			st.set_normal(q[0])
			st.add_vertex((q[1] as Vector3) + (q[0] as Vector3) * r)

static func _box(st: SurfaceTool, size: Vector3, x: Transform3D) -> void:
	for i in 6:
		var n := Vector3.ZERO
		n[i % 3] = 1.0 if i < 3 else -1.0
		var u := Vector3.ZERO
		u[(i + 1) % 3] = 1.0
		var v := n.cross(u)
		st.set_normal((x.basis * n).normalized())
		for q: Vector2 in [Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			st.add_vertex(x * ((n + u * q.x + v * q.y) * size * 0.5))

static func _on(x: float, y: float) -> Vector3:
	return Vector3(x, y, at_z(y))

static func _model() -> Dictionary:
	var out := {}
	var black := _metal(Color(0.05, 0.05, 0.055), 0.45, 0.35)
	var lean := Basis(Vector3.RIGHT, atan(0.115))
	# The frame goes round on the inside of the car's own shape.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s: float in [-1.0, 1.0]:
		for i in range(1, EDGE.size()):
			var p := EDGE[i - 1] - (Vector2(PIPE, 0) if EDGE[i - 1].y < 0.8 else Vector2(PIPE * 0.5, PIPE)) if i > 1 else EDGE[0] - Vector2(0, PIPE)
			var q := EDGE[i] - (Vector2(PIPE, 0) if EDGE[i].y < 0.8 else Vector2(PIPE * 0.5, PIPE))
			_pipe(st, _on(p.x * s, p.y), _on(q.x * s, q.y), PIPE)
		_pipe(st, _on(0.17 * s, RAIL), _on(0.17 * s, _top(0.17) - PIPE), 0.009)
	_pipe(st, _on(-0.68, RAIL), _on(0.68, RAIL), PIPE)
	# Round the little window, and the rails it slides on.
	for y: float in [HATCH.position.y, HATCH.end.y]:
		_box(st, Vector3(0.34, 0.022, 0.014), Transform3D(lean, _on(0, y)))
	for x: float in [HATCH.position.x, HATCH.end.x]:
		_box(st, Vector3(0.018, HATCH.size.y, 0.012), Transform3D(lean, _on(x, HATCH.get_center().y)))
	_box(st, Vector3(0.05, 0.016, 0.03), Transform3D(lean, _on(HATCH.end.x - 0.045, HATCH.position.y + 0.03)))
	st.set_material(black)
	out.frame = st.commit()
	# Solid below, with ribs pressed into it.
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid := (RAIL + LOW) * 0.5
	_box(st, Vector3(1.29, (RAIL - LOW) / cos(atan(0.115)), 0.004), Transform3D(lean, _on(0, mid)))
	for x: float in [-0.56, -0.40, -0.24, -0.08, 0.08, 0.24, 0.40, 0.56]:
		_box(st, Vector3(0.045, (RAIL - LOW) * 0.74, 0.011), Transform3D(lean, _on(x, mid + 0.02)))
	st.set_material(_metal(Color(0.13, 0.135, 0.145), 0.6, 0.25))
	out.plate = st.commit()
	# The net.
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var xs: Array[float] = [-0.17, -0.15, 0.15, 0.17, 0.0]
	for e in EDGE:
		if e.y > RAIL:
			xs.append_array([e.x, -e.x])
	xs.sort()
	for i in range(1, xs.size()):
		var a := xs[i - 1]
		var b := xs[i]
		if b - a < 0.0005:
			continue
		if a >= HATCH.position.x - 0.001 and b <= HATCH.end.x + 0.001:
			_quad(st, a, b, RAIL, RAIL, HATCH.position.y, HATCH.position.y)
			_quad(st, a, b, HATCH.end.y, HATCH.end.y, _top(a) - 0.004, _top(b) - 0.004)
		else:
			_quad(st, a, b, RAIL, RAIL, _top(a) - 0.004, _top(b) - 0.004)
	var net := _metal(Color(0.16, 0.165, 0.175), 0.5, 0.3)
	net.albedo_texture = _weave()
	net.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	net.alpha_scissor_threshold = 0.5
	net.cull_mode = BaseMaterial3D.CULL_DISABLED
	net.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	st.set_material(net)
	out.net = st.commit()
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(st, HATCH.position.x, HATCH.end.x, HATCH.position.y, HATCH.position.y, HATCH.end.y, HATCH.end.y)
	var clear := _metal(Color(0.75, 0.85, 0.9, 0.10), 0.12, 0.0)
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(clear)
	out.pane = st.commit()
	# Bars inside a rear side window, on the right.
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var round: Array[Vector2] = [Vector2(0.05, 0.425), Vector2(0.05, 0.768), Vector2(BEND, 0.768), Vector2(0.83, 0.425), Vector2(0.05, 0.425)]
	for i in range(1, round.size()):
		var p := round[i - 1]
		var q := round[i]
		_pipe(st, Vector3(_bar_x(p.y), p.y, p.x), Vector3(_bar_x(q.y), q.y, q.x), 0.0075, 6)
	for i in range(1, 10):
		var z := 0.05 + i * 0.078
		var y := _bar_top(z)
		_pipe(st, Vector3(_bar_x(0.425), 0.425, z), Vector3(_bar_x(y), y, z), 0.0055, 6)
	st.set_material(black.duplicate())
	out.bars = st.commit()
	((out.bars as ArrayMesh).surface_get_material(0) as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED    # it's mirrored on the left
	# The bolt: a plate with two eyes, and a rod with a knob that slides through them.
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(st, Vector3(0.034, 0.004, 0.064), Transform3D(Basis(), Vector3(0, 0.0025, 0)))
	for z: float in [-0.021, 0.021]:
		_box(st, Vector3(0.018, 0.013, 0.009), Transform3D(Basis(), Vector3(0, 0.008, z)))
	st.set_material(_metal(Color(0.5, 0.51, 0.53), 0.35, 0.8))
	out.hasp = st.commit()
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_pipe(st, Vector3(0, 0.009, -0.034), Vector3(0, 0.009, 0.034), 0.0042)
	_box(st, Vector3(0.007, 0.007, 0.002), Transform3D(Basis(Vector3.BACK, PI * 0.25), Vector3(0, 0.009, 0.034)))
	_pipe(st, Vector3(0, 0.009, 0), Vector3(0, 0.022, 0), 0.0032)
	_box(st, Vector3(0.010, 0.006, 0.010), Transform3D(Basis(), Vector3(0, 0.022, 0)))
	st.set_material(_metal(Color(0.75, 0.76, 0.78), 0.25, 0.9))
	out.bolt = st.commit()
	return out

# From x a to b, and its lower and upper edge at both.
static func _quad(st: SurfaceTool, a: float, b: float, la: float, lb: float, ha: float, hb: float) -> void:
	for p: Vector2 in [Vector2(a, la), Vector2(a, ha), Vector2(b, hb), Vector2(a, la), Vector2(b, hb), Vector2(b, lb)]:
		st.set_normal(Vector3(0, -0.114, 0.993))
		st.set_uv(Vector2(p.x / 0.038, p.y / 0.024))
		st.add_vertex(_on(p.x, p.y))

# Expanded steel: diamonds, worked out for every size of the picture on its own, so that the thin wires don't get lost.
static func _weave() -> ImageTexture:
	var data := PackedByteArray()
	var size := 128
	var steep := sqrt(1.0 / (0.038 * 0.038) + 1.0 / (0.024 * 0.024))
	var n := size
	while n >= 1:
		var px := 0.030 / n
		for y in n:
			for x in n:
				var u := (x + 0.5) / n
				var v := (y + 0.5) / n
				var d := minf(absf(fposmod(u + v + 0.5, 1.0) - 0.5), absf(fposmod(u - v + 0.5, 1.0) - 0.5)) / steep
				var a := clampf(0.5 + (0.0014 - d) / px, 0.0, 1.0) if n >= 8 else 0.42
				var light := int(clampf(235.0 - d / 0.0014 * 70.0, 120.0, 235.0))
				data.append_array([light, light, light, int(a * 255.0)])
		n >>= 1
	return ImageTexture.create_from_image(Image.create_from_data(size, size, true, Image.FORMAT_RGBA8, data))
