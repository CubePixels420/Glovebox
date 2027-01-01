extends Node3D
# The workings of a minigun: it spins up, buzzes, flashes, throws out brass, and its bullets and tracers fly. It sits in the middle of the gun
# with -Z along the barrels. Whoever holds the gun, a mount (gun.gd) or a pair of hands (hand.gd), calls step() every picture.
# Who fires decides what's hit. In everybody else's game it only looks and sounds the same.

const DIR := "res://glovebox/mods/heli-army/"
const FIREARM := "res://assets/items/pickupable/firearm/geppityu/geppityu.tscn"      # for the game our bullets come from its machine pistol
const Values := preload("res://addons/tld_items/tld_gun_values.gd")
const ROUNDS := 2000
const SPIN_UP := 0.4         # seconds
const SPIN_DOWN := 1.4
const TURN := 24.0           # rad/s. Really it's twice that, but then it seems to stand still
const RATE := 33.0           # rounds a second, as fast as you hear them in gun_loop.ogg. That's what goes out of the box
const REAL := 20.0           # as many of them are real bullets
const TRACERS := 25.0        # and as many you see
const FAR := 420.0           # metres
const FAST := 330.0          # m/s, what you see of them
const MANY := 36

const METAL := { "p_gun": "res://assets/shared/materials/darkmetal1_used.tres", "p_metal": "res://assets/shared/surfaces/metal2_2_middle/metal2_2_middle.tres", "p_dark": "res://assets/shared/materials/darkmetal2_middle.tres" }

static var _model: Node3D
static var _files := {}
static var _flash_mesh: ArrayMesh
static var _mats := {}

var ammo := ROUNDS
var firing := false
var spin := 0.0
var spread := 0.0045
var shots := 0               # for tests: real bullets so far
var barrels: Node3D          # what turns
var skip: Array[RID] = []    # what its tracers fly through: the one who holds it and what it's on
var eye := Transform3D()     # in somebody's hands they go where he looks
var from_eye := false

var _flash: MeshInstance3D
var _light: OmniLight3D
var _brass: CPUParticles3D
var _loop: AudioStreamPlayer3D
var _motor: AudioStreamPlayer3D
var _echo: AudioStreamPlayer3D    # of the last shot, over the desert
var _streaks: MultiMeshInstance3D
var _dust: MultiMeshInstance3D
var _flying: Array = []      # [from, way, how far it goes, how far it is, does it hit something]
var _puffs: Array = []       # [where, how old, how big]
var _real := 0.0
var _seen := 0.0
var _gone := 0.0
var _body: RigidBody3D       # stands for the gun in the game's own shooting. It's never in the world
var _rng := RandomNumberGenerator.new()

# Read once, and every gun shares it.
static func model() -> Node3D:
	if _model == null and FileAccess.file_exists(DIR + "gun.glb"):
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "gun.glb"), "", st) == OK:
			_model = doc.generate_scene(st) as Node3D
			if _model:
				(load(DIR + "looks.gd") as GDScript).call("dress", _model, ["p_gun", "p_metal", "p_dark", "p_rubber", "p_brass", "p_white", "p_red"])
				for m: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
					m.mesh = _bumpy(m.mesh)
					m.set_meta(&"tld_no_wear", true)
					m.visibility_range_end = 260.0
					for s in m.mesh.get_surface_count():
						var mat := m.mesh.surface_get_material(s) as BaseMaterial3D
						if mat:
							mat.cull_mode = BaseMaterial3D.CULL_BACK
							# The metal it's made of is the game's own, the same as on its cars.
							var own: String = METAL.get(mat.resource_name, "")
							if own != "" and ResourceLoader.exists(own):
								m.mesh.surface_set_material(s, load(own))
	return _model

# The bumps in the pictures need to know which way the picture runs.
static func _bumpy(from: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in from.get_surface_count():
		var st := SurfaceTool.new()
		st.create_from(from, s)
		st.generate_tangents()
		st.commit(out)
		out.surface_set_material(s, from.surface_get_material(s))
	return out

static func sound(n: String, loop: bool) -> AudioStreamOggVorbis:
	if not _files.has(n):
		var p := DIR + n + ".ogg"
		var s: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(p)) if FileAccess.file_exists(p) else null
		if s:
			s.loop = loop
		_files[n] = s
	return _files[n]

static func piece(n: String) -> Node3D:
	var p := model().get_node_or_null(NodePath(n)) as Node3D if model() else null
	return p.duplicate() as Node3D if p else Node3D.new()

func _ready() -> void:
	_rng.randomize()
	add_to_group(&"origin_shift")
	_make_fire()
	_loop = _player(sound("gun_loop", true), 26.0)
	_motor = _player(null, 9.0)
	_echo = _player(sound("gun_echo", false), 26.0)
	_body = RigidBody3D.new()
	_body.freeze = true
	var k := Node3D.new()
	k.scene_file_path = FIREARM
	_body.add_child(k)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_body):
		_body.free()

func _player(s: AudioStream, size: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	p.unit_size = size
	p.max_distance = 1600.0
	p.attenuation_filter_cutoff_hz = 9000.0
	p.max_db = 3.0
	p.panning_strength = 0.8
	add_child(p)
	return p

static func _plain(n: String, c: Color, add: bool) -> StandardMaterial3D:
	if not _mats.has(n):
		var m := StandardMaterial3D.new()
		m.resource_name = n
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if add:
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = c
		m.vertex_color_use_as_albedo = true
		m.disable_receive_shadows = true
		_mats[n] = m
	return _mats[n]

# Two long tongues of fire across each other and a star from in front.
static func _flame() -> ArrayMesh:
	if _flash_mesh == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var hot := Color(1.0, 0.88, 0.55, 1.0)
		var out := Color(1.0, 0.38, 0.06, 0.0)
		for k in 3:
			var a := PI * k / 3.0
			var s := Vector3(cos(a), sin(a), 0) * 0.085
			for q: Array in [[Vector3.ZERO, hot], [s + Vector3(0, 0, -0.16), out], [Vector3(0, 0, -0.55), out], [Vector3.ZERO, hot], [Vector3(0, 0, -0.55), out], [-s + Vector3(0, 0, -0.16), out]]:
				st.set_color(q[1])
				st.add_vertex(q[0])
		for k in 6:
			var a := TAU * k / 6.0
			var tip := Vector3(cos(a), sin(a), 0) * (0.24 if k % 2 else 0.17)
			var side := Vector3(-sin(a), cos(a), 0) * 0.032
			for q: Array in [[Vector3.ZERO, hot], [tip * 0.35 + side, out], [tip, out], [Vector3.ZERO, hot], [tip, out], [tip * 0.35 - side, out]]:
				st.set_color(q[1])
				st.add_vertex((q[0] as Vector3) + Vector3(0, 0, -0.03))
		_flash_mesh = st.commit()
	return _flash_mesh

func _make_fire() -> void:
	var tip := Vector3(0, 0, -0.75)
	_flash = MeshInstance3D.new()
	_flash.mesh = _flame()
	_flash.material_override = _plain("flash", Color(1.6, 1.4, 1.2), true)
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.visible = false
	_flash.set_meta(&"tld_no_wear", true)
	add_child(_flash)
	_flash.position = tip
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.66, 0.30)
	_light.omni_range = 7.0
	_light.shadow_enabled = false
	_light.visible = false
	add_child(_light)
	_light.position = tip + Vector3(0, 0, -0.25)
	var shell := piece("Shell") as MeshInstance3D
	_brass = CPUParticles3D.new()
	_brass.mesh = shell.mesh if shell else null
	_brass.emitting = false
	_brass.amount = 16
	_brass.lifetime = 0.8
	_brass.local_coords = false
	_brass.direction = Vector3(0, -1, 0)
	_brass.spread = 14.0
	_brass.initial_velocity_min = 1.2
	_brass.initial_velocity_max = 2.4
	_brass.angle_max = 360.0
	_brass.angular_velocity_max = 700.0
	_brass.gravity = Vector3(0, -9.8, 0)
	_brass.visibility_range_end = 45.0
	_brass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_brass)
	_brass.position = Vector3(0, -0.14, 0.05)
	if shell:
		shell.free()
	var bar := BoxMesh.new()
	bar.size = Vector3.ONE
	_streaks = _many(bar, _plain("tracer", Color(1.5, 0.62, 0.22), true))
	var quad := QuadMesh.new()
	var dust := _plain("gun dust", Color(0.72, 0.60, 0.45), false)
	dust.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	dust.billboard_keep_scale = true
	if dust.albedo_texture == null:
		var im := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				im.set_pixel(x, y, Color(1, 1, 1, pow(clampf(1.0 - Vector2(x - 15.5, y - 15.5).length() / 15.5, 0.0, 1.0), 1.4)))
		dust.albedo_texture = ImageTexture.create_from_image(im)
	_dust = _many(quad, dust)

func _many(mesh: Mesh, mat: Material) -> MultiMeshInstance3D:
	var m := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = MANY
	mm.visible_instance_count = 0
	m.multimesh = mm
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.top_level = true           # they fly through the world, not along with the helicopter
	m.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	m.custom_aabb = AABB(Vector3.ONE * -700.0, Vector3.ONE * 1400.0)
	m.visible = false
	m.set_meta(&"tld_no_wear", true)
	add_child(m)
	return m

# ---------- every picture ----------

static func here(who: Node) -> bool:
	return who != null and who.is_in_group(&"player") and who.get("remote") != true

static func hands_of(who: Node) -> Node:
	for c in who.get_children():
		if c is Interactor:
			return c
	return null

# The one thing in the game that knows how to shoot at everything. It stands beside the player in the world.
static var _arm: Node
static func firearm(who: Node) -> Node:
	if is_instance_valid(_arm) and _arm.is_inside_tree() and is_same(_arm.get("player"), who):
		return _arm
	_arm = null
	var sc := who.get_tree().current_scene if who.is_inside_tree() else null
	for c: Node in who.get_children() + (sc.get_children() if sc else []):
		if c.has_method("_ray") and c.has_method("_hit_fx") and is_same(c.get("player"), who):
			_arm = c
	return _arm

# `spins`: the trigger is held. `fires`: and it may fire as soon as it's fast enough. `who`: the player of this game when he's the one.
func step(dt: float, spins: bool, fires: bool, who: Node3D) -> void:
	if who:
		firing = fires and spin >= 1.0 and ammo > 0
		if firing:
			_bullets(dt, who)
	else:
		firing = fires
	_turn(dt, spins or firing)
	_fire_looks(dt)
	_move_shots(dt)

func _turn(dt: float, on: bool) -> void:
	if on and spin <= 0.15 and not _motor.playing or on and spin < 0.9 and _motor.stream != sound("gun_up", false):
		_play_motor("gun_up")
	elif not on and spin >= 0.5 and _motor.stream != sound("gun_down", false):
		_play_motor("gun_down")
	spin = minf(spin + dt / SPIN_UP, 1.0) if on else maxf(spin - dt / SPIN_DOWN, 0.0)
	if not on and spin <= 0.0 and not _motor.playing:
		_motor.stream = null
	if is_instance_valid(barrels) and spin > 0.0:
		barrels.rotate_object_local(Vector3.BACK, -TURN * spin * dt)

func _play_motor(n: String) -> void:
	_motor.stream = sound(n, false)
	if _motor.stream:
		_motor.play()

func click() -> void:
	play("res://assets/shared/sounds/teker.ogg")

func play(path: String) -> void:
	if ResourceLoader.exists(path):
		_motor.stream = load(path)
		_motor.play()

func muzzle() -> Transform3D:
	return get_global_transform_interpolated().orthonormalized() if is_physics_interpolated_and_enabled() else global_transform.orthonormalized()

func _bullets(dt: float, who: Node3D) -> void:
	_gone += dt * RATE
	ammo = maxi(ammo - int(_gone), 0)
	_gone -= int(_gone)
	_real = minf(_real + dt * REAL, 2.0)       # a slow computer gets fewer, and isn't made slower by them
	if _real < 1.0:
		return
	var arm := firearm(who)
	if arm == null:
		return
	var m := eye if from_eye else muzzle()
	while _real >= 1.0:
		_real -= 1.0
		shots += 1
		var d := _spread(m.basis)
		arm.set("_knock", 1.0)
		arm.set("_fling", 9.0)
		arm.set("_prop_knock", 1.0)
		arm.set("_rock_by", 14.0)
		if arm.get("_thrown") is Dictionary:
			(arm.get("_thrown") as Dictionary).clear()
		arm.call("_ray", _body, m.origin if from_eye else m * Vector3(0, 0, -0.80), d, Values.energy(4), false)
		if arm.has_method("_throw_struck") and arm.get("_struck") is Array and not (arm.get("_struck") as Array).is_empty():
			arm.call("_throw_struck", d, 0.2)

func _spread(b: Basis) -> Vector3:
	return (b * Vector3(_rng.randfn(0.0, spread), _rng.randfn(0.0, spread), -1.0)).normalized()

func _fire_looks(dt: float) -> void:
	if firing != _loop.playing and _loop.stream:
		if firing:
			_loop.play(_rng.randf() * 3.5)
		else:
			_loop.stop()
			if _echo.stream:
				_echo.play()
	_brass.emitting = firing
	_flash.visible = firing
	_light.visible = firing
	if not firing:
		return
	_flash.rotation.z = _rng.randf() * TAU
	_flash.scale = Vector3(1, 1, 1) * _rng.randf_range(0.65, 1.35)
	_light.light_energy = _rng.randf_range(1.2, 3.2)
	_seen = minf(_seen + dt * TRACERS, 3.0)
	while _seen >= 1.0:
		_seen -= 1.0
		if _flying.size() >= MANY:
			break
		var m := muzzle()
		var from := m * Vector3(0, 0, -0.9)
		var d := _spread(m.basis)
		if from_eye:             # it's beside his eyes, and still goes where he looks
			d = ((eye.origin + _spread(eye.basis) * 80.0) - from).normalized()
		var q := PhysicsRayQueryParameters3D.create(from, from + d * FAR, Layers.WORLD | Layers.VEHICLES | Layers.CHARACTERS | Layers.PROPS)
		q.exclude = skip
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		var far := from.distance_to(hit.position) if not hit.is_empty() else FAR
		_flying.append([from, d, far, _rng.randf() * FAST * dt, not hit.is_empty()])

func _move_shots(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if _flying.is_empty() and _puffs.is_empty() or cam == null:
		if _streaks.visible:
			_streaks.visible = false
			_dust.visible = false
		return
	_streaks.visible = true
	_dust.visible = true
	_streaks.global_transform = Transform3D(Basis(), cam.global_position)        # so the box it's looked for in is always around you
	_dust.global_transform = _streaks.global_transform
	var left := []
	var n := 0
	for s: Array in _flying:
		s[3] += FAST * dt
		var tail: float = maxf(float(s[3]) - 9.0, 0.0)
		if tail >= float(s[2]):
			if s[4] and _puffs.size() < MANY:
				_puffs.append([(s[0] as Vector3) + (s[1] as Vector3) * (float(s[2]) - 0.1), 0.0, _rng.randf_range(0.7, 1.5)])
			continue
		left.append(s)
		var head: float = minf(s[3], s[2])
		var mid: Vector3 = (s[0] as Vector3) + (s[1] as Vector3) * (head + tail) * 0.5
		var wide := clampf(mid.distance_to(cam.global_position) * 0.0014, 0.018, 0.30)        # never thinner than a dot on the screen
		var d: Vector3 = s[1]
		var b := Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.98 else Vector3.RIGHT) * Basis.from_scale(Vector3(wide, wide, maxf(head - tail, 0.1)))
		_streaks.multimesh.set_instance_transform(n, Transform3D(b, mid - cam.global_position))
		_streaks.multimesh.set_instance_color(n, Color(1, 1, 1, 0.9 - 0.5 * head / FAR))
		n += 1
	_flying = left
	_streaks.multimesh.visible_instance_count = n
	var still := []
	n = 0
	for p: Array in _puffs:
		p[1] += dt
		if float(p[1]) > 0.7:
			continue
		still.append(p)
		var k: float = float(p[1]) / 0.7
		_dust.multimesh.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3.ONE * float(p[2]) * (0.35 + 1.1 * k)), (p[0] as Vector3) + Vector3.UP * (0.15 + 0.6 * k) - cam.global_position))
		_dust.multimesh.set_instance_color(n, Color(1, 1, 1, 0.55 * (1.0 - k)))
		n += 1
	_puffs = still
	_dust.multimesh.visible_instance_count = n

# The world is moved back to the middle now and then.
func on_origin_shift(offset: Vector3) -> void:
	for s: Array in _flying:
		s[0] -= offset
	for p: Array in _puffs:
		p[0] -= offset
