extends RefCounted
# What your hands do in the world: point, pick up, pull, hold and throw, and where the arms are for you and everybody else.

const Track := preload("track.gd")
const LAYERS := Layers.WORLD | Layers.PROPS | Layers.INTERACT | Layers.VEHICLES
const TOUCH := 0.11          # metres around the palm you can feel
const BIG := 9.0             # kg. Up to this it sticks to your hand, heavier things are dragged along
const WRIST := Vector3(0, 0.075, 0.012)      # from the palm back to the wrist, as the grip sees it
const SHOULDER := 0.24
const SLIDE := 0.22          # seconds in which something goes from where it lay to how you hold it

# The game asks where you aim. Through this the answer is: where the hand points.
class Rig extends CameraRig:
	func is_third_person_view() -> bool:
		return true

	# It belongs to no player, so the game's own way of working these out would fall over.
	func physics_view() -> Transform3D:
		return camera.global_transform if is_instance_valid(camera) else Transform3D()

	func look_scale() -> float:
		return 1.0

var mod: Node
var pl: Node3D
var it: Node
var main := 1                # the hand that did something last
var holding := -1            # the hand that has the thing the game says you hold
var keep := false            # squeeze once to pick up, once more to let go
var using := [false, false]  # that hand keeps the interact key down
var support := -1            # the other hand on a long gun
var dot: MeshInstance3D
var aim_cam: Camera3D
var _rig: Rig
var _squeezed := [false, false]
var _want := -1              # a grip waits for the next look at what's there
var _want_t := 0
var _rel := Transform3D()    # how the thing lies in the palm
var _touched := false
var _twist := Basis()
var _line := Vector3.ZERO    # from the palm to the barrel
var _spots := [Transform3D(), Transform3D()]
var _phys := [Transform3D(), Transform3D()]
var _aims := [Transform3D(), Transform3D()]
var _door_t := 0.0
var _seen := Vector3.INF     # where the pulling hand was, seen from your eyes
var _since := 0              # when it was picked up
var _last := Transform3D()   # where the hand had it last
var _thrown: RigidBody3D
var _thrown_t := 0
var _hud: Node

func start(player: Node3D) -> void:
	pl = player
	it = pl.get_node_or_null(^"Interactor")
	if aim_cam == null:
		aim_cam = Camera3D.new()
		aim_cam.current = false
		mod.add_child(aim_cam)
		_rig = Rig.new()
		_rig.camera = aim_cam
		dot = MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 0.006
		s.height = 0.012
		s.radial_segments = 10
		s.rings = 5
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1, 1, 1, 0.85)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.no_depth_test = true
		m.render_priority = 60
		dot.layers = Layers.R_MAIN_ONLY
		s.material = m
		dot.mesh = s
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dot.top_level = true
		dot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mod.add_child(dot)
	pl.set("_rig", _rig)
	if it and not it.is_connected(&"dropped", _dropped):
		it.connect(&"dropped", _dropped)

func stop() -> void:
	if is_instance_valid(pl):
		pl.set("_rig", null)
	if is_instance_valid(it) and it.is_connected(&"dropped", _dropped):
		it.disconnect(&"dropped", _dropped)
	for i in 2:
		_let_use(i)
	if dot:
		dot.visible = false
	pl = null
	it = null
	holding = -1
	support = -1

func close() -> void:
	stop()
	if _rig:
		_rig.camera = null
		_rig.free()
		_rig = null

func held() -> RigidBody3D:
	var h: Variant = it.get("held") if is_instance_valid(it) else null
	return h as RigidBody3D if is_instance_valid(h) and h is RigidBody3D else null

func fixed() -> bool:
	return held() != null and int(it.get("held_mode")) == Interactor.CarryMode.FIXED

# The palm in the world: as it's drawn, or as the physics has it.
func palm(i: int, drawn: bool) -> Vector3:
	return (_spots[i] if drawn else _phys[i]).origin

func grip(i: int) -> Transform3D:
	return _spots[i]

func aim(i: int) -> Transform3D:
	return _aims[i]

func track(i: int) -> Track.Hand:
	return mod.track.hands[i]

# A hand that's in the air and not just lying on your desk next to a real steering wheel.
func alive(i: int) -> bool:
	var h := track(i)
	return h.on and not (mod.cockpit.real() and mod.cockpit.car != null and h.still > 2.5)

func place(drawn: bool) -> void:
	var f: Transform3D = mod.body.frame(drawn)
	for i in 2:
		var h := track(i)
		var g: Transform3D = f * mod.body.now(h.grip)
		if drawn:
			_spots[i] = g
			_aims[i] = f * mod.body.now(h.aim)
		else:
			_phys[i] = g

# ---------- pointing ----------

# In every step of the physics: the game looks where the hand points, or at what it touches.
func point() -> void:
	place(false)
	var i := holding if holding >= 0 and fixed() else main
	var h := track(i)
	if not h.on:
		var e: Vector3 = pl.call("eye_position_physics")
		aim_cam.global_transform = Transform3D(pl.call("look_basis_physics"), e)
		return
	var f: Transform3D = mod.body.frame(false)
	var a: Transform3D = f * mod.body.now(h.aim)
	var from := a.origin
	var way := -a.basis.z
	if holding < 0 or i != holding:
		var t := _touching(i)
		if t.is_finite():
			var p := palm(i, false)
			var eye: Vector3 = pl.call("eye_position_physics")
			way = (t - eye).normalized()
			from = t - way * minf(0.4, t.distance_to(eye))
			if way.length() < 0.5:
				way = -a.basis.z
				from = p
	aim_cam.global_transform = Transform3D(_look(way, a.basis.y), from)

static func _look(way: Vector3, up: Vector3) -> Basis:
	if absf(way.normalized().dot(up.normalized())) > 0.98:
		up = Vector3.UP if absf(way.normalized().y) < 0.9 else Vector3.RIGHT
	return Basis.looking_at(way, up)

func _touching(i: int) -> Vector3:
	var q := PhysicsShapeQueryParameters3D.new()
	var s := SphereShape3D.new()
	s.radius = TOUCH
	q.shape = s
	q.transform = Transform3D(Basis(), palm(i, false))
	q.collision_mask = Layers.PROPS | Layers.INTERACT | Layers.VEHICLES
	q.collide_with_areas = true
	var ex: Array[RID] = [(pl as CollisionObject3D).get_rid()]
	var b := held()
	if b:
		ex.append(b.get_rid())
	q.exclude = ex
	var sp := pl.get_world_3d().direct_space_state
	var best := Vector3.INF
	var far := INF
	for r in sp.intersect_shape(q, 12):
		var c := r.collider as Node3D
		if c == null:
			continue
		var at := palm(i, false)
		# A small thing is felt before the car it lies in.
		var d := 1.0
		if c is Area3D:
			d = 0.2 + c.global_position.distance_to(at)
			at = c.global_position if c.global_position.distance_to(at) < 0.2 else at
		elif c is RigidBody3D and (c as RigidBody3D).collision_layer & Layers.VEHICLES == 0:
			d = c.global_position.distance_to(at) * 0.5
			at = c.global_position if c.global_position.distance_to(at) < 0.25 else at
		if d < far:
			far = d
			best = at
	return best

# ---------- the grip ----------

func update(dt: float) -> void:
	place(true)
	if not is_instance_valid(it):
		return
	var b := held()
	if b == null:
		holding = -1
		support = -1
	elif holding < 0:
		holding = main if track(main).on else 1      # picked up some other way
		_took(b, false)
	for i in 2:
		var h := track(i)
		var on := h.on and h.squeeze > (0.35 if _squeezed[i] else 0.6)
		if on == _squeezed[i]:
			continue
		_squeezed[i] = on
		if on:
			_take(i)
		else:
			_let(i)
	if _want >= 0 and Engine.get_physics_frames() - _want_t >= 2:
		var i := _want
		_want = -1
		if _squeezed[i]:
			_grab(i)
	_door_t -= dt
	for i in 2:
		if using[i] and not _squeezed[i] and not track(i).top:
			_let_use(i)
		elif using[i] and _door_t <= 0.0 and it.get("_door") != null:
			# Doors follow the hand by themselves (see the doors mod). A crank or a sun visor wants the mouse, so the hand's way across
			# your view is told as one.
			var f: Basis = (pl.call("look_basis") as Basis).inverse()
			var way: Vector3 = (f * (palm(i, true) - mod.eye())).normalized()
			if _seen == Vector3.INF:
				_seen = way
			var by := Vector2(way.x - _seen.x, _seen.y - way.y) / maxf(Core.mouse_look(Vector2.ONE).x, 0.0001)
			_seen = way
			mod.body.fake = true
			mod.keys.mouse(by + Vector2(0.01, 0.0))

func _take(i: int) -> void:
	if mod.ui.wants(i):
		return
	if holding == i and keep:
		_drop(i)
		return
	if mod.cockpit.take(i):
		return
	var b := held()
	if b and holding != i and fixed() and _long(b) and _front(b).distance_to(palm(i, true)) < 0.22:
		support = i
		_twist = _between().inverse() * _aims[holding].basis
		mod.track.buzz(i)
		return
	if b == null and _pocket(i):
		return
	main = i
	_want = i
	_want_t = Engine.get_physics_frames()

func _let(i: int) -> void:
	mod.cockpit.let_go(i)
	if support == i:
		support = -1
	if using[i] and not track(i).top:
		_let_use(i)
	if holding == i and not keep:
		_drop(i)

# Something is there: things that can be picked up are, everything else is used for as long as you squeeze.
func _grab(i: int) -> void:
	var t: Variant = it.get("target")
	if not is_instance_valid(t):
		return
	var n := t as Node
	var body := n as RigidBody3D
	if body == null and n.has_meta(&"pick_up_parent"):
		body = n.get_parent() as RigidBody3D
	var thing: bool = body != null and not body is Vehicle and body.get("can_be_picked_up") != false and bool(it.call("_can_carry", body))
	if held() == null and thing and not n.has_method("take_off_press"):
		_pick(i, body)
		return
	if held() != null:
		_use(i)
		return
	var text := str(it.call("_text_for", n))
	if text == "" and n.has_method("take_off_press") and str(n.call("get_take_off_text", pl)) != "":
		mod.keys.tap(&"pick_up")
		return
	_use(i)

func _pick(i: int, b: RigidBody3D) -> void:
	var c: Node = it.call("_carryable", b)
	var was: int = it.get("carry_mode")
	var cm: Variant = c.get("mode") if c else null
	var small := b.mass <= BIG and (_size(b) < 1.1 or b.find_child("RHPos", true, false) != null)
	it.set("carry_mode", Interactor.CarryMode.FIXED if small else Interactor.CarryMode.PHYSICS)
	if c:
		c.set("mode", 0)
	holding = i
	main = i
	_took(b, true)
	it.call("pick_up", b)
	it.set("carry_mode", was)
	if c:
		c.set("mode", cm)
	mod.track.buzz(i)

static func _box(b: Node3D) -> AABB:
	var box := AABB()
	for m in b.find_children("*", "VisualInstance3D", true, false):
		var v := m as VisualInstance3D
		if v is MeshInstance3D and v.is_visible_in_tree():
			var a := (b.global_transform.affine_inverse() * v.global_transform) * v.get_aabb()
			box = a if box.size == Vector3.ZERO else box.merge(a)
	return box

static func _size(b: Node3D) -> float:
	return _box(b).get_longest_axis_size()

# How it lies in the hand: just as you took it, or, from further away, the way the game would hold it.
func _took(b: RigidBody3D, by_hand: bool) -> void:
	var p: Transform3D = _spots[holding]
	var x := b.get_global_transform_interpolated()
	_rel = p.affine_inverse() * Transform3D(x.basis.orthonormalized(), x.origin)
	_touched = by_hand and _box(b).grow(0.10).has_point(b.global_transform.affine_inverse() * p.origin)
	_since = Time.get_ticks_msec()
	_last = x
	_line = Vector3.ZERO
	support = -1

func use(i: int) -> void:      # the top button
	main = i
	_use(i)

func _use(i: int) -> void:
	if using[i]:
		return
	using[i] = true
	_seen = Vector3.INF
	main = i
	_door_t = 0.05
	# Only after the game has looked where this hand is.
	await mod.get_tree().physics_frame
	await mod.get_tree().physics_frame
	if using[i] and is_instance_valid(it):
		mod.keys.press(&"interact")

func get_out() -> void:
	var n := pl.get("seat") as Node
	while n and not n.has_method("request_seat"):
		n = n.get_parent()
	if n:
		n.call("request_seat", pl, -1)

func _let_use(i: int) -> void:
	if not using[i]:
		return
	using[i] = false
	if not using[1 - i]:
		mod.keys.lift(&"interact")

func _drop(i: int) -> void:
	var b := held()
	if b == null:
		return
	if _pocket(i):
		return
	_thrown = b
	_thrown_t = Time.get_ticks_msec()
	mod.keys.tap(&"pick_up", 0.03)

# The hand's own swing goes along with what it lets go of.
func _dropped(b: RigidBody3D) -> void:
	if b != _thrown or Time.get_ticks_msec() - _thrown_t > 400 or holding < 0:
		return
	_thrown = null
	var h := track(holding)
	# The game puts it nearer to your eyes when something is in between. What counts here is the hand.
	if int(it.get("held_mode")) == Interactor.CarryMode.FIXED:
		var mid := _last * _box(b).get_center()
		var q := PhysicsRayQueryParameters3D.create(palm(holding, true), mid, Layers.WORLD, [(pl as CollisionObject3D).get_rid(), b.get_rid()])
		if pl.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			b.global_transform = _last
			b.reset_physics_interpolation()
	var f: Basis = mod.body.frame(false).basis * mod.body.rest.basis.inverse()
	var v := h.speed
	if v.length() > 1.2:
		v *= 1.35
	var turn := h.turning
	(func() -> void:
		if is_instance_valid(b) and not b.freeze:
			b.linear_velocity = (it.call("_frame_velocity", b.global_position, true) if is_instance_valid(it) else Vector3.ZERO) + f * v
			b.angular_velocity = f * turn
			_calm(b, b.linear_velocity.length())).call_deferred()

# Let go of halfway into a table it would be shot away.
func _calm(b: RigidBody3D, v: float) -> void:
	for n in 12:
		await mod.get_tree().physics_frame
		if not is_instance_valid(b) or b.freeze or b.has_meta(&"carried_by"):
			return
		if b.linear_velocity.length() > v + 1.2 + n * 0.2:
			b.linear_velocity = b.linear_velocity.limit_length(v + 0.3)
			b.angular_velocity = b.angular_velocity.limit_length(3.0)

# Behind your shoulder and at your belt are your four pockets.
func _pocket(i: int) -> bool:
	if _hud == null or not is_instance_valid(_hud):
		var sc: Node = mod.get_tree().current_scene
		_hud = sc.get_node_or_null(^"Hud") if sc else null
	if _hud == null or not "slots" in _hud or mod.body.seated():
		return false
	var h: Transform3D = mod.body.now(mod.track.head)
	var p: Vector3 = Basis(Vector3.UP, -mod.body.look(h.basis).x) * (mod.body.now(track(i).grip).origin - h.origin)
	var behind := p.z > 0.06 and p.y > -0.35 and p.length() < 0.5
	var belt := p.y < -0.62 and p.y > -1.0 and absf(p.x) > 0.12 and absf(p.x) < 0.42 and p.z > -0.12 and p.z < 0.3
	if not behind and not belt:
		return false
	var slots: Array = _hud.get("slots")
	var now := int(_hud.get("selected"))
	for k in range(1, slots.size()):
		var j := (now + k) % slots.size()
		var full := is_instance_valid(slots[j])
		if full != (held() != null):
			mod.track.buzz(i, 0.8, 0.06)
			holding = i
			main = i
			_hud.call("select", j)
			_touched = false
			return true
	return false

# ---------- holding ----------

# A gun you can hold with both hands.
func _long(b: Node) -> bool:
	return b.find_child("LHPos", true, false) != null

func _front(b: Node3D) -> Vector3:
	var n := b.find_child("LHPos", true, false) as Node3D
	return n.global_position if n else Vector3.INF

func _between() -> Basis:
	return _look(palm(support, true) - palm(holding, true), _aims[holding].basis.y)

# Which way the thing in your hand points, both hands counted.
func along() -> Basis:
	return _between() * _twist if support >= 0 and palm(support, true).distance_to(palm(holding, true)) > 0.08 else _aims[holding].basis

# The game drags heavy things to a spot in front of your eyes. That spot is moved to the hand, before it does.
func drag() -> void:
	var b := held()
	if b == null or holding < 0 or fixed() or not track(holding).on:
		return
	var p: Transform3D = _phys[holding]
	var to := p * _rel
	if not _touched:
		to.origin = p.origin - (mod.body.frame(false) * mod.body.now(track(holding).aim)).basis.z * maxf(_size(b) * 0.5, 0.1)
	var local: Vector3 = (pl.call("carry_basis_physics") as Basis).inverse() * (to.origin - (pl.call("eye_position_physics") as Vector3))
	it.set("_hold_offset", Vector2(local.x, local.y))
	it.set("_hold_distance", -local.z)
	it.set("_seat_hold", -local.z)
	it.set("_rel_basis", (pl.call("facing_basis_physics") as Basis).inverse() * to.basis)

# Where the game thinks you look from, while something is in your hand: along the barrel. Everything that shoots or sprays goes there.
func camera() -> void:
	var cam := mod.get_tree().root.get_camera_3d() as Camera3D
	if cam == null or not fixed() or holding < 0 or not track(holding).on:
		return
	var b := along()
	cam.global_transform = Transform3D(b, palm(holding, true) + b * _line)

# After the game has put it in front of your face, it goes into your hand.
func carry() -> void:
	var b := held()
	if b == null or not fixed() or holding < 0 or not track(holding).on:
		return
	var p := palm(holding, true)
	var x: Transform3D
	var tool := b.find_child("RHPos", true, false) != null or _weapon()
	if _touched and not tool:
		x = _spots[holding] * _rel
	else:
		var cam := mod.get_tree().root.get_camera_3d() as Camera3D
		var eye: Vector3 = pl.call("eye_position")
		var at := cam.global_position if cam and cam.global_position.distance_to(eye) <= 0.5 else eye
		var view := Transform3D(pl.call("carry_basis"), at)
		var r := view.affine_inverse() * b.global_transform
		var g := _handle(b)
		var turned := along() * r.basis
		x = Transform3D(turned, p - turned * g)
	# It slides into the hand. In one jump it looks as if it flies off.
	var k := (Time.get_ticks_msec() - _since) / 1000.0 / SLIDE
	if k < 1.0:
		var was: Transform3D = _spots[holding] * _rel
		x = Transform3D(x.basis.orthonormalized(), x.origin)
		x = was.interpolate_with(x, k * k * (3.0 - 2.0 * k))
	b.global_transform = x
	_last = x
	b.set_meta(&"carried_rel", (Transform3D(pl.call("carry_basis"), pl.call("eye_position")) as Transform3D).affine_inverse() * x)
	var m := _muzzle(b)
	if m.is_finite():
		var l := along().inverse() * (m - p)
		_line = Vector3(l.x, l.y, 0.0)
	else:
		_line = Vector3.ZERO

func _weapon() -> bool:
	var sc: Node = mod.get_tree().current_scene
	for n: String in ["Firearm", "Airgun", "Melee", "Bow", "TapeHand"]:
		var w := sc.get_node_or_null(n) if sc else null
		if w and w.has_method("wants_click") and bool(w.call("wants_click")):
			return true
	return false

# Where the hand holds it, in the thing's own space.
func _handle(b: Node3D) -> Vector3:
	var n := b.find_child("RHPos", true, false) as Node3D
	if n:
		return b.global_transform.affine_inverse() * n.global_position
	var a: Array = pl.get("hand_anchor")
	if is_instance_valid(a[1]) and a[1] == b:
		return (pl.get("hand_local") as Array)[1]
	return b.get_meta(&"hold_center", Vector3.ZERO)

func _muzzle(b: Node3D) -> Vector3:
	var sc: Node = mod.get_tree().current_scene
	var f := sc.get_node_or_null(^"Firearm") if sc else null
	if f and bool(f.call("wants_click")):
		var g := f.call("_root", b) as Node3D
		var m := g.get_node_or_null(NodePath(str((f.call("_w", b) as Dictionary).get("muzzle", "")))) as Node3D if g else null
		if m:
			return m.global_position
	return Vector3.INF

# ---------- the arms ----------

# The wrist for the arm to reach to: [node, where on it], and how the hand lies: [fingers, palm, index finger, the others, thumb].
func arms() -> void:
	var stand: Node
	for c in pl.get_children():
		if c is CharacterStandIn:
			stand = c
	if stand == null:
		return
	var shown: Array = stand.get("hands")
	var anchors: Array = pl.get("hand_anchor")
	var locals: Array = pl.get("hand_local")
	var known: Array = stand.get("_anchor")
	var poses := {}
	for i in 2:
		if not alive(i):
			continue
		var g: Transform3D = _spots[i]
		var on: Dictionary = mod.cockpit.held[i]
		var node: Node3D = pl
		var at := g * WRIST
		var side := "l" if i == 0 else "r"
		if not on.is_empty() and is_instance_valid(on.node):
			node = on.node
			var spot := node.get_global_transform_interpolated() * (on.at as Vector3)
			at = spot + g.basis * WRIST
		var x := node.get_global_transform_interpolated()
		anchors[i] = node
		locals[i] = x.affine_inverse() * at
		known[i] = node
		if i < shown.size() and is_instance_valid(shown[i]):
			(shown[i] as Node3D).global_position = at
		var h := track(i)
		var closed := maxf(h.squeeze, 0.9 if not on.is_empty() or holding == i else 0.0)
		poses[side] = pose(g.basis, i, 0.95 if not on.is_empty() else h.trigger, closed)
	var sc: Node = mod.get_tree().current_scene
	var gp := sc.get_node_or_null(^"Grab/Grip") if sc else null
	if gp and not poses.is_empty():
		gp.set("on_wheel", [])
		gp.set("spray", [])
		gp.set("hands", 2 if poses.size() == 2 else 1)
		gp.set("poses", poses)
		gp.set("poses_frame", Engine.get_process_frames())

static func pose(b: Basis, i: int, pull: float, closed: float) -> Array:
	var c := lerpf(0.15, 1.25, clampf(closed, 0.0, 1.0))
	var f := lerpf(0.12, 1.1, clampf(pull, 0.0, 1.0)) if pull > 0.02 or closed < 0.5 else 0.3
	return [-b.y, b.x if i == 0 else -b.x, [f, f * 1.1, f * 0.8], [c, c * 1.1, c * 0.8], lerpf(0.1, 0.6, clampf(closed, 0.0, 1.0))]

# The little dot where the hand points.
func show_dot() -> void:
	var see: bool = mod.show_dot and track(main).on and (holding < 0 or fixed()) and Core.mouse_should_be_captured() and (mod.cockpit.held[main] as Dictionary).is_empty()
	if see:
		var a: Transform3D = _aims[main]
		var from := a.origin
		var way := -a.basis.z
		if fixed() and holding >= 0:
			var b := along()
			from = palm(holding, true) + b * _line
			way = -b.z
		var ex: Array[RID] = [(pl as CollisionObject3D).get_rid()]
		if held():
			ex.append(held().get_rid())
		var far := 40.0 if fixed() else 2.5
		var q := PhysicsRayQueryParameters3D.create(from, from + way * far, LAYERS, ex)
		var hit := pl.get_world_3d().direct_space_state.intersect_ray(q)
		see = not hit.is_empty()
		if see:
			dot.global_position = hit.position
			var d := (hit.position as Vector3).distance_to(mod.eye())
			dot.scale = Vector3.ONE * clampf(d, 0.4, 40.0)
			var live: bool = is_instance_valid(it) and is_instance_valid(it.get("target"))
			((dot.mesh as SphereMesh).material as StandardMaterial3D).albedo_color = Color(1.0, 0.82, 0.35, 0.95) if live else Color(1, 1, 1, 0.55)
	dot.visible = see
