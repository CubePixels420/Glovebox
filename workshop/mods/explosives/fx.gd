extends RefCounted
# What an explosion looks and sounds like.

const DIR := "res://glovebox/mods/explosives/"
const Sparks := preload("res://addons/tld_items/tld_sparks.gd")
const GAME_BOOM := "res://assets/shared/sounds/explosiob.ogg"
const SOUND := 343.0
const MARKS := 12
static var _pics := {}
static var _snds := {}
static var _mats := {}
static var _marks := []
static var _flame: Mesh

static func pic(n: String) -> Texture2D:
	if not _pics.has(n):
		var i := Image.new()
		_pics[n] = null
		if i.load_png_from_buffer(FileAccess.get_file_as_bytes(DIR + n)) == OK:
			i.generate_mipmaps()
			_pics[n] = ImageTexture.create_from_image(i)
	return _pics[n]

static func snd(n: String) -> AudioStream:
	if not _snds.has(n):
		_snds[n] = AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(DIR + n)) if FileAccess.file_exists(DIR + n) else null
	return _snds[n]

static func speaker(n: Variant, near: float, far: float) -> AudioStreamPlayer3D:
	var s: AudioStream = n if n is AudioStream else snd(str(n))
	if s == null:
		return null
	var a := AudioStreamPlayer3D.new()
	a.stream = s
	a.unit_size = near
	a.max_distance = far
	a.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	return a

static func play(by: Node, n: Variant, at: Vector3, near: float, db: float, pitch := 1.0, after := 0.0, far := 0.0) -> void:
	var sc := by.get_tree().current_scene if by.is_inside_tree() else null
	var a := speaker(n, near, far if far > 0.0 else near * 12.0)
	if sc == null or a == null:
		return
	a.volume_db = db
	a.pitch_scale = pitch
	a.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	sc.add_child(a)
	a.global_position = at
	a.finished.connect(a.queue_free)
	if after > 0.02:
		a.get_tree().create_timer(after).timeout.connect(a.play)
	else:
		a.play()

# Smoke doesn't glow, so at night there's hardly any of it to see.
static func _day(sc: Node) -> float:
	var d := sc.get_node_or_null(^"DayNight")
	return 0.16 if d and d.has_method("is_night") and bool(d.call("is_night")) else 1.0

static func _puff(glow: bool) -> Mesh:
	if not _mats.has(glow):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = pic("puff.png")
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
		m.particles_anim_h_frames = 2
		m.particles_anim_v_frames = 2
		m.proximity_fade_enabled = true
		m.proximity_fade_distance = 0.4
		if glow:
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.render_priority = 2        # the fire shines through its own smoke
			m.albedo_color = Color(1.7, 1.7, 1.7)
		var q := QuadMesh.new()
		q.material = m
		_mats[glow] = q
	return _mats[glow]

static func _ramp(a: Array) -> Gradient:
	var g := Gradient.new()
	var o := PackedFloat32Array()
	var c := PackedColorArray()
	for e: Array in a:
		o.append(e[0])
		c.append(e[1])
	g.offsets = o
	g.colors = c
	return g

static func _curve(a: Array) -> Curve:
	var c := Curve.new()
	for e: Array in a:
		c.add_point(Vector2(e[0], e[1]))
	return c

static func cloud(glow: bool, n: int, life: float, v: Vector2, damp: float, size: Vector2, ramp: Array, grow: Array) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _puff(glow)
	p.amount = n
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.96
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.35
	p.direction = Vector3.UP
	p.spread = 180.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = v.x
	p.initial_velocity_max = v.y
	p.damping_min = damp * 0.8
	p.damping_max = damp * 1.2
	p.scale_amount_min = size.x
	p.scale_amount_max = size.y
	p.scale_amount_curve = _curve(grow)
	p.color_ramp = _ramp(ramp)
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.angular_velocity_min = -25.0
	p.angular_velocity_max = 25.0
	p.anim_offset_min = 0.0
	p.anim_offset_max = 1.0
	p.lifetime_randomness = 0.35
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3.ONE * -22.0, Vector3.ONE * 44.0)
	return p

static func _go(sc: Node3D, p: CPUParticles3D, at: Vector3) -> void:
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF     # else it comes gliding in from the middle of the world
	sc.add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)

static func _bits(k: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	if not _mats.has("bit"):
		var b := PrismMesh.new()
		b.size = Vector3(0.05, 0.035, 0.03)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.075, 0.06, 0.045)
		m.roughness = 1.0
		b.material = m
		_mats["bit"] = b
	p.mesh = _mats["bit"]
	p.amount = int(34 * k)
	p.lifetime = 1.9
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 75.0
	p.initial_velocity_min = 5.0 * k
	p.initial_velocity_max = 17.0 * k
	p.gravity = Vector3(0, -9.8, 0)
	p.particle_flag_rotate_y = true
	p.angle_max = 360.0
	p.angular_velocity_min = -500.0
	p.angular_velocity_max = 500.0
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.7
	p.scale_amount_curve = _curve([[0.0, 1.0], [0.8, 1.0], [1.0, 0.0]])
	return p

static func boom(sc: Node3D, at: Vector3, kind: int, ear: Vector3) -> void:
	var k := 1.25 if kind == 1 else 1.0
	var day := _day(sc)
	var far := ear.distance_to(at)
	_sound(sc, at, far, k, ear)
	if far > 700.0:
		return
	var hit := sc.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.4, at + Vector3.DOWN * 2.2, Layers.WORLD))
	var ground: bool = not hit.is_empty()
	# the flash
	_go(sc, cloud(true, 3, 0.10, Vector2.ZERO, 0.0, Vector2(2.4, 3.4) * k, [[0.0, Color(1.0, 0.93, 0.75, 1.0)], [1.0, Color(1.0, 0.7, 0.3, 0.0)]], [[0.0, 0.6], [1.0, 1.0]]), at)
	# the fire
	_go(sc, cloud(true, 26, 0.75, Vector2(2.0, 10.0) * k, 12.0, Vector2(2.0, 3.8) * k,
			[[0.0, Color(1.0, 0.86, 0.50, 1.0)], [0.25, Color(1.0, 0.50, 0.12, 0.95)], [0.6, Color(0.72, 0.17, 0.02, 0.6)], [1.0, Color(0.15, 0.03, 0.0, 0.0)]], [[0.0, 0.35], [0.35, 1.0], [1.0, 1.15]]), at + Vector3.UP * 0.2)
	# black in it, and what's left of it
	var s := cloud(false, 30, 4.8, Vector2(0.8, 5.2) * k, 4.2, Vector2(2.4, 4.4) * k,
			[[0.0, Color(0.05, 0.035, 0.025, 0.0)], [0.04, Color(0.06, 0.045, 0.035, 0.15)], [0.13, Color(0.07, 0.055, 0.045, 0.9)], [0.35, Color(0.16 * day, 0.145 * day, 0.13 * day, 0.75)], [1.0, Color(0.36 * day, 0.33 * day, 0.29 * day, 0.0)]], [[0.0, 0.35], [0.2, 0.8], [1.0, 1.7]])
	s.gravity = Vector3(0.25, 0.75, 0.1)
	_go(sc, s, at + Vector3.UP * 0.3)
	if ground:
		var d := cloud(false, 40, 2.8, Vector2(4.0, 11.0) * k, 8.5, Vector2(1.8, 3.4) * k,
				[[0.0, Color(0.55 * day, 0.43 * day, 0.29 * day, 0.0)], [0.06, Color(0.55 * day, 0.43 * day, 0.29 * day, 0.62)], [1.0, Color(0.66 * day, 0.55 * day, 0.40 * day, 0.0)]], [[0.0, 0.3], [0.3, 0.9], [1.0, 1.6]])
		d.direction = Vector3.RIGHT
		d.flatness = 0.93
		d.gravity = Vector3(0, 0.25, 0)
		_go(sc, d, (hit.position as Vector3) + Vector3.UP * 0.35)
		_mark(sc, hit, k)
	_go(sc, _bits(k), at + Vector3.UP * 0.1)
	Sparks.burst(sc, at + Vector3.UP * 0.1, Vector3.UP, 2.2)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.72, 0.40)
	l.light_energy = 7.0 * k
	l.omni_range = 20.0 * k
	l.shadow_enabled = far < 60.0
	l.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	sc.add_child(l)
	l.global_position = at + Vector3.UP * 0.8
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 2.0, 0.09)
	tw.tween_property(l, "light_energy", 0.0, 0.5)
	tw.tween_callback(l.queue_free)

static func _mark(sc: Node3D, hit: Dictionary, k: float) -> void:
	if hit.collider is RigidBody3D or pic("scorch.png") == null:
		return
	_marks = _marks.filter(func(m: Variant) -> bool: return is_instance_valid(m))
	while _marks.size() >= MARKS:
		(_marks.pop_front() as Node).queue_free()
	var d := Decal.new()
	d.texture_albedo = pic("scorch.png")
	d.size = Vector3(4.6 * k, 1.0, 4.6 * k)
	d.upper_fade = 0.6
	d.lower_fade = 0.6
	d.distance_fade_enabled = true
	d.distance_fade_begin = 90.0
	d.distance_fade_length = 25.0
	d.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	sc.add_child(d)
	var n: Vector3 = hit.normal
	var x := n.cross(Vector3.FORWARD if absf(n.z) < 0.9 else Vector3.RIGHT).normalized()
	d.global_transform = Transform3D(Basis(x, n, x.cross(n)) * Basis(Vector3.UP, randf() * TAU), hit.position)
	_marks.append(d)
	var tw := d.create_tween()
	tw.tween_interval(150.0)
	tw.tween_property(d, "albedo_mix", 0.0, 20.0)
	tw.tween_callback(d.queue_free)

static func _sound(sc: Node3D, at: Vector3, far: float, k: float, ear: Vector3) -> void:
	var late := clampf((far - 8.0) / SOUND, 0.0, 5.0)
	var pitch := randf_range(0.94, 1.06) / (1.0 + (k - 1.0) * 0.35)
	if far < 170.0:
		play(sc, "boom.ogg", at, 26.0, 5.0, pitch, late, 900.0)
		if ResourceLoader.exists(GAME_BOOM):
			play(sc, load(GAME_BOOM), at, 20.0, -2.0, pitch, late, 700.0)
	play(sc, "boom_far.ogg", at, 90.0, 0.0, pitch, late, 2500.0)
	if far < 9.0 * k:
		var wall := sc.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.2, ear, Layers.WORLD))
		if wall.is_empty():
			_deaf(sc, clampf(1.15 - far / (9.0 * k), 0.15, 1.0))

# Too close: for a few seconds everything is muffled and your ears ring.
static var _dull: AudioEffectLowPassFilter
static func _deaf(sc: Node, k: float) -> void:
	var r := AudioStreamPlayer.new()
	r.stream = snd("ring.ogg")
	if r.stream == null:
		r.free()
		return
	r.volume_db = lerpf(-30.0, -15.0, k)
	r.bus = &"Master"
	sc.add_child(r)
	r.finished.connect(r.queue_free)
	r.play()
	var bus := AudioServer.get_bus_index(&"Effects")
	if bus < 0 or _dull != null:
		return
	_dull = AudioEffectLowPassFilter.new()
	_dull.cutoff_hz = lerpf(2500.0, 420.0, k)
	AudioServer.add_bus_effect(bus, _dull)
	var tw := sc.get_tree().create_tween()
	tw.tween_interval(0.8 * k)
	tw.tween_property(_dull, "cutoff_hz", 18000.0, 1.0 + 2.6 * k).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_EXPO)
	tw.finished.connect(func() -> void:
		for i in range(AudioServer.get_bus_effect_count(bus) - 1, -1, -1):
			if is_same(AudioServer.get_bus_effect(bus, i), _dull):
				AudioServer.remove_bus_effect(bus, i)
		_dull = null)

# ---------- the rocket ----------

static func flame() -> Mesh:
	if _flame == null:
		var c := CylinderMesh.new()
		c.top_radius = 0.004
		c.bottom_radius = 0.026
		c.height = 0.34
		c.radial_segments = 8
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(2.6, 1.7, 0.7)
		c.material = m
		var st := SurfaceTool.new()
		st.append_from(c, 0, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, 0.10)))
		st.set_material(m)
		_flame = st.commit()
	return _flame

static func trail() -> CPUParticles3D:
	var p := cloud(false, 90, 1.7, Vector2(0.2, 1.1), 0.8, Vector2(0.45, 0.9),
			[[0.0, Color(1.0, 0.75, 0.4, 0.9)], [0.04, Color(0.75, 0.70, 0.64, 0.75)], [0.4, Color(0.70, 0.67, 0.63, 0.38)], [1.0, Color(0.72, 0.70, 0.66, 0.0)]], [[0.0, 0.25], [0.2, 0.6], [1.0, 1.9]])
	p.one_shot = false
	p.explosiveness = 0.0
	p.emission_sphere_radius = 0.05
	p.gravity = Vector3(0, 0.25, 0)
	p.visibility_aabb = AABB(Vector3.ONE * -90.0, Vector3.ONE * 180.0)
	return p

static func launch(sc: Node3D, from: Vector3, dir: Vector3) -> void:
	play(sc, "launch.ogg", from, 18.0, 3.0, randf_range(0.96, 1.04), 0.0, 700.0)
	var day := _day(sc)
	var back := cloud(false, 18, 1.5, Vector2(4.0, 13.0), 9.0, Vector2(0.7, 1.5),
			[[0.0, Color(1.0, 0.75, 0.42, 0.9)], [0.08, Color(0.72 * day, 0.68 * day, 0.62 * day, 0.6)], [1.0, Color(0.75 * day, 0.70 * day, 0.62 * day, 0.0)]], [[0.0, 0.3], [0.3, 0.9], [1.0, 1.6]])
	back.direction = -dir
	back.spread = 16.0
	back.emission_sphere_radius = 0.08
	_go(sc, back, from - dir * 1.45)
