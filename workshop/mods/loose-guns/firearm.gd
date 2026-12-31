extends "res://addons/tld_items/tld_firearm.gd"
# The game's guns, also while they're carried loosely.

const Hold := preload("hold.gd")
const Shield := preload("shield.gd")

static var loose_on := true
const KICK := 1.6        # how hard a shot throws the gun back in your hands, for each kilogram

func _loose() -> RigidBody3D:
	var it := _interactor()
	if not loose_on or it == null or not is_instance_valid(it.held) or it.held_mode != Interactor.CarryMode.PHYSICS or it.held.has_meta(&"climb_hidden"):
		return null
	return it.held if kind_of(it.held) != "" else null

func _held() -> RigidBody3D:
	var b := super()
	return b if b else _loose()

# Where it's carried is up to the player, so it isn't put in shooting position. The hands do go where they belong on it.
func _pose(b: RigidBody3D, dt: float) -> void:
	if b != _loose():
		super(b, dt)
	elif Hold.can(self, b):
		_hands(b, _grip(b, "RHPos", Vector3.ZERO))

# Backwards along the barrel, which is how the game asks for it.
# The game only shows the fingers how to close on the revolver. On the long guns it puts the wrist where the palm should be, so the
# hand reached out past the grip. Each one: the middle of the grip, which way it runs down, and the middle of the wood in front.
const GRIPS := {
	"geppityu": [Vector3(0, -0.058, 0.208), Vector3(0, -1, 0.18), Vector3(0, 0.004, -0.10)],
}
const WRAP := [1.25, 1.40, 1.0]
const TRIGGER := [0.40, 0.95, 0.70]
const PULLED := [0.52, 1.20, 0.90]

func _hands(b: RigidBody3D, grip: Vector3) -> void:
	super(b, grip)
	var g: Array = GRIPS.get(str(_w(b).get("kind", "")), [])
	var gp := get_parent().get_node_or_null(^"Grab/Grip")
	if g.is_empty() or gp == null:
		return
	var bb := b.global_basis.orthonormalized()
	var down := (bb * (g[1] as Vector3)).normalized()
	var fwd := -bb.z
	fwd = (fwd - down * fwd.dot(down)).normalized()
	var right := bb.x
	var pull := 1.0 if _pulling else 0.0
	var index := []
	for j in 3:
		index.append(lerpf(TRIGGER[j], PULLED[j], pull))
	var mid := b.to_global(g[0])
	var poses := { r = [mid + right * 0.030 - fwd * 0.066 + down * 0.012, (fwd - right * 0.08).normalized(), -right, index, WRAP, 0.5] }
	if not (_r_down or _fr(b) > 0.05):
		var at := b.to_global(g[2])
		poses.l = [at - right * 0.034 - fwd * 0.058 - bb.y * 0.036, (fwd + right * 0.12 + bb.y * 0.16).normalized(), (right + bb.y * 0.45).normalized(), WRAP, WRAP, 0.45]
	var si := player.find_children("*", "CharacterStandIn", true, false)
	var hands: Array = si[0].get("hands") if not si.is_empty() else []
	for i in 2:
		var side := "r" if i == 1 else "l"
		if not poses.has(side) or i == 0 and _left_busy():
			poses.erase(side)
			continue
		var p: Vector3 = poses[side][0]
		(player.get("hand_anchor") as Array)[i] = b
		(player.get("hand_local") as Array)[i] = b.to_local(p)
		if i < hands.size() and is_instance_valid(hands[i]):
			(hands[i] as Node3D).global_position = p
		poses[side] = (poses[side] as Array).slice(1)
	gp.set("hands", 2)
	gp.set("poses", poses)
	gp.set("poses_frame", Engine.get_process_frames())

func cam_fwd() -> Vector3:
	var b := _loose()
	return b.global_basis.z.normalized() if b else super()

func _ray(b: RigidBody3D, from: Vector3, dir: Vector3, energy: float, first: bool) -> void:
	var cam := get_viewport().get_camera_3d()
	if b == _loose() and cam:
		dir = (b.global_basis.orthonormalized() * (cam.global_basis.orthonormalized().inverse() * dir)).normalized()
		var g := _root(b)
		var muzzle := g.get_node_or_null(NodePath(str(_w(b).muzzle))) as Node3D if g else null
		from = muzzle.global_position if muzzle else b.global_position
		if first:
			b.apply_impulse(-dir * b.mass * KICK, from - b.global_position)
	var car := _my_car()
	if _shielded(car, b, from, dir):
		return
	var chutes := get_node_or_null(^"/root/Glovebox/parachute")
	if chutes:
		chutes.call("bullet", from, dir, FAR)
	if car:
		var m := _lag(car)
		from = m.affine_inverse() * _out_of(car, b, m * from, (m.basis * dir).normalized())
	for i in 4:
		var next: Array = _at_cars(car, b, from, dir, energy)
		if next.is_empty():
			return           # it hit a tire or somebody in a car
		var on: bool = not next[2] and not (next[0] as Vector3).is_equal_approx(from)
		from = next[0]       # in at one window and out at another
		dir = next[1]
		if not on:
			break
	super(b, from, dir, energy, first)

# What you see of a car is a moment behind where it is for the game: at 100 km/h that's up to half a metre. You aim at what you see,
# so a shot is moved along to where the car is. This takes it from the one to the other.
static func _lag(car: Node3D) -> Transform3D:
	return car.global_transform * car.get_global_transform_interpolated().affine_inverse() if car.is_physics_interpolated_and_enabled() else Transform3D()

# ---------- shooting from inside your own car ----------
# The game shoves whatever a bullet hits, very hard. From inside that was your own car: it took off. A bullet can't push
# the car it was fired in, and it does go out through a window.

func _my_car() -> Node3D:
	if player == null:
		return null
	var seat: Variant = player.get("seat")
	var v: Variant = seat.get("vehicle") if is_instance_valid(seat) else null
	if not is_instance_valid(v) and player.has_method("standing_on"):
		v = player.call("standing_on")
	return _car_of(v) if is_instance_valid(v) else null

func _car_of(o: Variant) -> Node3D:
	var n := o as Node
	while n:
		if n.is_in_group(&"vehicle"):
			return n as Node3D
		n = n.get_parent()
	for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if o != null and is_same(v.get("ghost"), o):
			return v as Node3D
	return null

func _hit(o: Node, at: Vector3, normal: Vector3, dir: Vector3, energy: float) -> void:
	# A bullet makes a hole in a car, it doesn't move one. The game's shove is strong enough to turn it over.
	if o is RigidBody3D and _car_of(o) != null and not o.has_method("shot") and not o.has_method("hurt"):
		_hit_fx(HIT_HARD, at, dir, 0.0)
		return
	super(o, at, normal, dir, energy)

const OUT := 3.5
const FAR := 250.0

# What can be seen of a car and where, looked up once for all the pellets of a shot: [mesh, its box]
static var _lists := {}
static func _shown(car: Node3D) -> Array:
	var now := Engine.get_process_frames()
	var had: Array = _lists.get(car.get_instance_id(), [])
	if not had.is_empty() and had[0] == now:
		return had[1]
	if _lists.size() > 40:
		_lists.clear()
	var out := []
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if m.mesh != null and m.is_visible_in_tree() and not _is_air(m) and not str(m.name).begins_with("GloveboxBannerStrip") and not _inside_person(m, car):
			out.append([m, (m.global_transform * m.mesh.get_aabb()).grow(0.01)])
	_lists[car.get_instance_id()] = [now, out]
	return out

# Its triangles in metres: some meshes are drawn tiny and blown up, and those can't be searched as they are.
static func _solid(m: MeshInstance3D) -> TriangleMesh:
	var sc := m.global_basis.get_scale()
	if absf(sc.x) < 1e-6 or absf(sc.y) < 1e-6 or absf(sc.z) < 1e-6:
		return null
	return VehicleMount._tri_mesh(m.mesh, sc)

# The places where a line goes through a mesh, near to far.
static func _through(m: MeshInstance3D, from: Vector3, to: Vector3) -> Array:
	var out := []
	var t := _solid(m)
	if t == null:
		return out
	var x := Transform3D(m.global_basis * Basis.from_scale(Vector3.ONE / m.global_basis.get_scale()), m.global_position)
	var inv := x.affine_inverse()
	var a := inv * from
	var z := inv * to
	var on := (z - a).normalized() * 0.004
	for i in 8:
		if a.distance_squared_to(z) < 0.0001:
			break
		var hit := t.intersect_segment(a, z)
		if hit.is_empty():
			break
		out.append(x * (hit.position as Vector3))
		a = (hit.position as Vector3) + on
	return out

# Getting a car's triangles takes a moment. While you hold a gun that's done bit by bit for the cars around you,
# so that the first shot doesn't stutter.
var _todo := []
var _done := {}
var _look_t := 0.0
func _get_ready(dt: float) -> void:
	_look_t -= dt
	if _look_t <= 0.0 and _todo.is_empty():
		_look_t = 1.5
		for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
			if v is Node3D and player is Node3D and (v as Node3D).global_position.distance_to((player as Node3D).global_position) < 70.0:
				for e: Array in _shown(v as Node3D):
					var m := e[0] as MeshInstance3D
					var k := [m.mesh.get_instance_id(), m.global_basis.get_scale().snapped(Vector3.ONE * 0.01)]
					if not _done.has(k):
						_done[k] = true
						_todo.append(m)
	var t := Time.get_ticks_usec()
	while not _todo.is_empty() and Time.get_ticks_usec() - t < 1500:
		var m: Variant = _todo.pop_back()
		if is_instance_valid(m) and m.is_inside_tree() and m.mesh:
			_solid(m)

func _process(dt: float) -> void:
	super(dt)
	if _held() != null:
		_get_ready(dt)

# ---------- partitions ----------

# Does it end at the partition of a car? Only when nothing and nobody is in front of that: then it's an ordinary shot.
func _shielded(mine: Node3D, b: RigidBody3D, seen_from: Vector3, seen_dir: Vector3) -> bool:
	var w: Dictionary = Shield.first(get_tree(), seen_from, seen_from + seen_dir * FAR)
	if w.is_empty():
		return false
	var car := w.car as Node3D
	var lag := _lag(car)
	var from := lag * seen_from
	var dir := (lag.basis * seen_dir).normalized()
	w = Shield.first(get_tree(), from, from + dir * FAR)
	if w.is_empty() or w.car != car:
		return false
	var at: Vector3 = w.at
	var t: float = w.t
	var sat: Dictionary = SEATED.along(player, from, at, true)
	if not sat.is_empty():
		return false
	var q := PhysicsRayQueryParameters3D.create(from, at, Layers.WORLD | Layers.PROPS | Layers.CHARACTERS, [b.get_rid(), (player as CollisionObject3D).get_rid()])
	var space := player.get_world_3d().direct_space_state
	for i in 12:
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var o := hit.collider as Node
		if o == null or not o.has_meta(&"parked_in") and _car_of(o) != car:
			return false
		q.exclude += [hit.rid]
	if mine and mine != car and _out_of(mine, b, from, dir).is_equal_approx(from):
		return false             # it doesn't even get out of his own car
	for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if v == mine and v != car or not v is Node3D or not (v as Node3D).is_visible_in_tree():
			continue
		var c := (v as Node3D).global_position
		if Geometry3D.get_closest_point_to_segment(c, from, at).distance_to(c) > 9.0:
			continue
		var s := _seen_on(v as Node3D, from, dir, t - 0.02)
		if s.man != null or s.wheel != null and v != mine:
			return false
		if s.t < INF and v != mine:
			if v != car:
				return false
			# The bodywork stops it before that. Whoever sits behind the partition is safe either way.
			at = from + dir * float(s.t)
			t = s.t
			w.solid = true
			if car.has_method("shot_at"):
				car.call("shot_at", at, dir)
			var locks := get_node_or_null(^"/root/Glovebox/locks")
			if locks and locks.has_method("shot"):
				locks.call("shot", car, from, dir, at)
	var glass := get_tree().current_scene.get_node_or_null(^"Glass")
	if glass:
		glass.call("strike", from, at, 1.0)
	if w.solid:
		_mark_all(at, -dir, dir, 0.5 if int(_w(b).shot_count) > 1 else 1.0)
	_hit_fx(HIT_HARD, at, dir, 0.0)
	return true

# ---------- shooting at cars ----------
# For the game a car is one closed box. Here a bullet hits what you see: it goes in through the windows and it finds the tires.

# Gives back where the bullet goes on from, which way, and whether it's stopped by the car it's at. Nothing when it's done.
func _at_cars(mine: Node3D, b: RigidBody3D, seen_from: Vector3, seen_dir: Vector3, energy: float) -> Array:
	var from := seen_from
	var dir := seen_dir
	var near := []
	for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if v == mine or not v is Node3D or not (v as Node3D).is_visible_in_tree():
			continue
		var c := (v as Node3D).global_position
		var along := (c - from).dot(dir)
		if along > -9.0 and along < FAR and (from + dir * maxf(along, 0.0)).distance_to(c) < 9.0:
			near.append([along, v])
	if near.is_empty():
		return [from, dir, false]
	near.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * FAR, Layers.WORLD | Layers.PROPS | Layers.CHARACTERS, [b.get_rid(), (player as CollisionObject3D).get_rid()])
	var wall := player.get_world_3d().direct_space_state.intersect_ray(q)
	# What lies about in a car, on the seats or in the trunk, doesn't save anybody.
	for i in 12:
		if wall.is_empty() or not wall.collider is Node or not (wall.collider as Node).has_meta(&"parked_in"):
			break
		q.exclude += [wall.rid]
		wall = player.get_world_3d().direct_space_state.intersect_ray(q)
	var most := from.distance_to(wall.position) if not wall.is_empty() else FAR
	for n: Array in near:
		var car := n[1] as Node3D
		var lag := _lag(car)
		from = lag * seen_from
		dir = (lag.basis * seen_dir).normalized()
		var s := _seen_on(car, from, dir, minf(most, float(n[0]) + 12.0))
		# A player in there: the game's own code hits him, and breaks the window on the way.
		var sat: Dictionary = SEATED.along(player, from, from + dir * minf(most, float(n[0]) + 12.0), true)
		if not sat.is_empty() and is_same(sat.vehicle, car) and float(sat.t) < minf(float(s.t), float(s.man_t)):
			return [seen_from, seen_dir, false]
		var man: Variant = s.man
		var tire: Variant = s.wheel
		var glass := get_tree().current_scene.get_node_or_null(^"Glass")
		# The locks mod wants to know: a bullet close by a lock breaks it.
		if man == null and tire == null and s.t < INF and car.has_method("shot_at"):
			car.call("shot_at", from + dir * float(s.t), dir)
		if man == null and tire == null and (s.t < INF or not s.panes.is_empty()):
			var locks := get_node_or_null(^"/root/Glovebox/locks")
			if locks and locks.has_method("shot"):
				var at: Vector3 = from + dir * float(s.t) if s.t < INF else s.panes[0]
				if not s.panes.is_empty() and from.distance_to(s.panes[0]) < s.t:
					at = s.panes[0]
				locks.call("shot", car, from, dir, at)
		if man == null and tire == null and (s.t < INF or s.panes.is_empty() and not s.box):
			if s.t < INF:
				return [from, dir, true]      # the bodywork stops it
			continue
		var stop: float = s.man_t if man != null else s.t
		for p: Vector3 in s.panes:
			if from.distance_to(p) < stop and glass:
				glass.call("strike", p - dir * 0.15, p + dir * 0.03, 1.0)
		if man != null:
			# In the head is dead, with any gun.
			_hit(man, from + dir * stop, -dir, dir, energy * (20.0 if s.get("head", false) else 1.0))
			return []
		if tire != null:
			var flats := get_node_or_null(^"/root/Glovebox/flat-tires")
			_mark_all(from + dir * stop, -dir, dir, 0.6)
			_hit_fx(HIT_HARD, from + dir * stop, dir, 0.0)
			if flats:
				flats.call("pop", car, tire)
			return []
		return [seen_from + seen_dir * minf(s.out, maxf(most - 0.05, 0.0)), seen_dir, false]
	return [seen_from, seen_dir, false]

# The first thing of a car a bullet runs into, and the windows it goes through before that.
func _seen_on(car: Node3D, from: Vector3, dir: Vector3, most: float) -> Dictionary:
	var out: Dictionary = { t = INF, wheel = null, man = null, man_t = INF, panes = [], box = false, out = 0.0 }
	var to := from + dir * most
	var seen := _shown(car)
	var holes: Array[Vector3] = []       # where it goes through a window, whether there's still glass in it or not
	var whole := AABB(car.global_position - Vector3.ONE * 0.5, Vector3.ONE) if seen.is_empty() else seen[0][1] as AABB
	for e: Array in seen:
		whole = whole.merge(e[1])
	if not whole.grow(0.3).intersects_segment(from, to):
		return out
	var glass := get_tree().current_scene.get_node_or_null(^"Glass")
	if glass and glass.has_method("_find"):
		var at := from
		for i in 4:
			var p: Dictionary = glass.call("_find", at, to)
			if p.is_empty():
				break
			at = (p.at as Vector3) + dir * 0.03
			if car.is_ancestor_of(p.mi):
				out.panes.append(p.at)
		holes = _windows(glass, car, from, to)
	var hit_mesh: MeshInstance3D = null
	var metal := INF       # the first of the car's own panels. Seats, carpets and trim don't stop a bullet.
	var panels := _panels(car)
	for e: Array in seen:
		if not (e[1] as AABB).intersects_segment(from, to):
			continue
		var m := e[0] as MeshInstance3D
		for w: Vector3 in _through(m, from, to):
			if out.panes.any(func(p: Vector3) -> bool: return p.distance_to(w) < 0.05):
				continue
			if from.distance_to(w) < out.t:
				out.t = from.distance_to(w)
				hit_mesh = m
			if panels.is_empty() and not _soft(m) or panels.has(m):
				metal = minf(metal, from.distance_to(w))
			break
	if hit_mesh:
		var at: Vector3 = from + dir * float(out.t)
		for w: Variant in (car.get("wheels") if car.get("wheels") is Array else []):
			if not is_instance_valid(w) or not w.mounted or w.has_meta(&"no_tyre"):
				continue
			var hub: Variant = w.get("hub")
			if w.is_ancestor_of(hit_mesh) or is_instance_valid(hub) and hub.is_ancestor_of(hit_mesh):
				var l: Vector3 = w.global_transform.affine_inverse() * at
				if VehiclePart.is_tyre(hit_mesh) or Vector2(l.y, l.z).length() > float(w.radius) * 0.7:
					out.wheel = w
				break
	# Once it's in through a window the wheel, the mirror and the dashboard don't save him.
	var through := false
	for h: Vector3 in holes:
		through = through or from.distance_to(h) < metal + 0.03
	# Whoever sits in there. Players are the game's own business.
	for o: Variant in (car.get("occupants") if car.get("occupants") is Array else []):
		if not is_instance_valid(o) or not o is Node3D or o.is_in_group(&"player") or not o.has_method("shot") or not o.has_method("eye_position_physics"):
			continue
		var eye: Vector3 = o.call("eye_position_physics")
		var up := car.global_basis.y.normalized()
		# His head hangs a little behind his eyes. Asked for it, the game says where it was drawn last, and a car that drives has left there.
		var head := eye + up * 0.085 + car.global_basis.z.normalized() * 0.105
		for part: Array in [[head - up * 0.05, head + up * 0.06, 0.15], [eye - up * 0.28, eye - up * 0.68, 0.22]]:
			var pts := Geometry3D.get_closest_points_between_segments(from, to, part[0], part[1])
			if pts[0].distance_to(pts[1]) < float(part[2]):
				var t := maxf(from.distance_to(pts[0]) - float(part[2]) * 0.7, 0.0)
				if t < out.man_t and (through or t < metal + 0.12):
					out.man_t = t
					out.man = o
					out.head = part[2] < 0.2
	if out.t < INF and out.man == null:
		return out
	# Past the box the game has for it.
	var space := player.get_world_3d().direct_space_state
	var p := from
	for i in 14:
		var q := PhysicsRayQueryParameters3D.create(p, to, Layers.VEHICLES)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or _car_of(hit.collider) != car:
			break
		out.box = true
		p = (hit.position as Vector3) + dir * 0.02
	out.out = from.distance_to(p)
	return out

static func _windows(glass: Node, car: Node3D, from: Vector3, to: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not glass.has_method("_islands_of") or not glass.has_method("_seg_tris"):
		return out
	for r: Variant in glass.get("_meshes"):
		var mi := (r as WeakRef).get_ref() as MeshInstance3D if r is WeakRef else null
		if mi == null or not car.is_ancestor_of(mi):
			continue
		var inv := mi.global_transform.affine_inverse()
		var a := inv * from
		var b := inv * to
		for p: Variant in glass.call("_islands_of", mi):
			if not ((p as Dictionary).aabb as AABB).grow(0.02).intersects_segment(a, b):
				continue
			var t := float(glass.call("_seg_tris", a, b, mi, p))
			if t <= 1.0:
				out.append(from.lerp(to, t))
	return out

static func _inside_person(n: Node, car: Node) -> bool:
	while n and n != car:
		if n is CharacterController:
			return true
		n = n.get_parent()
	return false

# Beams of light and the like don't stop anything.
# The painted ones. Empty for a car that doesn't say which those are.
static func _panels(car: Node) -> Dictionary:
	var out := {}
	var cond: Variant = car.get("_cond")
	if cond is Dictionary:
		for piece: Variant in cond:
			for s: Variant in cond[piece]:
				if s is Array and s.size() > 2 and is_instance_valid(s[0]) and (str(s[2]) == "lada" or str(s[2]) == "busfem" or str(s[2]).ends_with("paint")):
					out[s[0]] = true
	return out

static func _soft(m: Node) -> bool:
	var n := str(m.name).to_lower()
	for w: String in ["seat", "cushion", "carpet", "interior", "leather", "rubber", "belt", "curtain", "pillow", "plastic"]:
		if n.contains(w):
			return true
	return false

static func _is_air(m: MeshInstance3D) -> bool:
	var mat := m.get_active_material(0) as BaseMaterial3D
	return mat != null and mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and (mat.blend_mode == BaseMaterial3D.BLEND_MODE_ADD or mat.albedo_color.a < 0.3)

# Where the shot leaves the car, when there's only glass or air in the way. Otherwise where it began.
func _out_of(car: Node3D, b: RigidBody3D, from: Vector3, dir: Vector3) -> Vector3:
	if not SEATED.along(player, from, from + dir * OUT, true).is_empty():
		return from      # somebody sits there
	var glass := get_tree().current_scene.get_node_or_null(^"Glass")
	var pane := {}
	if glass and glass.has_method("_find"):
		pane = glass.call("_find", from, from + dir * OUT)
		if not pane.is_empty() and not car.is_ancestor_of(pane.mi):
			pane = {}
	for e: Array in _shown(car):
		var m := e[0] as MeshInstance3D
		if not (e[1] as AABB).intersects_segment(from, from + dir * OUT) or b.is_ancestor_of(m) or player.is_ancestor_of(m):
			continue
		for w: Vector3 in _through(m, from, from + dir * OUT):
			if pane.is_empty() or w.distance_to(pane.at) > 0.05:
				return from      # metal
	# Past the car's own shape, which doesn't have holes where the windows are.
	var out := from
	var space := player.get_world_3d().direct_space_state
	for i in 12:
		var q := PhysicsRayQueryParameters3D.create(out, from + dir * OUT, Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CHARACTERS, [b.get_rid(), (player as CollisionObject3D).get_rid()])
		var hit := space.intersect_ray(q)
		if hit.is_empty() or _car_of(hit.collider) != car:
			break
		out = (hit.position as Vector3) + dir * 0.02
	if not pane.is_empty():
		glass.call("strike", from, (pane.at as Vector3) + dir * 0.03, 1.0)
		if from.distance_to(out) < from.distance_to(pane.at):
			out = (pane.at as Vector3) + dir * 0.03
	return out

# ---------- the machine pistol's ammo box ----------

const MAG := 30
const BOX := MAG * 4

# A fresh magazine out of the box, and what was left in the old one goes back in.
func _swap_mag(b: RigidBody3D, box: Node3D) -> void:
	var left := _ammo(b) if _has_mag(b) else 0
	var take := mini(MAG - left, box_rounds(box))
	if take <= 0:
		return
	box.set_meta(&"fa_rounds", box_rounds(box) - take)
	b.set_meta(&"fa_ammo", left + take)
	b.set_meta(&"fa_mag", true)
	_play(_sounds(b).get("reload", ""), b.global_position, -4.0)
	_send_state(b, true)
	_send_box(box)

func prompt_text() -> String:
	var b := _held()
	if b == null or str(_w(b).get("kind", "")) != "geppityu":
		return super()
	var tips: Array[String] = []
	var box := _box_in_view(b)
	if box and box_rounds(box) <= 0:
		tips.append("Empty")
	if box == null or box_rounds(box) <= 0:
		box = _box_in_slots(b)
	if box and _ammo(b) < MAG:
		tips.append(Controls.hint("{tld_reload}  Reload (%d rounds in the box)") % box_rounds(box))
	tips.append(Controls.hint("{tld_hand}  Fire (%d)") % _ammo(b) if _ammo(b) > 0 or box else Controls.hint("Look at a box of its ammo and press {tld_reload} to load"))
	return "   ".join(tips)
