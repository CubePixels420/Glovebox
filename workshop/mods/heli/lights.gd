extends Node3D
# The helicopter's lights apart from the landing lamp, which is the car's headlight: the lamp in the cabin and the glow of the dash, the
# searchlight under the nose, the coloured ones at the tail and the beacon. Shared with the other players and saved.

const HOLD_AT := Vector3(0.029, 0, 0.078)      # from the gyro switch: the place behind it
const ACTION := &"heli_search"
const CLICK := "res://assets/items/cars/_shared/loff02.ogg"
const FAR := 60.0            # metres. From further off the small ones are only a dot
const OFF := 0
const FOLLOW := 1
const FIXED := 2
const NEAR := 0.075          # how close to a switch you have to look

var heli: Node3D
var cabin := false
var search := OFF
var who := 0                 # whose view it follows
var dir := Vector2(0.0, -0.45)       # to the left, and up
var _until := 0
var _claimed := 0.0
var _shown := Vector2(0.0, -0.45)
var _dome: OmniLight3D
var _dash: OmniLight3D
var _spot: SpotLight3D
var _can: Node3D
var _small: Array = []       # [light, dot, glass, colour, does it blink]
var _switches: Array = []    # [node, how it was, "cabin" or "search"]
var _glows := {}
var _lever: Node3D
var _lever_was := Transform3D()
var _pull := 0.0
var _blink := 0.0
var _far := 0.0
var _t := 0.0
static var _dot: Texture2D
static var _told := 0

# What you look at when you want to press a switch.
class Press extends Node3D:
	var lights: Node
	var what := "cabin"
	var vehicle: Node:
		get: return self
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, way: Vector3, most: float) -> float:
		return lights.call("aim", self, from, way, most)
	func can_interact(_by: Node) -> bool:
		return true
	func get_interact_text() -> String:
		if what == "gyro":
			return tr("Gyro off") if lights.heli.get("gyro") == true else tr("Gyro on")
		if what == "hold":
			return tr("Position hold off") if lights.heli.get("hover") == true else tr("Position hold on")
		if what == "brake":
			return tr("Let the brake go") if lights.heli.get("brake") == true else tr("Rotor brake")
		return tr("Cabin light") if what == "cabin" else tr("Searchlight")
	func use_press(_by: Node) -> void:
		lights.call("press", what)

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	InputSetup.add_action(ACTION, [InputSetup.key(KEY_K)])
	InputSetup.set_label(ACTION, "Searchlight (helicopter)")
	var up := _middle("Lamp_Dome", _middle("Ceiling_lamp", Vector3(0, 1.94, -0.42)))
	_dome = _omni("DomeLight", up + Vector3(0, -0.12, 0), Color(1.0, 0.80, 0.52), 0.9, 3.1)
	_dash = _omni("DashLight", _middle("Gauges", Vector3(-0.2, 1.2, -2.5)) + Vector3(0, 0.05, 0.22), Color(1.0, 0.66, 0.36), 0.22, 0.85)
	_switch("Lamp_Dome", "cabin", up)
	_switch("Switch_Cabin", "cabin", Vector3.INF)
	_switch("Switch_Search", "search", Vector3.INF)
	_switch("Lever_Brake", "brake", Vector3.INF)
	_switch("Switch_Gyro", "gyro", Vector3.INF)
	_hold_switch()
	_lever = _piece("Lever_Brake")
	_lever_was = _lever.transform if _lever else Transform3D()
	# The one on top doesn't reach far: without shadows it would shine through the roof.
	for q: Array in [["Lamp_Left", Color(1.0, 0.06, 0.03), 0.9, 2.2, false], ["Lamp_Right", Color(0.08, 1.0, 0.28), 0.9, 2.2, false], ["Lamp_Tail", Color(1.0, 0.97, 0.88), 0.8, 2.2, false], ["Lamp_Beacon", Color(1.0, 0.10, 0.05), 2.2, 1.6, true]]:
		var at := _middle(q[0], Vector3.INF)
		if not at.is_finite():
			continue
		var out := Vector3(signf(at.x) * 0.10 if absf(at.x) > 0.3 else 0.0, 0.25 if q[4] else 0.0, 0.10 if q[0] == "Lamp_Tail" else 0.0)
		var l := _omni(str(q[0]) + "Light", at + out, q[1], q[2], q[3])
		_small.append([l, _star(at + out * 0.35, q[1], 0.34 if q[4] else 0.22), q[0], q[1], q[4]])
	_make_search()
	_landing()

# One more switch on that panel, next to the gyro.
func _hold_switch() -> void:
	var g := _piece("Switch_Gyro")
	if g == null:
		return
	var s := g.duplicate() as Node3D
	s.name = "Switch_Hold"
	g.get_parent().add_child(s)
	s.transform = g.transform.translated_local(HOLD_AT)
	_switch("Switch_Hold", "hold", Vector3.INF)

# The game makes two headlights. Here it's one lamp, wherever its glass is.
func _landing() -> void:
	var at := _middle("Lamp_Front", Vector3.INF)
	var one := false
	for c in heli.get_children():
		if c is SpotLight3D and str(c.name).begins_with("HeadLamp"):
			if one:
				heli.remove_child(c)
				c.queue_free()
			elif at.is_finite():
				c.position = at + Vector3(0, 0, -0.06)
			one = true

func _omni(n: String, at: Vector3, c: Color, much: float, far: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = n
	l.light_color = c
	l.light_energy = much
	l.omni_range = far
	l.shadow_enabled = false
	l.visible = false
	add_child(l)
	l.position = at
	return l

# A dot of light that's still there when the lamp is too small to see.
func _star(at: Vector3, c: Color, size: float) -> MeshInstance3D:
	if _dot == null:
		var im := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				var d := Vector2(x - 15.5, y - 15.5).length() / 15.5
				im.set_pixel(x, y, Color(1, 1, 1, pow(clampf(1.0 - d, 0.0, 1.0), 2.6)))
		_dot = ImageTexture.create_from_image(im)
	var m := MeshInstance3D.new()
	m.name = "Dot"
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	m.mesh = q
	var s := StandardMaterial3D.new()
	s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	s.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	s.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	s.albedo_texture = _dot
	s.albedo_color = c
	m.material_override = s
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visibility_range_begin = 6.0
	m.visibility_range_end = 1500.0
	m.visible = false
	m.set_meta(&"tld_no_wear", true)
	add_child(m)
	m.position = at
	return m

func _piece(n: String) -> Node3D:
	var b := heli.get_node_or_null(^"Body")
	return b.find_child(n, true, false) as Node3D if b else null

func _in(n: Node) -> Transform3D:
	var t := Transform3D()
	while n and n != heli:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t

func _middle(n: String, or_else: Vector3) -> Vector3:
	var p := _piece(n)
	if p == null:
		return or_else
	return _in(p) * (p as MeshInstance3D).get_aabb().get_center() if p is MeshInstance3D and (p as MeshInstance3D).mesh else _in(p).origin

func _switch(n: String, what: String, at: Vector3) -> void:
	var p := _piece(n)
	if p == null and not at.is_finite():
		return
	var s := Press.new()
	s.name = "Press" + n
	s.lights = self
	s.what = what
	s.set_meta(&"attached_to", heli)         # or you couldn't reach it from a seat
	add_child(s)
	s.position = _middle(n, at)
	if p and n.begins_with("Switch_"):
		_switches.append([p, p.transform, what])

func _make_search() -> void:
	_can = _piece("Search")
	_spot = SpotLight3D.new()
	_spot.name = "SearchLight"
	_spot.light_color = Color(0.96, 0.97, 1.0)
	_spot.spot_range = 190.0
	_spot.spot_angle = 11.0
	_spot.spot_angle_attenuation = 0.7
	_spot.spot_attenuation = 0.4
	_spot.light_energy = 26.0
	_spot.shadow_enabled = false
	_spot.visible = false
	add_child(_spot)

# ---------- the switches ----------

func aim(s: Node3D, from: Vector3, way: Vector3, most: float) -> float:
	if not is_instance_valid(heli) or not heli.is_inside_tree():
		return INF
	var a := heli.global_transform.affine_inverse() * from
	# Only from inside, or reaching in.
	if absf(a.x) > 1.0 or a.y < 0.5 or a.y > 2.15 or a.z < -3.2 or a.z > 0.0:
		return INF
	# Of two next to each other, the one you look at more.
	var best: Node3D = null
	var off := NEAR
	for c in get_children():
		if c is Press:
			var to := (c as Node3D).global_position - from
			var d := (to - way * to.dot(way)).length()
			if d < off and to.dot(way) > 0.0:
				off = d
				best = c
	var along := (s.global_position - from).dot(way)
	return along if is_same(best, s) and along <= most + 0.15 and along < 1.5 else INF

func press(what: String) -> void:
	if what == "cabin":
		_claim()
		cabin = not cabin
	elif what == "gyro":
		_claim()
		heli.set("gyro", heli.get("gyro") != true)
		if heli.get("gyro") != true:
			heli.set("hover", false)
		_hint("Gyro on: it levels out by itself again." if heli.get("gyro") == true else "Gyro off! It stays how you tilt it. {vehicle_throttle} {vehicle_brake} tilt, {heli_roll_left} {heli_roll_right} roll, {vehicle_steer_left} {vehicle_steer_right} turn. It can roll over.")
	elif what == "hold":
		hold(heli.get("hover") != true)
	elif what == "brake":
		_claim()
		heli.set("brake", heli.get("brake") != true)
	else:
		next()
	_click()

func hold(on: bool) -> void:
	_claim()
	heli.set("hover", on)
	if on:
		heli.set("gyro", true)
	_hint("Position hold on: let go of the keys and it stays right there, also when you get up." if on else "Position hold off.")

# Off, then it goes where you look, then it stays there, then off again.
func next() -> void:
	_claim()
	if search == OFF:
		search = FOLLOW if _in_front() else FIXED
		who = _me()
		if _told < 3 and search == FOLLOW:
			_told += 1
			_hint("The searchlight goes where you look. {heli_search} again: it stays there. Once more: off.")
	elif search == FOLLOW and who == _me():
		search = FIXED
	else:
		search = OFF

func _hint(text: String) -> void:
	var c := heli.get("Controls") as GDScript
	var core := get_node_or_null(^"/root/Core")
	if c and core:
		core.call("toast", c.call("hint", tr(text)))

func _me() -> int:
	return multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1

# Only the two in front have the key.
func _in_front() -> bool:
	var all: Variant = heli.get("occupants")
	for i in 2:
		if all is Array and (all as Array).size() > i and is_instance_valid(all[i]) and all[i].is_in_group(&"player") and all[i].get("remote") != true:
			return true
	return false

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed(ACTION) and not e.is_echo() and is_instance_valid(heli) and _in_front() and Core.mouse_should_be_captured() and not Core.is_moving_blocked():
		next()
		_click()
		get_viewport().set_input_as_handled()

func _click() -> void:
	if not ResourceLoader.exists(CLICK):
		return
	var s := AudioStreamPlayer3D.new()
	s.stream = load(CLICK)
	s.unit_size = 2.0
	s.max_distance = 15.0
	add_child(s)
	s.position = Vector3(0, 1.9, -1.5)
	s.finished.connect(s.queue_free)
	s.play()

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

# ---------- every picture ----------

func _process(dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree():
		return
	var power: bool = heli.call("has_power")
	var awake: bool = power and (heli.get("engine_on") == true or heli.get("starter") == true or heli.get("starting") == true)
	var lamps: bool = power and heli.get("lights_on") == true
	_t -= dt
	if _t <= 0.0:
		_t = 0.2
		var cam := get_viewport().get_camera_3d()
		_far = cam.global_position.distance_to(heli.global_position) if cam else INF
		_show(_dome, cabin and power and _far < 90.0)
		_glow("Lamp_Dome", Color(1.0, 0.86, 0.62), 1.6, cabin and power)
		_show(_dash, (awake or lamps) and _far < 15.0)
		_glow("Lamp_Front", Color(1.0, 0.96, 0.85), 3.0, lamps)
		var gyro := _piece("Switch_Gyro") as MeshInstance3D
		var hold_ := _piece("Switch_Hold") as MeshInstance3D
		if gyro and hold_ and hold_.get_surface_override_material(0) != gyro.get_surface_override_material(0):
			hold_.set_surface_override_material(0, gyro.get_surface_override_material(0))      # as old as the others
		for s: Array in _switches:
			var on: bool = cabin if s[2] == "cabin" else heli.get("gyro") == true if s[2] == "gyro" else heli.get("hover") == true if s[2] == "hold" else search != OFF
			(s[0] as Node3D).transform = (s[1] as Transform3D) * Transform3D(Basis(Vector3.RIGHT, 0.45 if on else -0.45), Vector3.ZERO)
	var pull := move_toward(_pull, 1.0 if heli.get("brake") == true else 0.0, dt * 5.0)
	if _lever and pull != _pull:
		_pull = pull
		_lever.transform = _lever_was * Transform3D(Basis(Vector3.RIGHT, 0.85 * smoothstep(0.0, 1.0, _pull)), Vector3.ZERO)
		var p := get_node_or_null(^"PressLever_Brake") as Node3D
		if p:
			p.position = _middle("Lever_Brake", p.position)
	_blink = fmod(_blink + dt, 1.2)
	for q: Array in _small:
		var on: bool = awake and (_blink < 0.14 or _blink > 0.28 and _blink < 0.36) if q[4] else awake or lamps
		_show(q[0], on and _far < FAR)
		_show(q[1], on)
		_glow(q[2], q[3], 3.0, on)
	_search(dt, power)

func _show(n: Node3D, on: bool) -> void:
	if n.visible != on:
		n.visible = on

func _glow(n: String, c: Color, much: float, on: bool) -> void:
	if _glows.get(n, false) == on:
		return
	_glows[n] = on
	var m := _piece(n) as MeshInstance3D
	if m == null:
		return
	if not on:
		m.material_override = null
		return
	var g := StandardMaterial3D.new()
	g.albedo_color = c
	g.emission_enabled = true
	g.emission = c
	g.emission_energy_multiplier = much
	m.material_override = g

func _search(dt: float, power: bool) -> void:
	if search == FOLLOW and who == _me():
		if _in_front():
			_follow()
			_claimed -= dt
			if _claimed <= 0.0:
				_claimed = 0.4
				_claim()
		else:
			_claim()
			search = FIXED              # got out: it stays
	_shown.x = lerp_angle(_shown.x, dir.x, 1.0 - exp(-dt * 7.0))
	_shown.y = lerpf(_shown.y, dir.y, 1.0 - exp(-dt * 7.0))
	var turn := Basis(Vector3.UP, _shown.x) * Basis(Vector3.RIGHT, _shown.y)
	var at := Vector3(-0.34, 0.36, -2.45)
	if _can:
		_can.basis = turn
		at = _in(_can).origin
	_spot.transform = Transform3D(turn, at + turn * Vector3(0, 0, -0.10))
	var on := search != OFF and power
	_show(_spot, on and _far < 600.0)
	_glow("SearchGlass", Color(0.96, 0.98, 1.0), 6.0, on)
	# One lamp with shadows is enough. The landing lamp has them when it's on.
	var sh: bool = on and _far < 200.0 and heli.get("lights_on") != true and int(Settings.get_value("video/shadows", 2)) > 0
	if _spot.shadow_enabled != sh:
		_spot.shadow_enabled = sh

# From the lamp to what you look at, in the helicopter's directions.
func _follow() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var way := -cam.global_basis.z
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + way * 260.0, Layers.WORLD | Layers.VEHICLES)
	q.exclude = [(heli as CollisionObject3D).get_rid()]
	var hit := heli.get_world_3d().direct_space_state.intersect_ray(q)
	var to: Vector3 = hit.position if not hit.is_empty() else cam.global_position + way * 260.0
	var d := (heli.global_basis.orthonormalized().inverse() * (to - _spot.global_position)).normalized()
	dir = Vector2(atan2(-d.x, -d.z), clampf(asin(clampf(d.y, -1.0, 1.0)), -1.45, 0.12))

# ---------- for the save and for the others ----------

func save_data() -> Dictionary:
	var on: bool = heli.get("brake") == true
	return { cabin = cabin, search = FIXED if search != OFF else OFF, dir = dir, brake = on, gyro = heli.get("gyro") == true, hold = heli.get("hover") == true } if cabin or search != OFF or on or heli.get("hover") == true or heli.get("gyro") != true else {}

func load_data(d: Dictionary) -> void:
	_take(d.get("cabin", false), d.get("search", OFF), 0, d.get("dir", dir), d.get("brake", false), d.get("gyro", true), d.get("hold", false))

func get_net_state() -> Array:
	return [cabin, search, who, dir.snapped(Vector2.ONE * 0.005), heli.get("brake") == true, heli.get("gyro") == true, heli.get("hover") == true]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() >= 4 and Time.get_ticks_msec() >= _until:
		_take(state[0], state[1], state[2], state[3], state[4] if state.size() > 4 else false, state[5] if state.size() > 5 else true, state[6] if state.size() > 6 else false)

func _take(c: Variant, s: Variant, w: Variant, d: Variant, b: Variant, y: Variant, k: Variant = false) -> void:
	if k is bool:
		heli.set("hover", k)
	if y is bool:
		heli.set("gyro", y)
	if b is bool:
		heli.set("brake", b)
	if c is bool and s is int and w is int and d is Vector2 and (d as Vector2).is_finite():
		cabin = c
		search = clampi(s, OFF, FIXED)
		who = w
		dir = Vector2(wrapf(d.x, -PI, PI), clampf(d.y, -1.5, 0.2))
