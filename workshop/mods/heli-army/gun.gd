extends Node3D
# A swinging mount for a minigun, and what works the gun while it's on there. It belongs to a helicopter (or to anything else with seats), and
# everything about its place comes from outside, so other mods can use it:
#	var gun: Node3D = (load("res://glovebox/mods/heli-army/gun.gd") as GDScript).call("make", self, { ... })
# with
#	name      the name of its node, the same in everybody's game
#	place     Transform3D on the ship: where it turns, and with -Z which way it looks when it's straight
#	yaw       Vector2: how far it turns, from .. to, in radians. More is to its left
#	pitch     Vector2: how far down and up
#	rest      Vector2 (yaw, pitch): how it hangs when nobody is there
#	ahead     Vector2 (yaw, pitch): how it stands for the pilot, who can't aim it
#	seats     Array of seat numbers. Who sits there aims it by looking
#	pilot     the seat that fires it straight ahead when nobody sits at it, or -1
#	box       Transform3D of the ammo box on the ship. Left out: no box, then call refill() yourself
#	feed      -1 or 1: the side the belt comes in on, seen from behind it
#	post      false leaves out the post and the plate it stands on
#	label     a letter for the pilot's line, such as "L"
#	loose     the gun can be taken off. The ship has to extend the game's tld_car.gd, and its script passes three things on:
#	              func mount_states() -> Array: return Gun.states(self, super())
#	              func _part_extra(m: VehicleMount) -> Dictionary: return Gun.extra(m, super(m))
#	              func _part_loaded(m: VehicleMount, d: Dictionary) -> void: super(m, d); Gun.loaded(m, d)
#	full      whether a new one has its gun
# hands() says where the hands of whoever sits at it go: give that back in hand_targets().
# The sounds, the bullets and the fire are in fire.gd, the gun's life as a part in gun_mount.gd, the one in your hands in hand.gd.

const Fire := preload("fire.gd")
const Mount := preload("gun_mount.gd")
const Looks := preload("looks.gd")
const SWING := 4.2           # rad/s, how fast it can be turned
const PUSH := 420.0          # newtons
const LINKS := 16

var ship: Node3D
var o := {}
var works: Node3D            # fire.gd
var mount: VehicleMount      # null when it can't come off
var yaw := 0.0
var pitch := 0.0

var _to := Vector2.ZERO      # where it should point
var _fork: Node3D
var _gun: Node3D
var _chute: MultiMeshInstance3D
var _posed := Vector2(99, 99)
var _trigger := false        # held, and the press was meant for the gun
var _down := false
var _was_up := false
var _claimed := 0.0
var _until := 0
var _label: Label
var _layer: CanvasLayer
var _line := 0.0             # for so long the line stays on the screen
var _sat := -1
var _look_t := 0.0

static func make(ship_: Node3D, options: Dictionary) -> Node3D:
	var g: Node3D = (load("res://glovebox/mods/heli-army/gun.gd") as GDScript).new()
	g.set("ship", ship_)
	g.set("o", { place = Transform3D(), yaw = Vector2(-1.2, 1.2), pitch = Vector2(-0.9, 0.25), rest = Vector2(0, -0.3), ahead = Vector2.ZERO, seats = [], pilot = 0,
		box = null, feed = 1, post = true, label = "", loose = false, full = true }.merged(options, true))
	g.name = str(options.get("name", "Gun"))
	g.transform = g.get("o").place
	ship_.add_child(g)
	if g.get("o").loose:
		g.set("mount", Mount.put_on(ship_, g, g.transform, g.get("o").full))
	return g

# ---------- what the ship passes on, when the gun can come off ----------

static func _of(m: VehicleMount) -> Node:
	var g: Variant = m.get("gun") if m and m.part_type == Mount.TYPE else null
	return g if is_instance_valid(g) else null

static func states(ship_: Node, all: Array) -> Array:
	var mounts: Array = ship_.get("mounts")
	for i in mini(all.size(), mounts.size()):
		var g := _of(mounts[i])
		if g and bool(all[i][0]):
			all[i][6] = { Mount.LOAD: int(g.get("ammo")) }
	return all

static func extra(m: VehicleMount, otherwise: Dictionary) -> Dictionary:
	var g := _of(m)
	return { engine_load = { Mount.LOAD: int(g.get("ammo")) }, keep_boxes = true } if g else otherwise

static func loaded(m: VehicleMount, d: Dictionary) -> void:
	var g := _of(m)
	if g:
		g.set("ammo", clampi(Mount.rounds_of(d, Fire.ROUNDS), 0, Fire.ROUNDS))

# ---------- what it's made of ----------

var ammo: int:
	get: return int(works.get("ammo")) if works else 0
	set(v):
		if works:
			works.set("ammo", v)
var firing: bool:
	get: return works != null and works.get("firing") == true

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	yaw = (o.rest as Vector2).x
	pitch = (o.rest as Vector2).y
	works = Fire.new()
	works.name = "Fire"
	works.set("skip", [(ship as CollisionObject3D).get_rid()] as Array[RID])
	add_child(works)
	if o.post:
		add_child(Fire.piece("Mount"))
	_fork = Fire.piece("Yaw")
	add_child(_fork)
	var g := _fork.get_node_or_null(^"Pitch") as Node3D
	if g:
		if o.loose:
			_fork.remove_child(g)           # the one on the mount moves instead
			g.free()
		else:
			_gun = g
	if o.box is Transform3D:
		var b := Fire.piece("Box")
		b.name = "AmmoBox"
		add_child(b)
		b.transform = transform.affine_inverse() * (o.box as Transform3D)
		var a := Ammo.new()
		a.gun = self
		a.name = "Refill"
		a.set_meta(&"attached_to", ship)         # or you couldn't reach it from a seat
		b.add_child(a)
		a.position = Vector3(0, 0.25, 0)
		_make_chute()
	_layer = Mount.line(self)
	_label = _layer.get_child(0)
	_pose(0.0)

# The belt runs in a row of metal links from the box to the gun. Only the links move, the rest is one mesh.
func _make_chute() -> void:
	var l := Fire.piece("Link") as MeshInstance3D
	if l == null or l.mesh == null:
		return
	_chute = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = l.mesh
	mm.instance_count = LINKS
	_chute.multimesh = mm
	_chute.visibility_range_end = 60.0
	_chute.custom_aabb = AABB(Vector3.ONE * -1.5, Vector3.ONE * 3.0)
	_chute.set_meta(&"tld_no_wear", true)
	add_child(_chute)
	l.free()

# ---------- who's at it ----------

# Is there a gun on it?
func armed() -> bool:
	return mount == null or is_instance_valid(mount) and mount.mounted

func _in_seat(i: int) -> Node3D:
	var all: Variant = ship.get("occupants")
	if i >= 0 and all is Array and (all as Array).size() > i and is_instance_valid(all[i]):
		return all[i] as Node3D
	return null

func gunner() -> Node3D:
	for i: int in o.seats:
		var g := _in_seat(i)
		if g:
			return g
	return null

func manned() -> bool:
	return gunner() != null

# Whether it's fired in this game.
func _mine() -> bool:
	if not armed():
		return false
	var g := gunner()
	return Fire.here(g) if g else Fire.here(_in_seat(int(o.pilot)))

func hands() -> Array:
	return [[works, Vector3(-0.095, 0.0, 0.318)], [works, Vector3(0.095, 0.0, 0.318)]] if works and armed() else []

# The same button works the switches and the ammo box. A press that begins on one of those isn't for the gun.
func _pulls(who: Node) -> bool:
	var down: bool = InputMap.has_action(&"tld_hand") and Input.is_action_pressed(&"tld_hand") and Core.mouse_should_be_captured() and not Core.is_moving_blocked()
	if down and not _down:
		var it := Fire.hands_of(who)
		var at: Variant = it.get("looked_at") if it else null
		var busy: bool = is_instance_valid(at) and at is Node and at != ship and at.has_method("use_press") and it.has_method("_text_for") and str(it.call("_text_for", at)) != ""
		_trigger = not busy and not (it != null and is_instance_valid(it.get("held")))
	elif not down:
		_trigger = false
	_down = down
	return _trigger

func _aim(dt: float) -> void:
	var g := gunner()
	if g == null or not armed():
		_to = o.ahead if armed() and _in_seat(int(o.pilot)) else o.rest
	elif Fire.here(g):
		var cam := get_viewport().get_camera_3d()
		if cam:
			var way := -cam.global_basis.z
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + way * 300.0, Layers.WORLD | Layers.VEHICLES | Layers.CHARACTERS | Layers.PROPS)
			q.exclude = [(ship as CollisionObject3D).get_rid()] + ([(g as CollisionObject3D).get_rid()] if g is CollisionObject3D else [])
			var hit := get_world_3d().direct_space_state.intersect_ray(q)
			var at := cam.global_position + way * 300.0
			if not hit.is_empty() and cam.global_position.distance_to(hit.position) > 4.0:
				at = hit.position
			var d := ((ship.get_global_transform_interpolated() * transform).affine_inverse() * at).normalized()
			_to = Vector2(atan2(-d.x, -d.z), asin(clampf(d.y, -1.0, 1.0)))
			if absf(_to.x) > 2.4:            # behind it: to the end that's nearer
				_to.x = signf(yaw) * PI
	_to = Vector2(clampf(_to.x, (o.yaw as Vector2).x, (o.yaw as Vector2).y), clampf(_to.y, (o.pitch as Vector2).x, (o.pitch as Vector2).y))
	var soft := 1.0 - exp(-dt * 18.0)
	yaw = move_toward(yaw, lerpf(yaw, _to.x, soft), SWING * dt)
	pitch = move_toward(pitch, lerpf(pitch, _to.y, soft), SWING * dt)

func _pose(shake: float) -> void:
	var turn := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	if mount and is_instance_valid(mount):
		if not is_instance_valid(_gun) or _gun.is_queued_for_deletion() or not mount.is_ancestor_of(_gun):
			_gun = mount.call("look")
			_posed = Vector2(99, 99)
			works.set("barrels", _gun.get_node_or_null(^"Barrels") if _gun else null)
			_side()
	elif works.get("barrels") == null and _gun:
		works.set("barrels", _gun.get_node_or_null(^"Barrels"))
		_side()
	works.basis = turn
	_fork.rotation.y = yaw
	if _gun:
		# On the fork it only tips, on the mount it does both.
		_gun.basis = turn if mount else Basis(Vector3.RIGHT, pitch)
		_gun.position = Vector3(randf_range(-1, 1) * 0.002, randf_range(-1, 1) * 0.002, randf() * 0.008) * shake
	if _chute == null:
		return
	_chute.visible = _gun != null
	var now := Vector2(yaw, pitch)
	if _gun == null or _posed.distance_squared_to(now) < 0.000004:
		return
	_posed = now
	# From the top of the box up, and into the side of the gun.
	var box := transform.affine_inverse() * (o.box as Transform3D)
	var a := box * Vector3(0, 0.40, 0)
	var b := turn * Vector3(0.14 * float(o.feed), -0.01, 0.015)
	var far := a.distance_to(b)
	var p := a + box.basis.y.normalized() * far * 0.45
	var q := b + turn * Vector3(float(o.feed), -0.25, 0.10).normalized() * far * 0.45
	for i in LINKS:
		var t := (i + 0.5) / LINKS
		var at := a.bezier_interpolate(p, q, b, t)
		var long := a.bezier_interpolate(p, q, b, t - 0.5 / LINKS).distance_to(a.bezier_interpolate(p, q, b, t + 0.5 / LINKS))
		var on := a.bezier_derivative(p, q, b, t).normalized()
		# The links are flat: they start along the box and end upright beside the gun.
		var flat := box.basis.x.normalized() * (1.0 - t) + turn.z * t
		flat = (flat - on * flat.dot(on)).normalized()
		_chute.multimesh.set_instance_transform(i, Transform3D(Basis(flat, on.cross(flat), on) * Basis.from_scale(Vector3(1, 1, long / 0.026)), at))

# Only the side the belt comes in on has an opening for it.
func _side() -> void:
	if _gun:
		for q: Array in [[^"FeedL", -1], [^"FeedR", 1]]:
			var f := _gun.get_node_or_null(q[0]) as Node3D
			if f:
				f.visible = int(o.feed) == int(q[1])

# ---------- every picture ----------

func _process(dt: float) -> void:
	if not is_instance_valid(ship) or not ship.is_inside_tree() or works == null:
		return
	dt = minf(dt, 0.1)
	var mine := _mine()
	var g := gunner()
	_aim(dt)
	if mine:
		_work(dt, g if g else _in_seat(int(o.pilot)), g != null)
	else:
		_trigger = false
		_down = false
		_was_up = false
		works.call("step", dt, false, firing and armed() and (g != null or _in_seat(int(o.pilot)) != null), null)
	_pose(1.0 if firing else 0.0)
	_show_line(dt, mine)
	_look_t -= dt
	if _look_t <= 0.0:
		_look_t = 1.0
		_colour()

func _work(dt: float, who: Node3D, aims: bool) -> void:
	var pull: bool = _pulls(who) and ship.get("burnt") != true
	if pull and ammo <= 0:
		if not _was_up:
			works.call("click")
			_line = 4.0
		pull = false
		_was_up = true
	elif not _trigger:
		_was_up = false
	if pull:
		_line = 4.0
	# For the pilot they have to be swung round first, or they'd shoot into the country beside you.
	var there := aims or absf(yaw - (o.ahead as Vector2).x) < 0.06 and absf(pitch - (o.ahead as Vector2).y) < 0.06
	var was := firing
	works.call("step", dt, pull, pull and there, who)
	_claimed -= dt
	if firing != was or _claimed <= 0.0 and (aims or pull):
		_claimed = 0.4
		_claim()

# It pushes the helicopter back a little, in the game of whoever flies it.
func _physics_process(_dt: float) -> void:
	if firing and is_instance_valid(ship) and ship is RigidBody3D and ship.get("_remote") != true and not (ship as RigidBody3D).freeze and ship.get("landed") != true:
		var b := ship.global_basis.orthonormalized()
		(ship as RigidBody3D).apply_force(b * (transform.basis * (works.basis * Vector3(0, 0, PUSH))), b * position * 0.2)

# The box and the post have the colour of the helicopter, also after somebody paints it.
var _tint: StandardMaterial3D
func _colour() -> void:
	var c := Color(0.16, 0.17, 0.09)
	var all: Variant = ship.get("sprayed")
	if all is Dictionary and (all as Dictionary).get("Body") is Dictionary and ((all as Dictionary).Body as Dictionary).get("car07paint") is Color:
		c = (all as Dictionary).Body["car07paint"]
	if _tint and _tint.albedo_color == c:
		return
	var first := _tint == null
	if first:
		_tint = StandardMaterial3D.new()
		_tint.roughness = 0.75
		_tint.metallic = 0.15
		Looks.put(_tint, [Looks.WORN, Looks.TEX + "metal_steel_rusted_1k_normal.png", 0.5, c])
	_tint.albedo_color = c
	if first:
		for m: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
			for s in m.mesh.get_surface_count() if m.mesh else 0:
				var was := m.mesh.surface_get_material(s)
				if was and was.resource_name == "p_paint":
					m.set_surface_override_material(s, _tint)

# ---------- the line on the screen ----------

func for_pilot() -> bool:
	return armed() and gunner() == null and Fire.here(_in_seat(int(o.pilot)))

func _show_line(dt: float, mine: bool) -> void:
	var aims := mine and gunner() != null
	var at := (1 if aims else 0) if mine else -1
	if at != _sat:
		_sat = at
		if at == 1:
			_line = 6.0
	_line = maxf(_line - dt, 0.0)
	var say := ""
	if mine and _line > 0.0:
		say = tr("Ammo") + " %d" % ammo
		if aims and ammo > 0:
			var c := ship.get("Controls") as GDScript
			if c:
				say = str(c.call("hint", tr("{tld_hand}  Fire"))) + "   " + say
		elif not aims:
			# The pilot has one line for all of them, and the first one writes it.
			var mates := ship.get_children().filter(func(n: Node) -> bool: return is_same(n.get_script(), get_script()) and bool(n.call("for_pilot")))
			if mates.is_empty() or not is_same(mates[0], self):
				say = ""
			elif mates.size() > 1:
				say = tr("Ammo")
				for n: Node in mates:
					say += "  %s %d" % [str(n.get("o").label), int(n.get("ammo"))]
		if say != "" and ammo <= 0:
			say += "\n" + tr("Land and click the ammo box to fill it.")
	if _label.text != say:
		_label.text = say
	_layer.visible = say != "" and Core.mouse_should_be_captured()
	_aim_mark(aims)

# In a seat the game shows the picture for getting out right where you aim. At a gun there's a ring there instead. What else you can do with what
# you look at still shows.
var _ring: CanvasLayer
var _hid: Control

func _aim_mark(aims: bool) -> void:
	var sc := get_tree().current_scene
	var cross := sc.get_node_or_null(^"Hud/Crosshair") as Control if sc and aims else null
	var on: bool = aims and (cross == null or str(cross.get("use")) in ["", "sit_exit"]) and Core.mouse_should_be_captured()
	if on and cross:
		cross.visible = false
		_hid = cross
	elif is_instance_valid(_hid):
		_hid.visible = true
		_hid = null
	if on and _ring == null:
		_ring = CanvasLayer.new()
		_ring.layer = 5
		var r := Ring.new()
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ring.add_child(r)
		add_child(_ring)
	if _ring:
		_ring.visible = on and not bool(Core.ui_hidden)

func _exit_tree() -> void:
	if is_instance_valid(_hid):
		_hid.visible = true
		_hid = null

class Ring extends Control:
	func _draw() -> void:
		var mid := (size * 0.5).round()
		var k := maxf(size.y / 1080.0, 0.5)
		for d: Array in [[2.6, Color(0, 0, 0, 0.45)], [1.3, Color(1, 1, 1, 0.9)]]:
			draw_arc(mid, 13.0 * k, 0.0, TAU, 40, d[1], float(d[0]) * k, true)
			for w: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
				draw_line(mid + w * 13.0 * k, mid + w * 21.0 * k, d[1], float(d[0]) * k, true)
		draw_circle(mid, 2.4 * k, Color(0, 0, 0, 0.45), true, -1.0, true)
		draw_circle(mid, 1.5 * k, Color(1, 1, 1, 0.95), true, -1.0, true)
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

# ---------- the ammo box ----------

class Ammo extends Node3D:
	var gun: Node
	var vehicle: Node:
		get: return self
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, way: Vector3, most: float) -> float:
		if not is_instance_valid(gun) or int(gun.call("left")) < 0:
			return INF
		var to := global_position - from
		var along := to.dot(way)
		return along if along > 0.05 and along < minf(most + 0.35, 2.2) and (to - way * along).length() < 0.20 else INF
	func can_interact(_by: Node) -> bool:
		return true
	func get_interact_text() -> String:
		return tr("Fill up the ammo") + " (%d)" % int(gun.call("left"))
	func use_press(_by: Node) -> void:
		gun.call("refill")
	func use_release(_by: Node = null, _tap: Variant = null) -> void:
		pass

# A minigun in the hands of the player of this game: the box fills that one first.
func _in_hands() -> Node:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if Fire.here(p):
			var it := Fire.hands_of(p)
			var held: Variant = it.get("held") if it else null
			if is_instance_valid(held) and held is Node and (held as Node).get("part_type") == Mount.TYPE:
				return (held as Node).find_child("Hand", true, false)
	return null

# How many rounds are in what the box would fill, or -1 when there's nothing to fill.
func left() -> int:
	if not is_instance_valid(ship) or ship.get("landed") != true:
		return -1
	var h := _in_hands()
	if h:
		return int(h.call("rounds")) if int(h.call("rounds")) < Fire.ROUNDS else -1
	return ammo if armed() and ammo < Fire.ROUNDS and not firing else -1

func refill() -> void:
	var h := _in_hands()
	if h:
		h.call("refill")
		return
	_claim()
	ammo = Fire.ROUNDS
	_line = 4.0
	works.call("play", "res://assets/items/pickupable/firearm/_shared/bbgun_reload.ogg")

# ---------- for the save and for the others ----------

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func save_data() -> Dictionary:
	return { ammo = ammo }

func load_data(d: Dictionary) -> void:
	ammo = clampi(Mount.rounds_of({ Mount.LOAD: d.get("ammo") }, Fire.ROUNDS), 0, Fire.ROUNDS)

func get_net_state() -> Array:
	return [snappedf(yaw, 0.01), snappedf(pitch, 0.01), firing, ammo]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() < 4 or works == null or Time.get_ticks_msec() < _until or not s[0] is float or not s[1] is float or not s[2] is bool or not s[3] is int:
		return
	ammo = clampi(s[3], 0, Fire.ROUNDS)
	if _mine():
		return
	works.set("firing", s[2])
	if gunner() and is_finite(s[0]) and is_finite(s[1]):
		_to = Vector2(s[0], s[1])
