extends Node3D
# What's left when it came down from high up: a blast, then a black wreck without a rotor that smokes for a while. The blast is the one
# of the Explosives mod. Without that mod there's a smaller one made in here.

const BOOMS := ^"/root/Glovebox/explosives"
const GAME_BOOM := "res://assets/shared/sounds/explosiob.ogg"
const FIRE := 22.0           # seconds
const SMOKE := 110.0
var middle := Vector3(0, 0.95, -0.9)
var gone := ["Rotor", "TailRotor", "Frdoor", "Rldoor"]
var others := [[0.09, Vector3(0, 1.0, -2.4)], [0.17, Vector3(0, 2.2, 1.4)], [0.34, Vector3(1.4, 0.8, -0.6)], [0.62, Vector3(-0.8, 1.6, 0.6)]]
var why := "a helicopter crash"

static var _coal: StandardMaterial3D
static var _soft: Texture2D
static var _puffs := {}

var heli: Node3D
var left := 0.0              # how long it still smokes
var _black := false
var _again := 0.0
var _fire: CPUParticles3D
var _smoke: CPUParticles3D
var _glow: OmniLight3D

# Whoever moves it decides, once. The others hear about the blast from the Explosives mod and see the wreck in its state.
func explode() -> void:
	left = SMOKE
	var at := heli.to_global(middle)
	var booms := get_node_or_null(BOOMS)
	if booms and booms.has_method("blast"):
		booms.call("blast", 1, at, null)
		_more(booms)
	else:
		_own_blast()
	_fireball()
	blacken()

# The tank, the engine and what's left in the nose go one after the other.
func _more(booms: Node) -> void:
	for q: Array in others:
		get_tree().create_timer(q[0]).timeout.connect(func() -> void:
			if is_instance_valid(heli) and heli.is_inside_tree() and is_instance_valid(booms):
				booms.call("blast", 1, heli.to_global(q[1]), null))

# A ball of fire that rolls up, as wide as a house, and the light of it far around.
func _fireball() -> void:
	var sc := heli.get_tree().current_scene as Node3D
	if sc == null:
		return
	var at := heli.to_global(middle)
	for glow: bool in [false, true]:
		var p := _cloud(glow)
		p.get_parent().remove_child(p)
		sc.add_child(p)
		p.global_position = at
		p.one_shot = true
		p.explosiveness = 0.86
		p.amount = 46 if glow else 60
		p.lifetime = 2.0 if glow else 9.0
		p.emission_box_extents = Vector3(1.8, 1.0, 2.4)
		p.spread = 180.0
		p.initial_velocity_min = 5.0 if glow else 3.0
		p.initial_velocity_max = 15.0 if glow else 11.0
		p.damping_min = 5.0
		p.damping_max = 8.0
		p.gravity = Vector3(0.2, 7.0 if glow else 3.2, 0.1)
		p.scale_amount_min = 2.4 if glow else 3.0
		p.scale_amount_max = 4.6 if glow else 5.5
		if glow:                             # it swells while it burns, and only then goes out
			var c := Curve.new()
			c.max_value = 4.0
			c.add_point(Vector2(0.0, 0.7))
			c.add_point(Vector2(0.35, 2.4))
			c.add_point(Vector2(1.0, 1.9))
			p.scale_amount_curve = c
			var g := Gradient.new()
			g.offsets = PackedFloat32Array([0.0, 0.08, 0.45, 1.0])
			g.colors = PackedColorArray([Color(1.0, 0.8, 0.45, 0.0), Color(1.0, 0.62, 0.2, 0.42), Color(0.95, 0.30, 0.05, 0.34), Color(0.35, 0.05, 0.0, 0.0)])
			p.color_ramp = g
		p.visibility_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 90, 80))
		p.visibility_range_end = 2500.0
		p.emitting = true
		get_tree().create_timer(12.0).timeout.connect(p.queue_free)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.62, 0.28)
	l.light_energy = 22.0
	l.omni_range = 85.0
	sc.add_child(l)
	l.global_position = at + Vector3.UP * 6.0
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 6.0, 0.5)
	tw.tween_property(l, "light_energy", 0.0, 1.6)
	tw.tween_callback(l.queue_free)

func seen(burnt: bool, smokes: bool) -> void:
	if burnt and not _black:
		left = SMOKE if smokes else 0.0
		if smokes and not (get_node_or_null(BOOMS) and get_node(BOOMS).has_method("blast")):
			_own_blast()
		if smokes:
			_fireball()
		blacken()

func blacken() -> void:
	_black = true
	_again = 4.0
	_paint()

func _paint() -> void:
	if _coal == null:
		_coal = StandardMaterial3D.new()
		_coal.resource_name = "burnt"
		var n := FastNoiseLite.new()
		n.seed = 7
		n.frequency = 0.018
		n.fractal_octaves = 6
		n.fractal_gain = 0.68
		var im := n.get_seamless_image(256, 256)
		var o := Image.create(256, 256, false, Image.FORMAT_RGB8)
		for y in 256:
			for x in 256:
				var v := im.get_pixel(x, y).r
				o.set_pixel(x, y, Color(0.105, 0.088, 0.080).lerp(Color(0.215, 0.135, 0.095), smoothstep(0.36, 0.86, v)).lerp(Color(0.30, 0.27, 0.25), smoothstep(0.80, 0.98, v)))
		o.generate_mipmaps()
		_coal.albedo_texture = ImageTexture.create_from_image(o)
		_coal.uv1_triplanar = true
		_coal.uv1_scale = Vector3.ONE * 0.55
		_coal.roughness = 1.0
		_coal.metallic_specular = 0.0        # soot doesn't shine. With the blue sky on it and the yellow sun it was green
		_coal.emission_enabled = false
		_coal.cull_mode = BaseMaterial3D.CULL_DISABLED
	for n: String in gone:
		var p := heli.get_node_or_null(NodePath(n)) as Node3D
		if p:
			p.visible = false
	for m: MeshInstance3D in heli.find_children("*", "MeshInstance3D", true, false):
		if is_ancestor_of(m) or m.material_override is ShaderMaterial or _not_ours(m):
			continue
		if str(m.name).begins_with("Window_") or m.has_meta(&"glass_overlay") or str(m.name) == "Dot":
			m.visible = false
		elif m.material_override != _coal:
			m.material_override = _coal

# People and things that are in it stay as they are. The rotor is out of sight, and blades.gd still turns it.
func _not_ours(n: Node) -> bool:
	while n and n != heli:
		if n is PhysicsBody3D or n.is_in_group(&"player") or str(n.name) in gone:
			return true
		n = n.get_parent()
	return false

func _process(dt: float) -> void:
	if not _black or not is_instance_valid(heli):
		return
	if _again > 0.0:
		_again -= dt
		if _again <= 0.0 or fmod(_again, 0.5) < dt:
			_paint()              # what the game or another mod changed meanwhile
	if left <= 0.0:
		if _smoke:
			_smoke.emitting = false
			_fire.emitting = false
			_glow.visible = false
		return
	left -= dt
	if _smoke == null:
		_fire = _cloud(true)
		_smoke = _cloud(false)
		_glow = OmniLight3D.new()
		_glow.light_color = Color(1.0, 0.55, 0.2)
		_glow.omni_range = 9.0
		add_child(_glow)
		_glow.position = Vector3(0, 1.8, -0.6)
	var burns := left > SMOKE - FIRE
	_fire.emitting = burns
	_smoke.emitting = left > 3.0
	_glow.visible = burns
	if burns:
		_glow.light_energy = 1.7 + 0.5 * sin(left * 21.0) + 0.4 * sin(left * 37.0)

static func _puff(glow: bool) -> Mesh:
	if _soft == null:
		# Drawn here and now: a gradient texture is only there a few pictures later, and until then it would be squares.
		var im := Image.create(64, 64, true, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var d := clampf(1.0 - Vector2(x - 31.5, y - 31.5).length() / 31.0, 0.0, 1.0)
				im.set_pixel(x, y, Color(1, 1, 1, 0.9 * d * d * (3.0 - 2.0 * d)))
		im.generate_mipmaps()
		_soft = ImageTexture.create_from_image(im)
	if not _puffs.has(glow):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = _soft
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
		if glow:
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		var q := QuadMesh.new()
		q.material = m
		_puffs[glow] = q
	return _puffs[glow]

func _cloud(glow: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _puff(glow)
	p.amount = 26 if glow else 44
	p.lifetime = 0.8 if glow else 6.5
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.7, 0.4, 1.7)
	p.direction = Vector3.UP
	p.spread = 14.0
	p.gravity = Vector3(0.35, 0.5, 0.12) if not glow else Vector3(0, 2.0, 0)
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.4
	p.scale_amount_min = 0.7 if glow else 1.0
	p.scale_amount_max = 1.4 if glow else 1.9
	var c := Curve.new()
	c.max_value = 4.0
	c.add_point(Vector2(0, 0.6))
	c.add_point(Vector2(1, 0.2 if glow else 3.2))
	p.scale_amount_curve = c
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	g.colors = PackedColorArray([Color(1.0, 0.75, 0.35, 0.0), Color(1.0, 0.45, 0.1, 0.8), Color(0.5, 0.08, 0.0, 0.0)] if glow else [Color(0.03, 0.03, 0.03, 0.0), Color(0.05, 0.047, 0.045, 0.75), Color(0.2, 0.19, 0.18, 0.0)])
	p.color_ramp = g
	p.lifetime_randomness = 0.3
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_range_end = 900.0
	p.visibility_aabb = AABB(Vector3(-15, -5, -15), Vector3(30, 40, 30))
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(p)
	p.position = Vector3(0, 1.3, -0.5)
	return p

# Without the Explosives mod: a flash, the game's bang, and it hurts whoever is close.
func _own_blast() -> void:
	var sc := heli.get_tree().current_scene as Node3D
	if sc == null:
		return
	var at := heli.to_global(middle)
	if ResourceLoader.exists(GAME_BOOM):
		var a := AudioStreamPlayer3D.new()
		a.stream = load(GAME_BOOM)
		a.unit_size = 30.0
		a.max_distance = 1200.0
		sc.add_child(a)
		a.global_position = at
		a.finished.connect(a.queue_free)
		a.play()
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.7, 0.4)
	l.light_energy = 9.0
	l.omni_range = 26.0
	sc.add_child(l)
	l.global_position = at + Vector3.UP
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.6)
	tw.tween_callback(l.queue_free)
	var needs := sc.get_node_or_null(^"Needs")
	for p: Node in heli.get_tree().get_nodes_in_group(&"player"):
		if p is Node3D and p.get("remote") != true and needs and needs.has_method("hurt"):
			var d := (p as Node3D).global_position.distance_to(at)
			var much := 150.0 * pow(clampf(1.0 - d / 11.0, 0.0, 1.0), 1.3)
			if much > 1.0:
				needs.call("hurt", much, why)
