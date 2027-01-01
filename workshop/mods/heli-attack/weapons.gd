extends Node3D
# What the attack helicopter carries: two pods with nineteen rockets each, six guided missiles and a minigun outside each side window.
# The two in front have the rockets and the missiles, and the guns too, straight ahead, as long as nobody sits at them. Whoever fires
# decides what's hit and tells the others what's left in the racks; they see and hear it all the same.
# Rockets and missiles need the explosives mod, and the guns are the army helicopter's. Without those mods they aren't there.

const DIR := "res://glovebox/mods/heli-attack/"
const BOOM := ^"/root/Glovebox/explosives"
const FX := "res://glovebox/mods/explosives/fx.gd"
const GUN_MOD := "res://glovebox/mods/heli-army/gun.gd"
const Missile := preload("missile.gd")
const Sight := preload("sight.gd")
const CHANGE := &"heli_weapon"
const FIRE := &"tld_hand"
const ROCKETS := 0
const MISSILES := 1
const GUNS := 2
const NAMES := ["Rockets", "Missiles", "Guns"]

const PODS := [Vector3(-2.96, 1.265, -0.96), Vector3(2.10, 1.265, -0.96)]      # the middle of each front
const TUBES := 19
const APART := 0.0835
const ROCKET_EVERY := 0.15       # seconds
const RAILS := [Vector3(2.81, 1.005, -0.16), Vector3(-2.25, 1.325, -0.16), Vector3(3.11, 1.005, -0.16), Vector3(-1.95, 1.325, -0.16), Vector3(2.81, 1.325, -0.16), Vector3(3.11, 1.325, -0.16)]
const MISSILE_EVERY := 0.9
const SWAYS := [Vector3(-1.5, 1.42, -1.98), Vector3(1.5, 1.42, -1.98)]       # where the guns turn
const GUN_FAR := 160.0           # where the two meet when they point ahead
const LOCK_FAR := 1100.0
const LOCK_NEAR := 25.0
const LOCK_TIME := 1.0
const CONE := 0.055              # rad. So close to the middle of your view
const HOLD := 0.13               # and it's kept as long as it's in here

var heli: Node3D
var weapon := ROCKETS            # what this player has chosen
var rockets := [TUBES, TUBES]
var missiles := 63               # a bit for each rail
var flying: Array = []           # [who, number, rail, the target's path, the missile here or null, when it came]
var target: Node3D
var lock := 0.0                  # 0 to 1
var last := {}                   # for tests
var _count := 0
var _until := 0
var _wait := 0.0
var _pulled := false
var _busy := 0                   # somebody else fires until then
var _turn := 0
var _tips: Array[MultiMeshInstance3D] = []
var _on_rails: Array[Node3D] = []
var guns: Array[Node3D] = []     # left and right, see heli-army/gun.gd
var _tone: AudioStreamPlayer
var _tones := {}
var _look := 0.0
var _sat := false
var _sight: CanvasLayer
static var _told := 0
static var _pieces: Node3D

# What you click to fill it up again.
class Rack extends Node3D:
	var of: Node
	var what := ROCKETS
	var wide := 0.42
	var vehicle: Node:
		get: return self
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, way: Vector3, most: float) -> float:
		return of.call("aim", self, from, way, most)
	func can_interact(_by: Node) -> bool:
		return true
	func get_interact_text() -> String:
		return tr("Load the rockets") if what == ROCKETS else tr("Load the missiles")
	func use_press(_by: Node) -> void:
		of.call("load_up", what)
	func use_release(_by: Node = null, _tap: Variant = null) -> void:
		pass

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	InputSetup.add_action(CHANGE, [InputSetup.key(KEY_X)])
	InputSetup.set_label(CHANGE, "Change the weapon (helicopter)")
	_hang()
	for q: Array in [[PODS[0] + Vector3(0, 0, 0.6), ROCKETS, 0.45], [PODS[1] + Vector3(0, 0, 0.6), ROCKETS, 0.40], [Vector3(2.96, 1.17, -0.16), MISSILES, 0.5], [Vector3(-2.10, 1.30, -0.16), MISSILES, 0.40]]:
		var r := Rack.new()
		r.of = self
		r.what = q[1]
		r.wide = q[2]
		r.name = "Rack%d" % get_child_count()
		r.set_meta(&"attached_to", heli)
		add_child(r)
		r.position = q[0]
	_sight = Sight.new()
	_sight.name = "Sight"
	_sight.set("of", self)
	add_child(_sight)
	_show()

# ---------- what hangs there ----------

static func pieces() -> Node3D:
	if _pieces == null and FileAccess.file_exists(DIR + "hang.glb"):
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "hang.glb"), "", st) == OK:
			_pieces = doc.generate_scene(st) as Node3D
			if _pieces:
				(load(DIR + "looks.gd") as GDScript).call("dress", _pieces)
	return _pieces

static func piece(n: String, far: float) -> Node3D:
	var all := pieces()
	var p := all.get_node_or_null(NodePath(n)) as Node3D if all else null
	if p == null:
		return null
	var c := p.duplicate() as Node3D
	for m: Node in [c] + c.find_children("*", "MeshInstance3D", true, false):
		m.set_meta(&"tld_no_wear", true)
		if m is GeometryInstance3D:
			(m as GeometryInstance3D).visibility_range_end = far
	return c

# Where the tubes of a pod are, from its middle: one, six round it and twelve round those.
static func tubes() -> Array[Vector2]:
	var out: Array[Vector2] = [Vector2.ZERO]
	for r: int in [1, 2]:
		for k in 6:
			var a := Vector2.from_angle(PI / 6.0 + k * PI / 3.0) * r * APART
			var b := Vector2.from_angle(PI / 6.0 + (k + 1) * PI / 3.0) * r * APART
			for i in r:
				out.append(a.lerp(b, float(i) / r))
	return out

func _hang() -> void:
	var tip := piece("RocketTip", 60.0) as MeshInstance3D
	var at := tubes()
	for p: Vector3 in PODS:
		var m := MultiMeshInstance3D.new()
		m.name = "Rockets%d" % _tips.size()
		if tip:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = tip.mesh
			mm.instance_count = TUBES
			for i in TUBES:
				mm.set_instance_transform(i, Transform3D(Basis(), Vector3(at[i].x, at[i].y, 0.03)))
			m.multimesh = mm
		m.visibility_range_end = 60.0
		m.set_meta(&"tld_no_wear", true)
		add_child(m)
		m.position = p
		_tips.append(m)
	if tip:
		tip.free()
	for i in RAILS.size():
		var n := piece("Missile", 260.0)
		if n == null:
			n = Node3D.new()
		n.name = "Missile%d" % i
		add_child(n)
		n.position = RAILS[i]
		_on_rails.append(n)
	_add_guns()

# The army helicopter's guns bring their own noise, bullets, fire, belt and ammo box. Whoever sits beside one aims it by looking.
func _add_guns() -> void:
	var s := load(GUN_MOD) as GDScript if FileAccess.file_exists(GUN_MOD) else null
	if s == null or not s.can_instantiate() or not FileAccess.file_exists(GUN_MOD.get_base_dir() + "/gun.glb"):
		return
	for i in SWAYS.size():
		var at: Vector3 = SWAYS[i]
		var side := signf(at.x)
		# They look out to the side. Turned all the way one way they point ahead and meet far off, the other way the wing ends it.
		var front := side * (PI * 0.5 + atan2(absf(at.x), GUN_FAR))
		var g: Variant = s.call("make", heli, { name = "AttackGun%s" % "LR"[i], place = Transform3D(Basis(Vector3.UP, -side * PI * 0.5), at),
			yaw = Vector2(minf(front, -side * 0.80), maxf(front, -side * 0.80)), pitch = Vector2(-0.95, 0.25), rest = Vector2(side * 0.60, -0.30), ahead = Vector2(front, 0.0),
			seats = [2 + i], pilot = -1, post = false, feed = int(side), label = tr("left") if i == 0 else tr("right"), box = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.86 * side, 0.70, -1.40)) })
		if g is Node3D:
			guns.append(g as Node3D)

# Nobody sits at them, so the two in front can have them.
func free_guns() -> bool:
	return guns.any(func(g: Variant) -> bool: return is_instance_valid(g) and not bool(g.call("manned")))

# Which of the two in front has those guns: whoever has chosen them, in every game. They look for the button themselves.
func _hand_out_guns() -> void:
	guns = guns.filter(func(g: Variant) -> bool: return is_instance_valid(g))
	if guns.is_empty():
		return
	var mine := -1
	var other := -1
	var all: Variant = heli.get("occupants")
	for i in 2:
		if all is Array and (all as Array).size() > i and is_instance_valid(all[i]):
			if all[i].is_in_group(&"player") and all[i].get("remote") != true:
				mine = i
			else:
				other = i
	var to := other if other >= 0 else -1
	if mine >= 0 and weapon == GUNS and _works() and not (other >= 0 and Time.get_ticks_msec() < _busy):
		to = mine
	for g in guns:
		var o: Variant = g.get("o")
		if o is Dictionary:
			(o as Dictionary)["pilot"] = to

func _show() -> void:
	for i in _tips.size():
		if _tips[i].multimesh:
			_tips[i].multimesh.visible_instance_count = clampi(int(rockets[i]), 0, TUBES)
			_tips[i].visible = int(rockets[i]) > 0
	for i in _on_rails.size():
		_on_rails[i].visible = missiles & (1 << i) != 0

func left(what: int) -> int:
	if what == ROCKETS:
		return int(rockets[0]) + int(rockets[1])
	if what == GUNS:
		return guns.reduce(func(n: int, g: Variant) -> int: return n + (int(g.get("ammo")) if is_instance_valid(g) else 0), 0)
	var n := 0
	for i in RAILS.size():
		n += int(missiles & (1 << i) != 0)
	return n

# ---------- who has them ----------

# The player of this game when he sits in front, or null.
func me() -> Node3D:
	if not is_instance_valid(heli) or not heli.is_inside_tree():
		return null
	var all: Variant = heli.get("occupants")
	for i in 2:
		if all is Array and (all as Array).size() > i and is_instance_valid(all[i]) and all[i] is Node3D and (all[i] as Node).is_in_group(&"player") and all[i].get("remote") != true:
			return all[i]
	return null

func my_id() -> int:
	return multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1

func boom() -> Node:
	var b := get_node_or_null(BOOM)
	return b if b and b.has_method("fire") and b.has_method("blast") else null

func _free_hands(who: Node3D) -> bool:
	if not Core.mouse_should_be_captured() or Core.is_moving_blocked():
		return false
	var it := who.get_node_or_null(^"Interactor")
	if it == null:
		return true
	if is_instance_valid(it.get("held")):
		return false
	# Looking at a switch, a click is for the switch.
	var at: Variant = it.get("target")
	return not is_instance_valid(at) or at == heli or not (at as Node).has_method("use_press") or at is VehicleSeat

func _works() -> bool:
	return heli.get("burnt") != true and bool(heli.call("has_power"))

func _input(e: InputEvent) -> void:
	if not (e.is_action(FIRE) or e.is_action(CHANGE)) or e.is_echo():
		return
	if e.is_action_released(FIRE):
		_pulled = false
		return
	var who := me()
	if who == null or not Core.mouse_should_be_captured() or Core.is_moving_blocked():
		return
	if e.is_action_pressed(CHANGE):
		weapon = (weapon + 1) % (NAMES.size() if not guns.is_empty() else GUNS)
		target = null
		lock = 0.0
		_pulled = false
		_wait = maxf(_wait, 0.15)
		_sight.call("tell")
		get_viewport().set_input_as_handled()
	elif e.is_action_pressed(FIRE) and _free_hands(who):
		_pulled = true
		get_viewport().set_input_as_handled()

func _hint(text: String) -> void:
	var c := heli.get("Controls") as GDScript
	var core := get_node_or_null(^"/root/Core")
	if core:
		core.call("toast", c.call("hint", tr(text)) if c else tr(text))

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

# ---------- every step ----------

func _physics_process(dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree() or dt <= 0.0:
		return
	_wait = maxf(_wait - dt, 0.0)
	_hand_out_guns()
	var who := me()
	if who == null:
		if _sat:
			_sat = false
			_pulled = false
			target = null
			lock = 0.0
		_keep()
		return
	if not _sat:
		_sat = true
		_sight.call("tell")
		if _told < 3:
			_told += 1
			_hint("{heli_weapon} changes between rockets, missiles and guns, {tld_hand} fires." if not guns.is_empty() else "{heli_weapon} changes between rockets and missiles, {tld_hand} fires.")
	if not Core.mouse_should_be_captured() or Core.is_moving_blocked():
		_pulled = false
	if weapon == MISSILES and _works():
		_seek(dt)
	elif target != null or lock > 0.0:
		target = null
		lock = 0.0
	var wants := _pulled and _works() and Time.get_ticks_msec() > _busy
	if wants and _wait <= 0.0:
		match weapon:
			ROCKETS:
				_rocket()
			MISSILES:
				_launch()
	_keep()

var _who_fires := 0
func _mine() -> bool:
	return _who_fires == 0 or _who_fires == my_id()

# What's in front: the nose, and where the guns meet.
func ahead() -> Vector3:
	return -heli.global_basis.orthonormalized().z

func speed() -> Vector3:
	var v: Variant = heli.get("linear_velocity")
	return v if v is Vector3 and (v as Vector3).is_finite() else Vector3.ZERO

func _empty() -> void:
	_pulled = false
	_wait = 0.4
	_sight.call("tell")
	_hint(["No rockets left. Land and click a pod to load them.", "No missiles left. Land and click a rack to load them."][weapon])
	_play("load.ogg", heli.global_position, 4.0, -8.0, 2.0)

func _no_boom() -> void:
	_pulled = false
	_wait = 0.4
	_hint("Rockets and missiles need the explosives mod.")

func _play(n: String, at: Vector3, near: float, db: float, pitch := 1.0) -> void:
	var fx := load(FX) as GDScript if FileAccess.file_exists(FX) else null
	if fx:
		fx.call("play", self, n, at, near, db, pitch)

func _own_rids() -> Array:
	var out := []
	if heli is CollisionObject3D:
		out.append((heli as CollisionObject3D).get_rid())
	var all: Variant = heli.get("occupants")
	for o: Variant in all if all is Array else []:
		if is_instance_valid(o) and o is CollisionObject3D:
			out.append((o as CollisionObject3D).get_rid())
	return out

func _rocket() -> void:
	var b := boom()
	if b == null:
		_no_boom()
		return
	if left(ROCKETS) <= 0:
		_empty()
		return
	_wait = ROCKET_EVERY
	var i := 0 if int(rockets[0]) > int(rockets[1]) or rockets[0] == rockets[1] and _turn % 2 == 0 else 1
	_turn += 1
	var t: Vector2 = tubes()[clampi(int(rockets[i]) - 1, 0, TUBES - 1)]
	rockets[i] = int(rockets[i]) - 1
	var from := heli.global_transform * ((PODS[i] as Vector3) + Vector3(t.x, t.y, -0.45))
	var dir := (ahead() + heli.global_basis * Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.004).normalized()
	_claim()
	_show()
	b.call("fire", from, dir, speed(), Vector3.INF, _own_rids())
	last = { rocket = i, from = from, dir = dir }
	_sight.call("tell")

# ---------- missiles ----------

const LIVING := [&"tld_munkas", &"tld_wheelborg", &"tld_rabbit", &"tld_ratbug", &"tld_scorpion", &"tld_wasp"]

func _may_aim_at(n: Variant) -> bool:
	if not Missile.there(n) or is_same(n, heli) or heli.is_ancestor_of(n) or (n as Node).has_meta(&"tld_slot_saved") or (n as Node).has_meta(&"parked_in") or n.get("burnt") == true:
		return false
	if (n as Node).has_method("is_dead") and bool(n.call("is_dead")):
		return false
	var all: Variant = heli.get("occupants")
	return not (all is Array and (all as Array).has(n)) and not (n.get("seat") != null and is_instance_valid(n.get("seat")))

func _view() -> Transform3D:
	var cam := get_viewport().get_camera_3d()
	return cam.global_transform if cam else heli.global_transform

# How far off the middle of the view it is, or INF when it can't be seen.
func _off(n: Node3D, view: Transform3D) -> float:
	var to := Missile.middle(n) - view.origin
	var d := to.length()
	if d < LOCK_NEAR or d > LOCK_FAR:
		return INF
	return (-view.basis.z).angle_to(to)

func _seen(n: Node3D, view: Transform3D) -> bool:
	var at := Missile.middle(n) + Vector3.UP * 0.4
	return heli.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(view.origin, at, Layers.WORLD)).is_empty()

func _seek(dt: float) -> void:
	_look -= dt
	var view := _view()
	if target != null and not _may_aim_at(target):
		target = null
	if _look <= 0.0:
		_look = 0.1
		if target != null and (_off(target, view) > HOLD or not _seen(target, view)):
			target = null
		if target == null or lock < 1.0:
			var best: Node3D = null
			var near := CONE
			for g: StringName in [&"vehicle"] + LIVING:
				for n in get_tree().get_nodes_in_group(g):
					if not n is Node3D:
						continue
					var off := _off(n as Node3D, view)
					if is_same(n, target):
						off *= 0.5              # it doesn't jump about between two
					if off < near and _may_aim_at(n) and _seen(n as Node3D, view):
						near = off
						best = n as Node3D
			if not is_same(best, target) and (best != null or target == null or _off(target, view) > CONE * 1.6):
				target = best
				lock = 0.0
	if target == null:
		lock = 0.0
	else:
		lock = minf(lock + dt / LOCK_TIME, 1.0)

func _launch() -> void:
	var b := boom()
	if b == null:
		_no_boom()
		return
	if left(MISSILES) <= 0:
		_empty()
		return
	_pulled = false                      # one for each click
	_wait = MISSILE_EVERY
	var i := 0
	while missiles & (1 << i) == 0:
		i += 1
	missiles &= ~(1 << i)
	_count += 1
	var to: Node3D = target if lock >= 1.0 and _may_aim_at(target) else null
	var path := str(get_tree().current_scene.get_path_to(to)) if to and get_tree().current_scene else ""
	var q := [my_id(), _count, i, path, null, Time.get_ticks_msec()]
	flying.append(q)
	_send_off(q, to, true)
	_claim()
	_show()
	_sight.call("tell")
	last = { missile = q[4], at = to, rail = i }

# It leaves its rail, here and in the same way for everybody else.
func _send_off(q: Array, to: Node3D, own: bool) -> void:
	var sc := get_tree().current_scene
	if sc == null or not is_instance_valid(heli):
		return
	var m := Missile.new()
	m.mod = boom()
	m.ship = heli
	m.own = own
	m.skip = _own_rids()
	m.goal = to
	m.look = piece("Missile", 900.0)
	var low := float(heli.get("height")) < 7.0          # there's no room to fall
	m.v = speed() + ahead() * 9.0 - heli.global_basis.y.normalized() * (0.3 if low else 2.0)
	if low:
		m.drops = Missile.LOW
	sc.add_child(m)
	m.global_transform = Transform3D(heli.global_basis.orthonormalized(), heli.global_transform * (RAILS[q[2]] as Vector3))
	m.reset_physics_interpolation()
	q[4] = m
	if own:
		m.ended.connect(_over.bind(q[1]))

func _over(n: int) -> void:
	flying = flying.filter(func(q: Array) -> bool: return q[0] != my_id() or q[1] != n)
	_claim()

# Nothing flies for so long. So nothing stays in the list when a message got lost.
func _keep() -> void:
	if flying.is_empty():
		return
	var now := Time.get_ticks_msec()
	flying = flying.filter(func(q: Array) -> bool: return now - int(q[5]) < 13000)

func _near(path: String) -> Node3D:
	var sc := get_tree().current_scene
	return sc.get_node_or_null(NodePath(path)) as Node3D if sc and path != "" and not path.begins_with("/") else null

func _process(_dt: float) -> void:
	if is_instance_valid(heli) and heli.is_inside_tree():
		_hum()

# The soft tone while it looks for a target, and another when it has one. Only for who aims.
func _hum() -> void:
	var want := "" if target == null or not _sat or weapon != MISSILES else "lock" if lock >= 1.0 else "seek"
	if want == "":
		if _tone and _tone.playing:
			_tone.stop()
		return
	if _tone == null:
		_tone = AudioStreamPlayer.new()
		_tone.volume_db = -17.0
		_tone.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
		add_child(_tone)
	if not _tones.has(want):
		var s := AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(DIR + want + ".ogg")) if FileAccess.file_exists(DIR + want + ".ogg") else null
		if s:
			s.loop = true
		_tones[want] = s
	if _tones[want] != null and (_tone.stream != _tones[want] or not _tone.playing):
		_tone.stream = _tones[want]
		_tone.play()

# ---------- loading ----------

func aim(r: Node3D, from: Vector3, way: Vector3, most: float) -> float:
	if not is_instance_valid(heli) or not heli.is_inside_tree() or heli.get("landed") != true or heli.get("burnt") == true or full(r.get("what")):
		return INF
	var to := r.global_position - from
	var along := to.dot(way)
	return along if along > 0.05 and along < minf(most + 1.1, 2.9) and (to - way * along).length() < float(r.get("wide")) else INF

func full(what: int) -> bool:
	return left(what) >= [TUBES * 2, RAILS.size()][what]

func load_up(what: int) -> void:
	if heli.get("landed") != true:
		return
	match what:
		ROCKETS:
			rockets = [TUBES, TUBES]
		MISSILES:
			missiles = (1 << RAILS.size()) - 1
	_claim()
	_show()
	_play("load.ogg", heli.global_position + Vector3.UP * 1.3, 6.0, 0.0, 0.75)

# ---------- for the save and for the others ----------

func save_data() -> Dictionary:
	return { arms = [int(rockets[0]), int(rockets[1]), missiles] }

func load_data(d: Dictionary) -> void:
	var s: Variant = d.get("arms")
	if s is Array and (s as Array).size() >= 3:
		_take(s[0], s[1], s[2])

func get_net_state() -> Array:
	return [int(rockets[0]), int(rockets[1]), missiles, my_id() if _mine() else _who_fires, flying.map(func(q: Array) -> Array: return [q[0], q[1], q[2], q[3]])]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() < 5 or not s[3] is int or not s[4] is Array:
		return
	_missiles_of_others(s[4])
	if Time.get_ticks_msec() < _until:
		return
	_take(s[0], s[1], s[2])
	_who_fires = s[3]
	if s[3] != my_id() and _fresh():
		_busy = Time.get_ticks_msec() + 500

func _fresh() -> bool:
	return flying.any(func(q: Array) -> bool: return q[0] != my_id() and Time.get_ticks_msec() - int(q[5]) < 600)

func _take(a: Variant, b: Variant, c: Variant) -> void:
	for v: Variant in [a, b, c]:
		if not (v is int or v is float):
			return
	rockets = [clampi(int(a), 0, TUBES), clampi(int(b), 0, TUBES)]
	missiles = int(c) & 63
	_show()

# New ones fly off here too, and those that aren't in the list any more have ended.
func _missiles_of_others(list: Array) -> void:
	var there := {}
	for e: Variant in list.slice(0, 12):
		if not e is Array or (e as Array).size() < 4 or not e[0] is int or not e[1] is int or not e[2] is int or not e[3] is String or e[0] == my_id():
			continue
		var k := "%d %d" % [e[0], e[1]]
		there[k] = true
		if _known.has(k):
			continue
		_known[k] = true
		if int(e[2]) < 0 or int(e[2]) >= RAILS.size():
			continue
		var q := [e[0], e[1], e[2], e[3], null, Time.get_ticks_msec()]
		flying.append(q)
		_send_off(q, _near(e[3]), false)
	for q: Array in flying:
		if q[0] != my_id() and not there.has("%d %d" % [q[0], q[1]]) and is_instance_valid(q[4]):
			(q[4] as Node).call("_end", (q[4] as Node3D).global_position)
	flying = flying.filter(func(q: Array) -> bool: return q[0] == my_id() or there.has("%d %d" % [q[0], q[1]]))

var _known := {}
