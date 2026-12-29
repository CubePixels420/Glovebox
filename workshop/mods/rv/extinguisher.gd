extends RigidBody3D
# A fire extinguisher that works. Hold it and press the left mouse button: a cloud of powder comes out, for about twenty seconds in all.
# It leaves foam on what it hits, cools down an engine that runs hot, kills hornets and blows light things away.

const DIR := "res://glovebox/mods/rv/"
const SCENE := DIR + "extinguisher.tscn"
const SOUND := "res://assets/items/pickupable/cleaning/paint_spray/spraysound.ogg"
const Charge := preload("charge.gd")
const Hook := preload("res://addons/tld_items/tld_attachable.gd")
const LASTS := 20.0          # seconds of spraying
const REACH := 4.5
const GROUP := &"glovebox_extinguisher"

static var _model: Node3D
static var _tried := false

var charge: Node             # how much is left, and whether it's spraying
var hook: Node               # hangs it on the holder in the RV
var _cloud: CPUParticles3D
var _jet: CPUParticles3D
var _noise: AudioStreamPlayer3D
var _foam_t := 0.0
var _hit := {}

static func model() -> Node3D:
	if not _tried:
		_tried = true
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "extinguisher.glb"), "", st) == OK:
			_model = doc.generate_scene(st) as Node3D
	return _model

func _init() -> void:
	name = "FireExtinguisher"
	mass = 3.4
	charge = Charge.new()
	charge.name = "Charge"
	add_child(charge)
	hook = Hook.new()
	hook.name = "Hook"       # not the usual name, or the left mouse button would stick it to walls
	hook.set("rigid", true)
	add_child(hook)
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.72, 0.86)
	c.depth = 0.62
	c.use_rotation = true
	c.rotation_degrees = Vector3(0, -90, 0)
	add_child(c)
	for s: Array in [[0.054, 0.275, 0.1375], [0.02, 0.07, 0.31]]:
		var cs := CollisionShape3D.new()
		var y := CylinderShape3D.new()
		y.radius = s[0]
		y.height = s[1]
		cs.shape = y
		cs.position = Vector3(0, s[2], 0)
		add_child(cs)

func _ready() -> void:
	add_to_group(GROUP)
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.13, 0)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.7
	pm.bounce = 0.1
	physics_material_override = pm
	angular_damp = 1.2
	if not has_node(^"Model") and model():
		var m := _model.duplicate() as Node3D
		m.name = "Model"
		add_child(m)
		for v: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
			v.visibility_range_end = 60.0
			v.set_meta(&"tld_no_wear", true)
	set_physics_process(true)

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: fire extinguisher"

func nozzle() -> Vector3:
	return to_global(Vector3(-0.0655, 0.11, 0.0))

func _smoke(n: int, life: float, size: Vector2, speed: Vector2, spread: float, alpha: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.top_level = true
	p.amount = n
	p.lifetime = life
	p.local_coords = false
	p.emitting = false
	p.spread = spread
	p.direction = Vector3.FORWARD
	p.initial_velocity_min = speed.x
	p.initial_velocity_max = speed.y
	p.damping_min = speed.x * 0.9
	p.damping_max = speed.x * 1.3
	p.gravity = Vector3(0, -0.25, 0)
	p.angle_max = 360.0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var grow := Curve.new()
	grow.max_value = size.y
	grow.add_point(Vector2(0.0, size.x))
	grow.add_point(Vector2(1.0, size.y))
	p.scale_amount_curve = grow
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, alpha))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.5, Color(1, 1, 1, alpha * 0.7))
	p.color_ramp = g
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.95, 0.94, 0.90)
	m.roughness = 1.0
	var t := GradientTexture2D.new()
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 64
	t.gradient = Gradient.new()
	t.gradient.set_color(0, Color(1, 1, 1, 0.9))
	t.gradient.set_color(1, Color(1, 1, 1, 0.0))
	m.albedo_texture = t
	q.material = m
	p.mesh = q
	add_child(p)
	return p

# What everybody sees and hears.
func _fx(on: bool, dir: Vector3) -> void:
	if on and _jet == null:
		_jet = _smoke(70, 0.45, Vector2(0.03, 0.34), Vector2(7.0, 9.0), 4.0, 0.75)
		_cloud = _smoke(90, 2.4, Vector2(0.10, 1.15), Vector2(2.4, 4.2), 11.0, 0.30)
		_noise = AudioStreamPlayer3D.new()
		if ResourceLoader.exists(SOUND):
			_noise.stream = load(SOUND)
			if _noise.stream is AudioStreamOggVorbis:
				(_noise.stream as AudioStreamOggVorbis).loop = true
		_noise.pitch_scale = 0.62
		_noise.unit_size = 6.0
		add_child(_noise)
	if _jet == null:
		return
	if on:
		var at := nozzle()
		var b := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT)
		for p: CPUParticles3D in [_jet, _cloud]:
			p.global_transform = Transform3D(b, at)
	if _jet.emitting != on:
		_jet.emitting = on
		_cloud.emitting = on
		if on:
			_noise.play()
		else:
			_noise.stop()

# The player on this machine who holds it.
func _holder() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") == true:
			continue
		var it := p.get_node_or_null(^"Interactor")
		if it and is_same(it.get("held"), self):
			return p as Node3D
	return null

func _physics_process(dt: float) -> void:
	var who := _holder()
	if who == null:
		if charge.mine:
			charge.mine = false
			charge.set_spray(false, Vector3.FORWARD)
		_fx(charge.on and Time.get_ticks_msec() < charge.fresh, charge.dir)
		return
	charge.mine = true
	var scene := get_tree().current_scene
	var hands := scene.get_node_or_null(^"Hands") if scene else null
	var on: bool = hands != null and hands.get("lmb") == true and charge.left > 0.0
	var ray: Array = who.call("aim_ray")
	var from: Vector3 = ray[0]
	var look := (ray[1] as Vector3).normalized()
	var dir := nozzle().direction_to(from + look * REACH)
	charge.set_spray(on, dir)
	_fx(on, dir)
	if not on:
		return
	charge.left = maxf(charge.left - dt / LASTS, 0.0)
	if charge.left <= 0.0:
		get_node(^"/root/Core").call("toast", "The fire extinguisher is empty.")
	_work(from, look, dir, dt)

func _work(from: Vector3, look: Vector3, dir: Vector3, dt: float) -> void:
	var out: Array[RID] = [get_rid()]
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p is CollisionObject3D and p.get("remote") != true:
			out.append((p as CollisionObject3D).get_rid())
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + look * REACH, Layers.WORLD | Layers.VEHICLES | Layers.PROPS, out))
	_foam_t -= dt
	if not hit.is_empty():
		var on := hit.collider as Node
		if _foam_t <= 0.0 and on is Node3D:
			_foam_t = 0.28
			var clean := get_tree().current_scene.get_node_or_null(^"Cleaning")
			if clean and clean.has_method("_foam"):
				(clean.call("_foam") as Node).call("spray", on, hit.position, (hit.normal as Vector3).normalized(), true)
		if on is RigidBody3D and (on as RigidBody3D).mass < 25.0 and not (on as RigidBody3D).freeze:
			(on as RigidBody3D).apply_impulse(dir * 9.0 * dt, (hit.position as Vector3) - (on as Node3D).global_position)
	# An engine that boils: it takes the heat out.
	for car: Node in _cars_near(hit):
		var m: Variant = (car.get("works") as Object).get("engine_mount") if is_instance_valid(car.get("works")) else null
		if not is_instance_valid(m) or not "engine_temp" in car:
			continue
		var at: Vector3 = (m as Node3D).global_position
		var along := (at - from).dot(look)
		if along > 0.0 and along < REACH and at.distance_to(from + look * along) < 0.7:
			car.set("engine_temp", maxf(float(car.get("engine_temp")) - 9.0 * dt, 25.0))
	# Hornets.
	var now := Time.get_ticks_msec()
	for w: Node in get_tree().get_nodes_in_group(&"tld_wasp"):
		if not w is Node3D or not w.has_method("hurt") or float(w.get("health")) <= 0.0 or now < int(_hit.get(w.get_instance_id(), 0)):
			continue
		var to := (w as Node3D).global_position - from
		var far := to.dot(look)
		if far > 0.0 and far < REACH and to.distance_to(look * far) < 0.2 + far * 0.16:
			_hit[w.get_instance_id()] = now + 500
			w.call("hurt", 1.0, dir * 0.9)

func _cars_near(hit: Dictionary) -> Array:
	return [hit.collider] if not hit.is_empty() and hit.collider is Vehicle else []

# Onto the holder.
func hang(on: Node3D, at: Vector3) -> void:
	global_transform = Transform3D(on.global_basis.orthonormalized(), at)
	hook.call("attach_to", on, at, Vector3.ZERO)

func hanging() -> bool:
	return hook.get("attached") == true
