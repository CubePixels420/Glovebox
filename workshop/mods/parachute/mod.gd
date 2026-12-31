extends Node
# Parachutes. Who has one on his back and whose is open is known to everybody, and everybody draws it. Coming down with it is only
# up to the one who hangs on it.

const Look := preload("look.gd")
const KEY := "glovebox_chute"
const JUMP := &"jump"
const FALLS := 5.0           # m/s down before it can open
const SINK := 5.2            # m/s
const DRIVE := 6.0           # m/s ahead
const NO := 0
const WORN := 1
const OPEN := 2
const HOLED := 3             # a bullet went through: it leaks and comes down faster
const TORN := 4              # and now it's in rags

var glovebox: Node
var _is := {}                # player: NO, WORN or OPEN. 0 is you when you're on your own
var _packs := {}             # player: the pack on his back
var _tops := {}              # player: the canopy over him
var _t := 0.0
var _told := 0.0

func _ready() -> void:
	process_priority = 1003
	process_physics_priority = -5        # before the player moves
	glovebox.add_tool("Put on or take off a parachute", func() -> void: wear(state(me_id()) == NO), "There's also one under every seat of the helicopter. When you fall, press Space.")
	var net := _net()
	if net:
		if net.has_signal(&"big_message"):
			net.connect(&"big_message", _heard)
		if net.has_signal(&"player_joined"):
			net.connect(&"player_joined", func(p: int) -> void:
				if _host():
					_net().call("send_big", p, KEY, ["all", _is]))

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	return _net() != null and bool(_net().call("is_online"))

func _host() -> bool:
	return _online() and bool(_net().call("is_server"))

func me_id() -> int:
	return int(_net().call("my_id")) if _online() else 0

func me() -> CharacterBody3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is CharacterBody3D and p.get("remote") != true:
			return p
	return null

func state(p: int) -> int:
	return int(_is.get(p, NO))

# ---------- for you ----------

func wears() -> bool:
	return state(me_id()) != NO

func wear(yes: bool) -> void:
	_be(WORN if yes else NO)

# Somebody's bullet, from here in this direction, as far as nothing stops it.
func bullet(from: Vector3, dir: Vector3, far: float) -> void:
	for p: int in _tops:
		var c: Variant = _tops[p]
		if not is_instance_valid(c) or state(p) < OPEN or state(p) == TORN:
			continue
		var at := _through(c as Node3D, from, dir.normalized(), far)
		if at == Vector3.INF:
			continue
		var w := get_viewport().get_world_3d().direct_space_state
		if not w.intersect_ray(PhysicsRayQueryParameters3D.create(from, at, Layers.WORLD)).is_empty():
			continue
		if p == me_id():
			_shot()
		elif _online():
			_net().call("send_big", p if _host() else 1, KEY, ["shot", p])

# Where it meets the cloth: the upper half of a flat ball.
func _through(c: Node3D, from: Vector3, dir: Vector3, far: float) -> Vector3:
	var size := Vector3(Look.WIDE, 1.9, Look.WIDE)
	var mid := c.global_transform.origin + Vector3.UP * (Look.ROPES + 0.1)
	var a := (from - mid) / size
	var d := dir / size
	var h := a.dot(d) / d.length_squared()
	var q := h * h - (a.length_squared() - 1.0) / d.length_squared()
	if q < 0.0:
		return Vector3.INF
	for t: float in [-h - sqrt(q), -h + sqrt(q)]:
		var at := from + dir * t
		if t > 0.0 and t < far and at.y > mid.y - 0.15:
			return at
	return Vector3.INF

func _shot() -> void:
	var s := state(me_id())
	if s == OPEN or s == HOLED:
		_be(s + 1)
		_noise(false)

func _be(what: int) -> void:
	var p := me_id()
	if state(p) == what:
		return
	var was := state(p)
	_is[p] = what
	if what == OPEN or was >= OPEN and what < OPEN:
		_noise(what == OPEN)
	if _online():
		_net().call("send_big", 0 if _host() else 1, KEY, ["is", p, what])

func _heard(sender: int, key: String, v: Variant) -> void:
	if key != KEY or not v is Array or v.is_empty():
		return
	if v[0] == "all" and sender == 1 and v.size() == 2 and v[1] is Dictionary:
		for p: Variant in v[1]:
			if p is int and p != me_id() and v[1][p] is int:
				_is[p] = clampi(v[1][p], NO, TORN)
	elif v[0] == "shot" and v.size() == 2 and v[1] is int:
		if v[1] == me_id():
			_shot()
		elif _host():
			_net().call("send_big", v[1], KEY, v)
	elif v[0] == "is" and v.size() == 3 and v[1] is int and v[2] is int:
		if v[1] == me_id() or sender != 1 and sender != v[1]:
			return
		_is[v[1]] = clampi(v[2], NO, TORN)
		if _host():
			_net().call("send_big", 0, KEY, v)

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed(JUMP) and not e.is_echo() and state(me_id()) == WORN and Core.mouse_should_be_captured() and not Core.is_moving_blocked():
		var m := me()
		if m and _falls(m) and m.velocity.y < -FALLS:
			_be(OPEN)
			get_viewport().set_input_as_handled()

func _falls(m: CharacterBody3D) -> bool:
	return m.get("seat") == null and int(m.get("mode")) == 0 and not m.is_on_floor()

func _physics_process(dt: float) -> void:
	var m := me()
	if m == null or state(me_id()) == NO:
		return
	var needs := get_tree().current_scene.get_node_or_null(^"Needs") if get_tree().current_scene else null
	if needs and float(needs.get("_dead_t")) >= 0.0:
		_be(NO)
		return
	if state(me_id()) == WORN:
		_told -= dt
		if _falls(m) and m.velocity.y < -9.0 and _told <= 0.0:
			_told = 20.0
			var c := load("res://addons/tld_items/tld_controls.gd") as GDScript
			get_node(^"/root/Core").call("toast", c.call("hint", tr("Press {jump} to open the parachute!")))
		return
	if not _falls(m):
		_be(WORN if state(me_id()) != TORN else NO)       # rags are no use to anybody
		return
	# It goes where you look. The game pulls him down in every step, this takes that off again.
	var intent: Variant = m.get("intent")
	var go: Vector2 = intent.move if intent != null else Vector2.ZERO
	var look := Basis(Vector3.UP, float(m.get("yaw")))
	var fwd := clampf(go.y, -1.0, 1.0)
	var want := look * Vector3(clampf(go.x, -1.0, 1.0) * 3.0, 0.0, -(DRIVE + fwd * (4.0 if fwd > 0.0 else 5.0)))
	var sink := SINK + maxf(fwd, 0.0) * 2.0 + minf(fwd, 0.0) * 1.2
	var v := m.velocity
	var s := state(me_id())
	if s == HOLED:
		sink += 3.6
		want *= 0.8
	elif s == TORN:
		# It drags a little and nothing more, and what's left of it turns him round and round.
		sink = 38.0
		want = look * Vector3(2.5 * sin(_t * 2.1), 0.0, 2.5 * cos(_t * 1.7))
		m.set("yaw", float(m.get("yaw")) + dt * (1.7 + 0.7 * sin(_t * 1.3)))
	v.x = lerpf(v.x, want.x, 1.0 - exp(-dt * 1.3))
	v.z = lerpf(v.z, want.z, 1.0 - exp(-dt * 1.3))
	v.y = lerpf(v.y, -sink, 1.0 - exp(-dt * (2.6 if s != TORN else 1.1))) + float(m.get("gravity")) * dt
	m.velocity = v
	if needs and s != TORN:              # how fast he fell before doesn't count any more
		needs.set("_fall_v", v.y)
		needs.set("_fall_top", FloatingOrigin.to_world_of(m, m.global_position).y)

# ---------- for everybody ----------

func _who(p: int) -> Node3D:
	if p == me_id():
		return me()
	var n: Variant = _net().call("player_node", p) if _online() else null
	return n as Node3D if is_instance_valid(n) else null

func _process(dt: float) -> void:
	_t += dt
	for p: int in _is.keys():
		var who := _who(p)
		var s := state(p) if who else NO
		_back(p, who, s)
		_over(p, who, s, dt)
		if who == null and p != me_id():
			_is.erase(p)

func _back(p: int, who: Node3D, s: int) -> void:
	var pack: Variant = _packs.get(p)
	if s == NO:
		if is_instance_valid(pack):
			pack.queue_free()
		_packs.erase(p)
		return
	if is_instance_valid(pack):
		return
	var hm := who.get_node_or_null(^"HumanModel")
	var sk := hm.get("skel") as Skeleton3D if hm else null
	if sk == null:
		return
	var a := BoneAttachment3D.new()
	a.bone_name = "spine_03"
	sk.add_child(a)
	var g := Look.pack(false)
	a.add_child(g)
	# Measured on the resting body: behind the back, upright.
	var rest := sk.get_bone_global_rest(sk.find_bone("spine_03"))
	g.transform = rest.affine_inverse() * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), rest.origin + Vector3(0, 0.12, -0.20))
	for m: MeshInstance3D in g.find_children("*", "MeshInstance3D", true, false):
		m.layers = (sk.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).layers if not sk.find_children("*", "MeshInstance3D", true, false).is_empty() else 1
	_packs[p] = a

func _over(p: int, who: Node3D, s: int, dt: float) -> void:
	var open := s >= OPEN
	var c: Variant = _tops.get(p)
	if not is_instance_valid(c):
		if not open:
			_tops.erase(p)
			return
		c = Look.canopy()
		get_tree().current_scene.add_child(c)
		c.set_meta(&"full", 0.0)
		_tops[p] = c
	var full := move_toward(float(c.get_meta(&"full")), 1.0 if open else 0.0, dt * (0.9 if open else 1.6))
	c.set_meta(&"full", full)
	if open and int(c.get_meta(&"how", OPEN)) != s:
		c.set_meta(&"how", s)
		Look.tear(c, s - OPEN)
	if full <= 0.0 or who == null:
		c.queue_free()
		_tops.erase(p)
		return
	var at := who.get_global_transform_interpolated().origin + Vector3.UP * 1.35
	var sway := Basis(Vector3.RIGHT, 0.05 * sin(_t * 1.1 + p)) * Basis(Vector3.BACK, 0.06 * sin(_t * 0.83 + p * 2.0))
	var k := smoothstep(0.0, 1.0, full)
	var wide := lerpf(0.08, 1.0, k * k)
	if s == TORN:
		# Rags on their ropes: narrow and long, whipping about, and it turns.
		var f := 0.34 + 0.07 * sin(_t * 13.0) + 0.05 * sin(_t * 21.0 + 1.0)
		var lean := Basis(Vector3.RIGHT, 0.30 * sin(_t * 3.1)) * Basis(Vector3.BACK, 0.34 * sin(_t * 2.3 + 1.0))
		(c as Node3D).global_transform = Transform3D(Basis(Vector3.UP, _t * 2.6) * lean * Basis.from_scale(Vector3(f, 1.12 + 0.06 * sin(_t * 17.0), f * 1.35)), at)
		return
	(c as Node3D).global_transform = Transform3D(Basis(Vector3.UP, float(who.get("yaw"))) * sway * Basis.from_scale(Vector3(wide, lerpf(0.75, 1.0, k), wide)), at)

func _noise(open: bool) -> void:
	var s := Look.sound("open.ogg" if open else "close.ogg")
	if s == null:
		return
	var a := AudioStreamPlayer.new()
	a.stream = s
	a.volume_db = -4.0
	a.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	add_child(a)
	a.finished.connect(a.queue_free)
	a.play()
