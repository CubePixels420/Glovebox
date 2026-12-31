extends Node
# Dust storms. The host says when one comes, everybody with Glovebox sees the same one. Outside you can hardly see and the wind
# howls. Inside a closed car there's no dust in the air and the storm sounds far away.

const BUS := &"GloveboxWeather"
const KEY := "glovebox_dust"
const SAND := Color(0.76, 0.50, 0.28)
const SEES := Vector2(48.0, 17.0)        # metres you can see in the thick of it, at half strength and at full
const RISE := 20.0           # seconds until it's here
const FALL := 18.0
const LASTS := Vector2(60.0, 130.0)
const EVERY := Vector2(1500.0, 3000.0)      # seconds of play between two of them
const GRAINS := 8000
const CLOUDS := 190
const LOW := 90              # sheets of sand along the ground
const PUSH := 1.5            # how hard a gust leans on a car, for each kilogram
const TALL := 100.0          # metres. Over that the air is clear
const ROOM := 9.0            # metres of clear air in a building
const CURVE := 0.55          # the haze starts close by

var mod: Node                # mod.gd: knows the cars and holds the shader
var often := 1.0
var strong := 1.0            # 0.3 is a breeze with sand in it, 1 is the real thing
var blowing := false
var level := 0.0
var left := 0.0
var wind := Vector3(1, 0, 0.3)
var next := randf_range(600.0, 2400.0)
var _grains: GPUParticles3D
var _clouds: GPUParticles3D
var _low: GPUParticles3D
var _air: Node3D
var _howl: AudioStreamPlayer
var _grit: AudioStreamPlayer
var _fogged := false
var _fog_was := Vector2.ZERO
var _sky_was := 1.0
var _curve_was := 1.0
var _env: Environment
var _find_t := 0.0
var _light: DirectionalLight3D
var _day: Node               # the game's clock, sun and sky
var _lit := 0.6              # how light it is
var _seen := Vector3.INF
var _going := Vector3.ZERO
var _gust := 0.0
var _under := 0.0            # 1 deep in a tunnel: no storm in there
var _under_t := 0.0
var _over := 0.0             # 1 high over the storm
var _under_to := 0.0
var indoors := 0.0           # 1 in a building: the air in there is clear, and outside the window it still blows
var _indoors_to := 0.0
var _indoors_t := 0.0
var _looker: Node            # the game's own way to tell

func _ready() -> void:
	process_priority = 200       # after the game has set its own fog and light for this frame
	_howl = _player("wind.ogg", BUS)
	_grit = _player("grit.ogg", &"Master")
	var net := get_node_or_null(^"/root/Net")
	if net:
		net.connect(&"big_message", _heard)
		net.connect(&"welcomed", func(peer: int) -> void:
			if _host() and blowing:
				_tell(peer))
	var saves := get_node_or_null(^"/root/Saves")
	if saves:
		saves.connect(&"collecting", func(extra: Dictionary) -> void: extra[KEY] = [blowing, left, wind, next])
		saves.connect(&"opening", func(extra: Dictionary) -> void:
			var d: Variant = extra.get(KEY)
			blowing = false
			level = 0.0
			if d is Array and d.size() == 4 and d[2] is Vector3:
				blowing = bool(d[0])
				left = minf(float(d[1]), LASTS.y)
				wind = d[2]
				next = float(d[3])
				level = 1.0 if blowing else 0.0)

func _player(file: String, bus: StringName) -> AudioStreamPlayer:
	var a := AudioStreamPlayer.new()
	var f := (get_script() as Script).resource_path.get_base_dir().path_join(file)
	if FileAccess.file_exists(f):
		var s := AudioStreamOggVorbis.load_from_file(f)
		if s:
			s.loop = true
			a.stream = s
	a.volume_db = -80.0
	a.set_meta(&"bus", bus)
	add_child(a)
	return a

func _online() -> bool:
	var n := get_node_or_null(^"/root/Net")
	return n != null and bool(n.call("is_online"))

func _host() -> bool:
	return not _online() or bool(get_node(^"/root/Net").call("is_server"))

func _tell(peer := 0) -> void:
	if _online() and _host():
		get_node(^"/root/Net").call("send_big", peer, KEY, [blowing, left, wind, level])

func _heard(sender: int, kind: String, value: Variant) -> void:
	if kind != KEY:
		return
	if value is String and _host():
		# Somebody who may spawn things presses the button.
		var rights := get_node_or_null(^"/root/Glovebox/Rights")
		if rights and bool(rights.call("lets", sender, "spawn")):
			toggle()
	elif value is Array and value.size() == 2 and value[0] is String and _host():
		var rights := get_node_or_null(^"/root/Glovebox/Rights")
		if rights and bool(rights.call("lets", sender, "spawn")):
			mod.call("order", value[0], value[1])
	elif sender == 1 and value is Array and value.size() == 4 and value[2] is Vector3 and (value[2] as Vector3).is_finite():
		blowing = bool(value[0])
		left = float(value[1])
		wind = value[2]
		level = maxf(level, clampf(float(value[3]), 0.0, 1.0))

func toggle() -> void:
	if not _host():
		get_node(^"/root/Net").call("send_big", 1, KEY, "toggle")
		return
	if blowing:
		stop()
	else:
		start()

func start() -> void:
	blowing = true
	left = randf_range(LASTS.x, LASTS.y)
	var a := randf() * TAU
	wind = Vector3(cos(a), 0.0, sin(a))
	_tell()

func stop() -> void:
	blowing = false
	next = randf_range(EVERY.x, EVERY.y)
	_tell()

func _raining() -> bool:
	return mod.weather != null and is_instance_valid(mod.weather) and (str(mod.weather.get("kind")) != "" or str(mod.weather.get("pending")) != "")

func _process(dt: float) -> void:
	var sc := get_tree().current_scene
	if sc == null or sc.get("menu_mode") == true or mod.weather == null or not is_instance_valid(mod.weather):
		_clear()
		return
	if _host() and not get_tree().paused:
		if blowing:
			left -= dt
			if left <= 0.0 or _raining():
				stop()
		elif often > 0.0:
			next -= dt * often
			if next <= 0.0:
				if _raining():
					next = 300.0
				else:
					start()
	level = move_toward(level, 1.0 if blowing else 0.0, dt / (RISE if blowing else FALL))
	if level <= 0.0:
		_clear()
		return
	var t := Time.get_ticks_msec() / 1000.0
	# Mostly it rages. Now and then a wall of sand comes through on top of that, or it lets up for a moment.
	_gust = clampf(0.55 + 0.26 * sin(t * 0.41) + 0.18 * sin(t * 1.07 + 1.3) + 0.35 * pow(maxf(sin(t * 0.13 + 0.7), 0.0), 6.0), 0.0, 1.2)
	_tunnel(dt)
	var cam := get_viewport().get_camera_3d()
	_over = move_toward(_over, _above(cam.global_position) if cam else 0.0, dt * 0.7)
	_house(dt)
	_blow(dt)
	_haze(dt)
	_hear(dt)

# How far into a tunnel you are. It blows in a little at the mouth and it's clear after some thirty metres.
func _tunnel(dt: float) -> void:
	_under_t -= dt
	if _under_t <= 0.0:
		_under_t = 0.12
		_under_to = 0.0
		var cam := get_viewport().get_camera_3d()
		var road := get_tree().current_scene.get_node_or_null(^"Road")
		if cam and road and road.get("tunnels") == true and road.has_method("_tunnels_in") and road.has_method("_nearest") and road.get("_started") != false:
			var w := FloatingOrigin.to_world_of(cam, cam.global_position)
			var s := float(road.call("_nearest", 779777, w)) * 100.0
			var l: Array = []
			for i in 4:
				var k := floori(s / 100.0)
				l = road.call("_line", k, s / 100.0 - float(k))
				var dir := ((l[1] as Vector3) * Vector3(1, 0, 1)).normalized()
				s += clampf(((w - (l[0] as Vector3)) * Vector3(1, 0, 1)).dot(dir), -60.0, 60.0)
			var off := (w - (l[0] as Vector3)) * Vector3(1, 0, 1)
			if off.length() < 9.0 and absf(w.y - (l[0] as Vector3).y) < 9.0:
				for t: Array in road.call("_tunnels_in", s - 40.0, s + 40.0):
					_under_to = maxf(_under_to, clampf((minf(s - float(t[0]), float(t[1]) - s) + 3.0) / 28.0, 0.0, 1.0))
	_under = move_toward(_under, _under_to, dt * 0.9)

# The storm is a hundred metres high. In a helicopter you can climb out of it: 1 over it, 0 down in it.
func _above(at: Vector3) -> float:
	var land := get_tree().get_first_node_in_group(&"alapok_terrain")
	if land == null or not land.has_method("height_at"):
		return 0.0
	var y := float(land.call("height_at", at))
	return smoothstep(TALL * 0.78, TALL, at.y - y) if not is_nan(y) else 0.0

func _out() -> float:
	return maxf(_under, _over)

func inside() -> float:
	return maxf(_out(), indoors)

func _house(dt: float) -> void:
	_indoors_t -= dt
	if _indoors_t <= 0.0:
		_indoors_t = 0.15
		_indoors_to = 0.0
		var cam := get_viewport().get_camera_3d()
		if not is_instance_valid(_looker):
			_looker = null
			for n in get_tree().current_scene.get_children():
				if n.has_method("_enclosed"):
					_looker = n
		if cam:
			_indoors_to = _enclosed(cam.global_position, cam.get_world_3d().direct_space_state)
	indoors = move_toward(indoors, _indoors_to, dt * 1.6)

# How much house there is around you, looking up at a slant all round. A window or a door lets one or two of those out, a porch half of them.
func _enclosed(at: Vector3, space: PhysicsDirectSpaceState3D) -> float:
	var q := PhysicsRayQueryParameters3D.create(at, at + Vector3.UP * 12.0, Layers.WORLD)
	q.hit_back_faces = true
	var roof := space.intersect_ray(q)
	if roof.is_empty() or _looker and _looker.has_method("_is_building") and not bool(_looker.call("_is_building", roof.collider)):
		return 0.0
	var hits := 0
	for i in 16:
		q.to = at + Vector3(0.0, 0.62, 1.0).rotated(Vector3.UP, i * TAU / 16.0) * 13.0
		hits += 0 if space.intersect_ray(q).is_empty() else 1
	return smoothstep(0.5, 0.75, hits / 16.0)

# ---------- what flies about ----------

func _blow(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if _air == null or not is_instance_valid(_air):
		_make()
	var c := cam.global_position
	if dt > 0.0 and _seen != Vector3.INF and c.distance_to(_seen) < 20.0:
		_going = _going.lerp((c - _seen) / dt * Vector3(1, 0, 1), 1.0 - exp(-4.0 * dt))
	_seen = c
	var k := smoothstep(0.25, 1.0, level) * (1.0 - _out()) * (1.0 - indoors)
	var ahead := _going.limit_length(45.0)
	_grains.global_position = c - wind * 14.0 + ahead * 0.8
	_clouds.global_position = c - wind * 22.0 + ahead * 1.6
	_low.global_position = Vector3(c.x, _ground(c, dt) + 0.35, c.z) - wind * 16.0 + ahead
	_low.emitting = k > 0.02
	_low.amount_ratio = clampf(k * (0.35 + 0.65 * _gust), 0.05, 1.0)
	_grains.emitting = k > 0.02
	_clouds.emitting = k > 0.02
	_grains.amount_ratio = clampf(k * (0.5 + 0.5 * _gust) * lerpf(0.4, 1.0, strong), 0.05, 1.0)
	_clouds.amount_ratio = clampf(k * (0.6 + 0.4 * _gust) * lerpf(0.5, 1.0, strong), 0.1, 1.0)
	for p: GPUParticles3D in [_grains, _clouds, _low]:
		p.speed_scale = lerpf(0.75, 1.0, strong) * lerpf(0.85, 1.25, _gust)
	var tint := _tint()
	for e: Array in [[_grains, 0.85], [_clouds, 0.55], [_low, 0.5]]:
		var m := ((e[0] as GPUParticles3D).draw_pass_1 as QuadMesh).material as ShaderMaterial
		m.set_shader_parameter("tint", Color(tint.r, tint.g, tint.b, float(e[1]) * k))

func _make() -> void:
	_air = Node3D.new()
	_air.name = "GloveboxDust"
	get_tree().current_scene.add_child(_air)
	_grains = _some(GRAINS, 1.3, Vector3(20, 5, 20), Vector2(24.0, 38.0), Vector2(1.1, 0.022), Vector2(0.4, 1.6), true)
	_clouds = _some(CLOUDS, 3.0, Vector3(24, 7, 34), Vector2(14.0, 24.0), Vector2(11.0, 6.5), Vector2(0.5, 1.8), false)
	_low = _some(LOW, 1.8, Vector3(22, 0.25, 24), Vector2(18.0, 28.0), Vector2(7.0, 0.9), Vector2(0.6, 1.6), false)

var _floor := 0.0
var _floor_t := 0.0
func _ground(c: Vector3, dt: float) -> float:
	_floor_t -= dt
	if _floor_t <= 0.0:
		_floor_t = 0.25
		var hit := get_viewport().get_camera_3d().get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(c + Vector3.UP, c + Vector3.DOWN * 12.0, Layers.WORLD))
		_floor = hit.position.y if not hit.is_empty() else c.y - 1.7
	return _floor

# The wind leans on cars that somebody drives, and rocks them. Only the game that moves the car does it.
func _physics_process(_dt: float) -> void:
	if level < 0.3 or strong <= 0.0:
		return
	var k := smoothstep(0.3, 1.0, level) * strong * (1.0 - _under)
	for v: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var b := v as RigidBody3D
		if b == null or b.freeze or b.sleeping or v.get("_remote") == true or not v.has_method("driver") or v.call("driver") == null:
			continue
		var side := b.global_basis.x
		var across := wind.dot(side)
		var g := maxf(_gust - 0.25, 0.0)
		b.apply_force(side * across * b.mass * PUSH * g * k * (1.0 - _above(b.global_position)), b.global_basis.y * 0.35)

func _some(count: int, life: float, room: Vector3, fast: Vector2, size: Vector2, scale: Vector2, thin: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.top_level = true
	p.amount = count
	p.lifetime = life
	p.fixed_fps = 0
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-110, -30, -110), Vector3(220, 60, 220))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = room
	pm.direction = wind + Vector3(0, 0.02, 0)
	pm.spread = 5.0
	pm.initial_velocity_min = fast.x
	pm.initial_velocity_max = fast.y
	pm.gravity = Vector3(0, -0.5 if thin else 0.0, 0)
	pm.scale_min = scale.x
	pm.scale_max = scale.y
	var g := Gradient.new()       # in and out softly
	g.set_color(0, Color(1, 1, 1, 0))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.2, Color.WHITE)
	g.add_point(0.75, Color.WHITE)
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	var v := Gradient.new()       # some darker than the haze, some lighter, or you wouldn't see them in it
	v.set_color(0, Color(0.62, 0.58, 0.54))
	v.set_color(1, Color(1.35, 1.35, 1.35) if not thin else Color(1.7, 1.65, 1.55))
	var vt := GradientTexture1D.new()
	vt.gradient = v
	vt.use_hdr = true
	pm.color_initial_ramp = vt
	p.process_material = pm
	var m := ShaderMaterial.new()
	m.shader = mod.get("_shader")
	m.set_shader_parameter("look", _soft())
	m.set_shader_parameter("along", wind if thin else Vector3.ZERO)
	m.set_shader_parameter("fades", 3.0 if thin else 7.0)
	mod.call("also", m)
	var q := QuadMesh.new()
	q.size = size
	q.material = m
	p.draw_pass_1 = q
	_air.add_child(p)
	return p

static func _soft() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.45))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t

# ---------- how far you see ----------

# Sand in the light there is: bright by day, nearly black at night.
func _tint() -> Color:
	return Color(SAND.r * _lit, SAND.g * _lit, SAND.b * _lit)

func _haze(dt: float) -> void:
	_find_t -= dt
	if _find_t <= 0.0 or _env == null:
		_find_t = 2.0
		var sc := get_tree().current_scene
		var we := sc.find_child("WorldEnvironment", true, false) as WorldEnvironment
		_env = we.environment if we else null
		_day = sc.get_node_or_null(^"DayNight")
		_light = _day.get("sun") as DirectionalLight3D if _day else null
	if _env == null:
		return
	var follows := false
	var terrain := get_tree().get_first_node_in_group(&"alapok_terrain")
	if terrain and "fog_override" in terrain and bool(terrain.get("fog_follows_view_distance")):
		follows = true
	if not _fogged:
		_fogged = true
		_fog_was = Vector2(_env.fog_depth_begin, _env.fog_depth_end)
		_sky_was = _env.fog_sky_affect
		_curve_was = _env.fog_depth_curve
	if follows:
		var vd := float(terrain.get("view_distance"))
		_fog_was = Vector2(vd * 0.5, vd)
	var k := smoothstep(0.0, 1.0, level) * (1.0 - _out())
	# Distances shrink evenly to the eye when they shrink by the same factor, not by the same metres.
	var sees := lerpf(SEES.x * 1.5, SEES.y, clampf(strong, 0.0, 1.0)) * (1.45 - 0.62 * _gust)
	var far := _fog_was.y * pow(sees / maxf(_fog_was.y, sees), k)
	var begin := lerpf(minf(_fog_was.x, far * 0.4), 1.2, k)
	if indoors > 0.0:            # it starts behind the walls
		begin = lerpf(begin, maxf(begin, ROOM), indoors)
		far = maxf(far, begin + lerpf(1.0, far * 0.8, indoors))
	_env.fog_depth_begin = begin
	_env.fog_depth_end = far
	if follows:
		terrain.set("fog_override", Vector2(begin, far))
	_env.fog_sky_affect = lerpf(_sky_was, 1.0, k)
	_env.fog_depth_curve = lerpf(_curve_was, lerpf(CURVE, 1.0, indoors), k)
	# The game writes its light anew every frame, so this only ever tints that frame.
	if _day == null or not is_instance_valid(_day):
		_env.fog_light_color = _tint()
		return
	_lit = clampf(_env.fog_light_color.get_luminance() * lerpf(1.4, 0.98 - 0.16 * _gust, k), 0.02, 0.9)
	_env.fog_light_color = _env.fog_light_color.lerp(_tint(), k)
	_env.ambient_light_color = _env.ambient_light_color.lerp(Color(1.0, 0.70, 0.42) * _env.ambient_light_color.get_luminance() * 0.85, k * 0.85)
	if _light and is_instance_valid(_light):
		_light.light_energy *= 1.0 - 0.93 * k
	# Far away the game mixes the sky into the haze. In a storm there's only sand. It looks for this value next time.
	var air := float(_day.get("_aerial_set")) if _day.get("_aerial_set") != null else -1.0
	if air >= 0.0:
		_env.fog_aerial_perspective = air * (1.0 - k)
		_day.set("_aerial_set", _env.fog_aerial_perspective)

# ---------- what you hear ----------

func _hear(dt: float) -> void:
	for a: AudioStreamPlayer in [_howl, _grit]:
		var bus: StringName = a.get_meta(&"bus")
		if AudioServer.get_bus_index(bus) >= 0 and a.bus != bus:
			a.bus = bus
		if a.stream and not a.playing:
			a.play()
	var k := smoothstep(0.0, 1.0, level) * (1.0 - 0.88 * maxf(_under, _over * 1.13))
	var in_car: float = mod.within
	# Shut the door and it's a different world: the wind drops away, and there's only sand ticking on the metal.
	_howl.volume_db = linear_to_db(maxf(k, 0.0001)) + lerpf(-1.0, 6.0, clampf(_gust, 0.0, 1.0)) * k - 10.0 * maxf(in_car, indoors)
	_howl.pitch_scale = lerpf(0.92, 1.14, clampf(_gust, 0.0, 1.0))
	_grit.volume_db = linear_to_db(maxf(k * in_car * (0.4 + 0.6 * _gust), 0.0001)) - 9.0

func _clear() -> void:
	if _howl.playing:
		_howl.stop()
		_grit.stop()
	if is_instance_valid(_air):
		_air.queue_free()
	_air = null
	_seen = Vector3.INF
	if _fogged:
		_fogged = false
		if _env:
			_env.fog_depth_begin = _fog_was.x
			_env.fog_depth_end = _fog_was.y
			_env.fog_sky_affect = _sky_was
			_env.fog_depth_curve = _curve_was
		var terrain := get_tree().get_first_node_in_group(&"alapok_terrain")
		if terrain and "fog_override" in terrain:
			terrain.set("fog_override", Vector2(-1, -1))
	_env = null
	indoors = 0.0
	level = 0.0 if not blowing else level
