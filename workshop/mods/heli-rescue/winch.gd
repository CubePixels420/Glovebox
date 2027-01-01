extends Node3D
# The winch over the right door: 30 metres of steel cable with a seat and a hook at the end.
# The seat is one of the helicopter's own seats whose place moves, so getting on, riding along and showing it to the others works like in
# any car. What the hook holds is pulled the way the tow rope pulls a car: every player's game pulls only what it moves itself, and the
# helicopter's rotor carries the weight on top (flight.gd reads "rope_pull").

const DIR := "res://glovebox/mods/heli-rescue/"
const DOWN := &"rescue_winch_down"
const UP := &"rescue_winch_up"
const HOOK := &"rescue_winch_hook"
const PULLEY := Vector3(1.32, 2.395, -0.98)
const HIPS := Vector3(0, -0.965, 0.17)       # of somebody on the seat, from the end of the cable
const SEAT := 5
const LEAST := 0.20          # metres of cable that always hang out
const MOST := 30.0
const OUT := 0.45            # with more than this out, the seat is folded down
const TALL := 1.34           # from the end of the cable to the hook under the seat
const SPEED := 1.7           # m/s
const SLOW := 0.9            # with something on the hook
const NEAR := 1.8            # how close the hook has to be to something
const CLIMB := 4.5         # m/s, how fast it goes up with something on the hook
const LOST := 5.0            # stretched this far, somebody got teleported
const G := 9.8

var heli: RigidBody3D
var run := 0                 # 1 lets it down, -1 pulls it up
var length := LEAST
var load_path := ""          # what's on the hook, from the scene's root
var load_at := Vector3.ZERO  # where the hook holds it
var tip := Vector3.ZERO      # the end of the cable

var _load: RigidBody3D
var _braked: Variant         # did that car hold its brakes when empty?
var _speed := Vector3.ZERO
var _was := Vector3.INF      # the end of the cable before this step and after it, seen from the helicopter
var _now := Vector3.INF
var _by_key := 0
var _until := 0
var _asked := 0
var _look := 0.0
var _gone := 0.0           # how long what's on the hook can't be found
var _last := Vector3.INF     # where the load was, for the speed of one that somebody else moves
var _load_speed := Vector3.ZERO
var _near: RigidBody3D
var _lies := false           # the end of the cable lies on the ground
var _told := 12.0
var _hook: Node3D
var _seat: Node3D
var _pad: Node3D
var _pad_was := Transform3D()
var _line: MeshInstance3D
var _label: Label
var _sound: AudioStreamPlayer3D

# What you look at: the seat on the cable, and the two buttons on the wall behind the right door.
class Grip extends Node3D:
	var winch: Node3D
	var what := "seat"
	var vehicle: Node:
		get: return self
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, way: Vector3, most: float) -> float:
		return winch.call("aim", self, from, way, most)
	func can_interact(_by: Node) -> bool:
		return true
	func get_interact_text() -> String:
		return winch.call("says", what)
	func use_press(by: Node) -> void:
		winch.call("press", what, by)
	func get_take_off_text(_by: Node = null) -> String:
		return winch.call("says", "hook") if what == "seat" else ""
	func take_off_press(_by: Node) -> void:
		if what == "seat":
			winch.call("grab")

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	process_priority = -20             # before the players sit down on it
	process_physics_priority = 5       # after the cars
	for q: Array in [[DOWN, KEY_PAGEDOWN, "Winch down (rescue helicopter)"], [UP, KEY_PAGEUP, "Winch up (rescue helicopter)"], [HOOK, KEY_END, "Winch hook on and off (rescue helicopter)"]]:
		InputSetup.add_action(q[0], [InputSetup.key(q[1])])
		InputSetup.set_label(q[0], q[2])
	var body := heli.get_node_or_null(^"Body")
	_hook = _take(body, "WinchHook")
	_seat = _take(body, "WinchSeat")
	_pad = _take(body, "WinchPad")
	if _pad:
		_pad_was = _pad.transform
		if _seat:
			remove_child(_pad)
			_seat.add_child(_pad)
	_line = MeshInstance3D.new()
	_line.name = "Cable"
	var c := CylinderMesh.new()
	c.top_radius = 0.011
	c.bottom_radius = 0.011
	c.height = 1.0
	c.radial_segments = 5
	c.rings = 0
	_line.mesh = c
	_line.material_override = (preload("looks.gd") as GDScript).call("steel")
	_line.set_meta(&"tld_no_wear", true)
	add_child(_line)
	for n: Node in [_hook, _seat, _line]:
		if n is Node3D:
			(n as Node3D).physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for q: Array in [["seat", Vector3.ZERO], ["up", Vector3(0.855, 1.41, -0.237)], ["down", Vector3(0.855, 1.33, -0.237)]]:
		var g := Grip.new()
		g.name = "Winch" + str(q[0]).capitalize()
		g.winch = self
		g.what = q[0]
		g.set_meta(&"attached_to", heli)         # or you couldn't reach it from a seat
		add_child(g)
		g.position = q[1]
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_label.offset_right = -28.0
	_label.offset_left = -28.0
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_label.add_theme_constant_override("outline_size", 5)
	_label.add_theme_font_size_override("font_size", 17)
	_label.visible = false
	layer.add_child(_label)
	tip = heli.global_transform * (PULLEY + Vector3.DOWN * length)

# A piece of the model. It moves with the cable from now on.
func _take(body: Node, n: String) -> Node3D:
	var p := body.find_child(n, true, false) as Node3D if body else null
	if p == null:
		return null
	p.get_parent().remove_child(p)
	p.owner = null
	add_child(p)
	return p

# ---------- what the others ask ----------

func rider() -> Node3D:
	var all: Variant = heli.get("occupants")
	return all[SEAT] as Node3D if all is Array and (all as Array).size() > SEAT and is_instance_valid(all[SEAT]) else null

func is_up() -> bool:
	return length <= LEAST + 0.08

func down_there() -> bool:
	return length > OUT or load_path != "" or rider() != null

func shifted(offset: Vector3) -> void:
	tip -= offset
	if _last.is_finite():
		_last -= offset

# Where you stand after getting off: beside the seat, or you just let go of it.
func way_off() -> Vector3:
	var aside := heli.global_basis.x
	aside.y = 0.0
	var at := tip + aside.normalized() * 0.65
	var hit := _ray(at + Vector3.UP * 0.2, at + Vector3.DOWN * 3.2)
	return (hit.position as Vector3) + Vector3.UP * 0.05 if not hit.is_empty() else at + Vector3.DOWN * 1.7

func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, Layers.WORLD | Layers.VEHICLES)
	q.exclude = [heli.get_rid(), _load.get_rid()] if held() else [heli.get_rid()]
	return heli.get_world_3d().direct_space_state.intersect_ray(q)

func held() -> bool:
	return is_instance_valid(_load) and _load.is_inside_tree()

# The hook hangs under the seat.
func _long() -> float:
	return TALL if down_there() else 0.28

# ---------- working it ----------

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func go(way: int) -> void:
	if way == run:
		return
	_claim()
	run = way

func says(what: String) -> String:
	match what:
		"up":
			return tr("Stop the winch") if run < 0 else tr("Pull the cable up")
		"down":
			return tr("Stop the winch") if run > 0 else tr("Let the cable down")
		"hook":
			return tr("Take it off the hook") if load_path != "" else tr("Hook it on") if is_instance_valid(_near) else ""
	return tr("Sit on the rescue seat")

func press(what: String, by: Node) -> void:
	if what == "seat":
		if rider() == null and by is Node3D:
			heli.call("request_seat", by, SEAT)
		return
	var way := -1 if what == "up" else 1
	go(0 if run == way else way)

func aim(g: Node3D, from: Vector3, way: Vector3, most: float) -> float:
	if not is_instance_valid(heli) or not heli.is_inside_tree():
		return INF
	if g.get("what") != "seat":
		var l := heli.global_transform.affine_inverse() * from
		if absf(l.x) > 1.0 or l.y < 0.8 or l.y > 2.2 or l.z < -1.9 or l.z > 1.0:
			return INF               # only from inside
		var to := g.global_position - from
		var along := to.dot(way)
		return along if along > 0.05 and along < minf(most + 0.15, 1.9) and (to - way * along).length() < 0.045 else INF
	if rider() != null:
		return INF
	var bottom := tip + Vector3.DOWN * _long()
	var end := from + way * minf(most + 0.1, 2.6)
	var c := Geometry3D.get_closest_points_between_segments(from, end, tip, bottom)
	return from.distance_to(c[0]) if c[0].distance_to(c[1]) < 0.24 else INF

func _mine() -> Node3D:
	return heli.call("_local_occupant") as Node3D

func _keys(dt: float) -> void:
	var me := _mine()
	var can: bool = me != null and Core.mouse_should_be_captured() and not Core.is_moving_blocked() and heli.call("has_power")
	var way := (int(Input.is_action_pressed(DOWN)) - int(Input.is_action_pressed(UP))) if can else 0
	if way != _by_key:
		_by_key = way
		go(way)
	if can and Input.is_action_just_pressed(HOOK):
		grab()
	_told = maxf(_told - dt, 0.0) if me != null else 12.0
	_say(me)

func _say(me: Node3D) -> void:
	var out := me != null and Core.mouse_should_be_captured() and (_told > 0.0 or not is_up() or run != 0 or load_path != "" or is_instance_valid(_near) or rider() == me)
	if _label.visible != out:
		_label.visible = out
	if not out:
		return
	var s := tr("Winch: %d m") % roundi(length - LEAST) + "\n" + tr("{rescue_winch_down} down   {rescue_winch_up} up")
	if load_path != "":
		s += "\n" + tr("{rescue_winch_hook} take it off the hook")
	elif is_instance_valid(_near):
		s += "\n" + tr("{rescue_winch_hook} hook it on")
	if rider() == me:
		s += "\n" + (tr("{interact} climb in") if is_up() and float(heli.get("height")) > 1.2 else tr("{interact} get off"))
	var c := heli.get("Controls") as GDScript
	s = c.call("hint", s) if c else s
	if _label.text != s:
		_label.text = s

# ---------- the hook ----------

# What hangs right under the hook or stands right beside it. Cars before things.
func _find() -> RigidBody3D:
	if load_path != "" or is_up() or (heli.get("burnt") == true):
		return null
	var at := tip + Vector3.DOWN * _long()
	var best: RigidBody3D = null
	var far := INF
	for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var b := v as RigidBody3D
		if b == null or b == heli or b.global_position.distance_squared_to(at) > 400.0 or b.has_meta(&"carried_by") or not b.get("_body_box") is AABB:
			continue
		var box: AABB = b.get("_body_box")
		var p := b.to_local(at)
		var d := p.distance_to(p.clamp(box.position, box.end))
		if d < NEAR and d < far:
			far = d
			best = b
	if best:
		return best
	var ball := SphereShape3D.new()
	ball.radius = NEAR
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = ball
	q.transform = Transform3D(Basis(), at)
	q.collision_mask = Layers.PROPS
	for h: Dictionary in heli.get_world_3d().direct_space_state.intersect_shape(q, 16):
		var b := h.collider as RigidBody3D
		if b == null or b.freeze or b == heli or b.is_in_group(&"vehicle") or b.has_meta(&"carried_by") or b.has_meta(&"attached_to"):
			continue
		var d := b.global_position.distance_to(at)
		if d < far:
			far = d
			best = b
	return best

# Hooks on what's there, or lets go of what hangs on it.
func grab() -> void:
	if load_path != "":
		_claim()
		_set_load("", Vector3.ZERO)
		_click()
		return
	var b := _find()
	if b == null:
		return
	if b.mass > 3000.0 * float(heli.call("strength")):
		get_node(^"/root/Core").call("toast", tr("That's too heavy for the helicopter."))
		return
	_claim()
	var at := b.to_local(b.global_transform * b.center_of_mass)
	if b.get("_body_box") is AABB and b.is_in_group(&"vehicle"):
		at.y = (b.get("_body_box") as AABB).end.y
	else:
		at = b.to_local(b.to_global(at) + Vector3.UP * 0.18)
	_set_load(str(get_tree().current_scene.get_path_to(b)), at)
	length = clampf((b.to_global(at) - _top()).length() - _long() + 0.05, LEAST, MOST + NEAR)
	_click()

func _set_load(path: String, at: Vector3) -> void:
	if path == load_path and at == load_at:
		return
	_free()
	load_path = path
	load_at = at
	_look = 0.0
	_seek()

func _free() -> void:
	if is_instance_valid(_load):
		if _braked != null:
			_load.set("brakes_when_empty", _braked)
		if is_instance_valid(heli):
			heli.remove_collision_exception_with(_load)
	_load = null
	_braked = null
	_last = Vector3.INF

func _seek() -> void:
	if load_path == "" or held() or get_tree().current_scene == null:
		return
	var n := get_tree().current_scene.get_node_or_null(NodePath(load_path))
	if n is RigidBody3D and n != heli and not n.is_queued_for_deletion():
		_load = n
		_load.sleeping = false
		heli.add_collision_exception_with(_load)        # it may swing against the door without harm
		if _load.is_in_group(&"vehicle"):
			_braked = _load.get("brakes_when_empty")
			if _here(_load) and _load.call("driver") == null and _load.get("handbrake_on") == true:
				_load.set("handbrake_on", false)

func _exit_tree() -> void:
	_free()

func _click() -> void:
	var f := "res://assets/shared/sounds/radiobutton.ogg"
	if not ResourceLoader.exists(f):
		return
	var s := AudioStreamPlayer3D.new()
	s.stream = load(f)
	s.pitch_scale = 0.55
	s.unit_size = 5.0
	add_child(s)
	s.global_position = tip
	s.finished.connect(s.queue_free)
	s.play()

# ---------- every step ----------

func _top() -> Vector3:
	return heli.global_transform * PULLEY

func _net() -> Node:
	var net := get_node_or_null(^"/root/Net")
	return net if net and bool(net.call("is_online")) else null

# Does this player's game move that thing?
func _here(b: Node) -> bool:
	if b.has_method("is_simulated_here"):
		return b.call("is_simulated_here")
	var net := _net()
	var e: Node = net.call("entity_of", b) if net else null
	return e == null or bool(e.call("is_local_owner"))

func _keeper() -> bool:
	var net := _net()
	return net == null or bool(net.call("is_server"))

func _least() -> float:
	if not held():
		return LEAST
	# A car stays under the wheels, other things come up to the door.
	return 2.9 if _load.is_in_group(&"vehicle") else LEAST + 0.5

func _physics_process(dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree():
		return
	_look -= dt
	if _look <= 0.0:
		_look = 0.25
		_seek()
		_gone = _gone + 0.25 if load_path != "" and not held() else 0.0
		if _gone > 60.0 and (_keeper() or _here(heli)):        # it's gone for good
			_claim()
			_set_load("", Vector3.ZERO)
		_near = _find() if _mine() != null or _somebody_near() else null
	if run != 0:
		var v := SLOW if held() else SPEED
		var to := move_toward(length, MOST if run > 0 else minf(_least(), length), v * dt)
		# On the ground there's no use in letting down more.
		if run > 0 and (_lies and _top().distance_to(tip) < length - 0.4) or to == length or heli.get("burnt") == true:
			run = 0
		else:
			length = to
	var top := _top()
	if held():
		_pull(dt, top)
	elif is_up() and rider() == null:
		tip = top - heli.global_basis.y.normalized() * length
		_speed = heli.linear_velocity
		_lies = false
	else:
		_swing(dt, top)
	_was = _now if _now.is_finite() else heli.to_local(tip)
	_now = heli.to_local(tip)

# Somebody on foot who could hook something on.
func _somebody_near() -> bool:
	if is_up():
		return false
	var cam := get_viewport().get_camera_3d()
	return cam != null and cam.global_position.distance_squared_to(tip) < 25.0

# The end of the cable is a weight that hangs on it, and lies on the ground when there's enough cable.
func _swing(dt: float, top: Vector3) -> void:
	var was := tip
	_speed.y -= G * dt
	_speed *= exp(-dt * 0.45)
	tip += _speed * dt
	var d := tip - top
	if d.length() > length * 2.0 + 8.0:
		tip = top + Vector3.DOWN * length
		_speed = heli.linear_velocity
		return
	if d.length() > length:
		tip = top + d.normalized() * length
	# Not through the cabin.
	var l := heli.to_local(tip)
	if l.y > 0.3 and l.y < 2.5 and absf(l.x) < PULLEY.x - 0.04 and l.z > -4.0 and l.z < 3.0:
		l.x = PULLEY.x - 0.04
		tip = heli.to_global(l)
	_lies = false
	var hit := _ray(tip + Vector3.UP * 0.6, tip + Vector3.DOWN * 2.2)
	if not hit.is_empty() and tip.y < (hit.position as Vector3).y + _long():
		tip.y = minf((hit.position as Vector3).y + _long(), top.y - LEAST)
		_lies = true
	_speed = (tip - was) / dt
	if _lies:
		_speed.x *= 0.85
		_speed.z *= 0.85
	_speed = _speed.limit_length(80.0)

func _pull(dt: float, top: Vector3) -> void:
	var b := _load.global_transform * load_at
	var v := (b - _last) / dt if _last.is_finite() else Vector3.ZERO
	if v.length() < 90.0:
		_load_speed = _load_speed.lerp(v, 0.35)
	_last = b
	var l := length + TALL
	var d := top.distance_to(b)
	if d > l + LOST or heli.has_meta(&"carried_by") or _load.has_meta(&"carried_by"):
		if _keeper() or _here(heli):
			_claim()
			_set_load("", Vector3.ZERO)
		return
	if d < 0.05:
		return
	var way := (b - top) / d
	tip = top + way * minf(d, length)
	if d > TALL + 0.3:
		tip = b - way * TALL
	_speed = _load_speed
	_lies = d < l - 0.3
	if heli.freeze:
		return
	var ours := _here(heli)
	var its := _here(_load)
	var empty: bool = not _load.has_method("driver") or _load.call("driver") == null
	if ours and not its and empty and Time.get_ticks_msec() - _asked > 400:
		_asked = Time.get_ticks_msec()
		var net := _net()
		var e: Node = net.call("entity_of", _load) if net else null
		if e:
			e.call("take_control")
	if its and _load.freeze:
		return
	if its and _braked != null and empty:
		_load.set("brakes_when_empty", false)
	# The game holds a car down for some seconds once it goes up faster than 7 m/s, because that's how cars look that got flung. So with
	# something on the hook the helicopter climbs slower, and the game forgets what it has seen.
	if ours and heli.linear_velocity.y > CLIMB:
		heli.apply_central_force(Vector3.DOWN * (heli.linear_velocity.y - CLIMB) * (heli.mass + _load.mass) * 8.0)
	if its and "_flung_s" in _load:
		_load.set("_flung_s", INF)
	if d <= l:
		return
	if its and _load.sleeping:
		_load.sleeping = false
	var vb := _load.linear_velocity + _load.angular_velocity.cross(b - _load.global_transform * _load.center_of_mass) if its else _load_speed
	var vh := heli.linear_velocity + heli.angular_velocity.cross(top - heli.global_transform * heli.center_of_mass)
	var m := heli.mass * _load.mass / (heli.mass + _load.mass)
	var w := 13.0 if ours and its else 5.5
	var f := clampf(m * w * w * (d - l) + m * w * (1.3 if ours and its else 2.0) * (vb - vh).dot(way), 0.0, m * 55.0)
	heli.set_meta(&"rope_pull", [Engine.get_physics_frames(), way * f])      # the rotor carries that
	_load.set_meta(&"rope_pull", [Engine.get_physics_frames(), -way * f])
	if ours:
		heli.sleeping = false
		# The pilot holds against the weight on one side, so most of the pull goes through the middle.
		heli.apply_force(way * f, heli.global_basis * Vector3(PULLEY.x * 0.25, heli.center_of_mass.y + 0.3, heli.center_of_mass.z * 0.7 + PULLEY.z * 0.3))
	if its:
		_load.apply_force(-way * f, b - _load.global_position)
		# It doesn't swing forever.
		var aside := _load.linear_velocity - heli.linear_velocity
		aside.y = 0.0
		_load.apply_central_force(-aside * _load.mass * 0.5)
		_load.angular_velocity *= exp(-dt * 1.0)

# ---------- what you see ----------

func _process(dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree() or not _now.is_finite():
		return
	_keys(dt)
	var k := Engine.get_physics_interpolation_fraction() if get_tree().physics_interpolation else 1.0
	var ship := heli.get_global_transform_interpolated()
	var at := ship * _was.lerp(_now, k)
	var top := ship * PULLEY
	var cable := at - top
	var n := cable.length()
	var flat := -ship.basis.z
	flat.y = 0.0
	var upright := Basis.looking_at(flat.normalized()) if flat.length() > 0.1 else Basis()
	if n > 0.02:
		var y := -cable / n
		var x := upright.x
		var z := x.cross(y).normalized()
		_line.global_transform = Transform3D(Basis(y.cross(z).normalized(), y * n, z), (at + top) * 0.5)
	# Hanging still it's straight, and with the helicopter up in the wind the seat leans with the cable.
	var lean := upright
	if n > 0.3 and not _lies:
		var y := (-cable / n).slerp(Vector3.UP, 0.35) if cable.y < 0.0 else Vector3.UP
		var x := (upright.x - y * upright.x.dot(y)).normalized()
		lean = Basis(x, y, x.cross(y))
	var out := down_there()
	if _hook:
		_hook.global_transform = Transform3D(lean, at)
	if _seat:
		_seat.visible = out
		_seat.global_transform = Transform3D(lean, at)
		if _pad:
			_pad.transform = _pad_was * Transform3D(Basis(Vector3.RIGHT, 1.35 * (1.0 - smoothstep(OUT, OUT + 0.9, length)) if rider() == null else 0.0), Vector3.ZERO)
	# The place to sit goes with it.
	var seats: Variant = heli.get("seats")
	if seats is Array and (seats as Array).size() > SEAT:
		var s := seats[SEAT] as Node3D
		var l := ship.affine_inverse() * Transform3D(lean, at)
		s.transform = l.translated_local(HIPS + heli.get("EYES"))
		var p := heli.get_node_or_null(^"SitPoint5") as Node3D
		if p:
			p.transform = l.translated_local(HIPS)
	_hum(run != 0)

func _hum(on: bool) -> void:
	if _sound == null:
		if not on or not FileAccess.file_exists(DIR + "winch.ogg"):
			return
		_sound = AudioStreamPlayer3D.new()
		var s := AudioStreamOggVorbis.load_from_file(DIR + "winch.ogg")
		if s:
			s.loop = true
		_sound.stream = s
		_sound.unit_size = 5.0
		_sound.max_distance = 60.0
		add_child(_sound)
		_sound.position = PULLEY
	if on != _sound.playing:
		_sound.pitch_scale = 0.86 if held() else 1.0 if run > 0 else 0.94
		_sound.playing = on

# ---------- for the save and for the others ----------

func save_data() -> Dictionary:
	return { winch = [snappedf(length, 0.01), load_path, load_at] } if length > LEAST + 0.01 or load_path != "" else {}

func load_data(d: Dictionary) -> void:
	var w: Variant = d.get("winch")
	if w is Array and w.size() == 3:
		_adopt([0, w[0], w[1], w[2]], true)
		tip = _top() + Vector3.DOWN * length
		_speed = Vector3.ZERO
		_now = Vector3.INF

func get_net_state() -> Array:
	return [run, snappedf(length, 0.01), load_path, load_at]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() >= _until:
		_adopt(state, false)

func _adopt(s: Array, now: bool) -> void:
	if s.size() != 4 or not s[0] is int or not (s[1] is float or s[1] is int) or not s[2] is String or not s[3] is Vector3 or not (s[3] as Vector3).is_finite() or not is_finite(float(s[1])):
		return
	run = clampi(s[0], -1, 1)
	var to := clampf(float(s[1]), LEAST, MOST + NEAR)
	length = to if now or absf(to - length) > 0.6 or run == 0 else lerpf(length, to, 0.25)
	_set_load(s[2], s[3])
