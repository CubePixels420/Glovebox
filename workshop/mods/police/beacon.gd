extends Node3D
# The lights themselves: the old bar with turning mirrors, the flat one with LEDs, and the lamp with a magnet. It does what it's told:
# lights on or off, which siren, and the horn. Somebody else says so (siren.gd).

const DIR := "res://glovebox/mods/police/"
const KINDS := ["Classic", "Led", "Dome"]
const COLORS := [["Red and blue", Color(1.0, 0.03, 0.02), Color(0.03, 0.10, 1.0)], ["Blue", Color(0.03, 0.10, 1.0), Color(0.03, 0.10, 1.0)],
	["Red", Color(1.0, 0.03, 0.02), Color(1.0, 0.03, 0.02)], ["Amber", Color(1.0, 0.38, 0.01), Color(1.0, 0.38, 0.01)], ["Green", Color(0.02, 0.9, 0.12), Color(0.02, 0.9, 0.12)]]
const TONES := ["", "wail", "yelp", "hilo"]
const SEEN := 700.0          # metres. From further off there's nothing to see
const TURNS := 1.9           # times a second
# Which half is lit in each step of the LEDs' rhythm: 1 left, 2 right, 4 the white ones in front
const BEAT := [5, 0, 5, 0, 5, 0, 0, 2, 0, 2, 0, 2, 0, 0, 5, 0, 5, 0, 0, 2, 0, 2, 0, 0, 1, 2, 1, 2, 1, 2, 1, 2, 0]
const STEP := 0.052

static var _root: Node3D
static var _sounds := {}
static var _dot: Texture2D

var kind := "Classic"
var color := 0
var lights := false
var tone := 0
var horn := false
var _t := randf() * 10.0
var _turns: Array = []       # [node, side, way, glow]
var _leds: Array = []        # [material, side, white, glow]
var _whites: Array = []      # [material, side, glow]
var _lens: Array = []        # [material, side, its own color]
var _spots: Array = []       # [light, side, node it turns with]
var _omni: Array = []
var _snd: AudioStreamPlayer3D
var _blow: AudioStreamPlayer3D
var _playing := 0
var _was := false

static func root() -> Node3D:
	if _root == null:
		_root = Node3D.new()
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if FileAccess.file_exists(DIR + "lights.glb") and doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "lights.glb"), "", st) == OK:
			var made := doc.generate_scene(st)
			for c in made.get_children():
				made.remove_child(c)
				c.owner = null
				for d in c.find_children("*", "", true, false):
					d.owner = null
				_root.add_child(c)
			made.free()
	return _root

static func sound(n: String) -> AudioStream:
	if not _sounds.has(n):
		var s: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_file(DIR + n + ".ogg") if FileAccess.file_exists(DIR + n + ".ogg") else null
		if s:
			s.loop = true
		_sounds[n] = s
	return _sounds[n]

# drop: how much lower the roof is where the feet stand.
func make(k: String, c: int, drop := 0.0) -> void:
	kind = k if k in KINDS else "Classic"
	color = posmod(c, COLORS.size())
	var from := root().get_node_or_null(NodePath(kind))
	if from == null:
		return
	var m := from.duplicate() as Node3D
	m.name = "Lamp"
	add_child(m)
	var own := {}
	for q: MeshInstance3D in [m] + m.find_children("*", "MeshInstance3D", true, false):
		q.set_meta(&"tld_no_wear", true)
		q.visibility_range_end = 260.0
		var n := str(q.name)
		if n.contains("_Foot_") and drop > 0.004:
			# The feet reach down to where the roof is.
			q.scale.y = 1.0 + drop / 0.031
			q.position.y = 0.031 * (1.0 - q.scale.y)
		for s in q.mesh.get_surface_count():
			var was := q.mesh.surface_get_material(s) as BaseMaterial3D
			var mn := was.resource_name if was else ""
			var part := mn.get_slice("_", 0)
			if part in ["lens", "lamp", "led"]:
				var one := kind == "Dome"
				var side := 0 if one or n.ends_with("L") or mn.ends_with("_a") and not n.begins_with("Led") else 1
				if n.begins_with("Led_F") or n.begins_with("Led_B"):
					side = 0 if int(n.right(1)) < 4 else 1
				var white := mn.ends_with("_w")
				var key := "%s%d%s%s" % [part, side, white, n if part == "led" else ""]
				if part == "lamp" and n.contains("_White_"):
					key += n
				if not own.has(key):
					own[key] = _own(was, part, side, white, n)
				q.set_surface_override_material(s, own[key])
			elif mn == "smoke":
				was.cull_mode = BaseMaterial3D.CULL_BACK
	for t in m.find_children("*_Turn*", "Node3D", true, false):
		var side := 0 if str(t.name).contains("_A") or kind == "Dome" else 1
		_turns.append([t, side, 1.0 if _turns.size() % 2 == 0 else -1.0, _flare(side, t as Node3D, Vector3(0, 0.05, 0), 0.9 if kind == "Classic" else 0.7)])
	for i in 1 if kind == "Dome" else 2:
		var x := 0.0 if kind == "Dome" else -0.42 if i == 0 else 0.42
		var l := OmniLight3D.new()
		l.light_color = COLORS[color][1 + i]
		l.light_energy = 0.0
		l.omni_range = 11.0
		l.omni_attenuation = 1.3
		l.position = Vector3(x, 0.34, 0)
		l.visible = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 120.0
		l.distance_fade_length = 30.0
		add_child(l)
		_omni.append(l)
		if kind != "Led":
			var s := SpotLight3D.new()
			s.light_color = COLORS[color][1 + i]
			s.light_energy = 0.0
			s.spot_range = 42.0
			s.spot_angle = 17.0
			s.spot_attenuation = 0.8
			s.spot_angle_attenuation = 1.6
			s.position = Vector3(x, 0.20, 0)
			s.visible = false
			s.distance_fade_enabled = true
			s.distance_fade_begin = 130.0
			s.distance_fade_length = 30.0
			add_child(s)
			_spots.append([s, i])

func _own(was: BaseMaterial3D, part: String, side: int, white: bool, n: String) -> StandardMaterial3D:
	var m := was.duplicate() as StandardMaterial3D
	var c: Color = Color(1.0, 0.95, 0.85) if white else COLORS[color][1 + side]
	match part:
		"lens":
			m.albedo_color = Color(c.r * 0.8 + 0.02, c.g * 0.8 + 0.02, c.b * 0.8 + 0.02, 0.50)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.cull_mode = BaseMaterial3D.CULL_BACK
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 0.0
			_lens.append([m, side])
		"lamp":
			m.albedo_color = Color(0.9, 0.9, 0.88) if white else c.lerp(Color.WHITE, 0.35)
			m.emission_enabled = true
			m.emission = c.lerp(Color.WHITE, 0.25)
			m.emission_energy_multiplier = 0.0
			if n.contains("_White_"):
				_whites.append([m, 0 if n.ends_with("L") else 1, n.contains("_F")])
			else:
				_lens.append([m, side])
		"led":
			m.albedo_color = Color(0.62, 0.62, 0.60) if white else Color(c.r * 0.4 + 0.05, c.g * 0.4 + 0.05, c.b * 0.4 + 0.05)
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 0.0
			_leds.append([m, side, white, null])
	return m

# What you see of it from far away and by day: a dot that glares when it points at you.
func _flare(side: int, on: Node3D, at: Vector3, size: float) -> MeshInstance3D:
	if _dot == null:
		var im := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var v := Vector2(x - 31.5, y - 31.5) / 31.5
				var d := v.length()
				var streak := exp(-absf(v.y) * 26.0) * pow(maxf(1.0 - absf(v.x), 0.0), 2.0) * 0.5
				var a := clampf(pow(maxf(1.0 - d, 0.0), 3.4) * 0.8 + pow(maxf(1.0 - d * 2.6, 0.0), 1.5) + streak, 0.0, 1.0)
				im.set_pixel(x, y, Color(1, 1, 1, a if d < 1.0 else 0.0))
		_dot = ImageTexture.create_from_image(im)
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	m.mesh = q
	var s := StandardMaterial3D.new()
	s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	s.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	s.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	s.billboard_keep_scale = true
	s.albedo_texture = _dot
	s.albedo_color = COLORS[color][1 + side]
	s.disable_receive_shadows = true
	m.material_override = s
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visible = false
	m.set_meta(&"tld_no_wear", true)
	add_child(m)
	m.position = on.position + at + Vector3(0, 0.01, 0) if on else at
	return m

func _process(dt: float) -> void:
	_noise()
	var cam := get_viewport().get_camera_3d()
	var far := cam.global_position.distance_to(global_position) if cam else INF
	var on := lights and far < SEEN
	if not on:
		if _was:
			_dark()
			_was = false
		return
	if not _was:
		_was = true
		for l: OmniLight3D in _omni:
			l.visible = true
		for s: Array in _spots:
			s[0].visible = true
	_t = fmod(_t + dt, 1000.0)
	var to := global_transform.affine_inverse() * cam.global_position
	var grow := clampf(far / 26.0, 0.75, 9.0)
	var glow := [0.0, 0.0]
	var flash := [0.0, 0.0]
	if kind == "Led":
		var b: int = BEAT[int(_t / STEP) % BEAT.size()]
		for q: Array in _leds:
			var yes: bool = b & 4 and int(_t * 1.1) % 3 != 0 if q[2] else b & (1 << int(q[1])) != 0
			(q[0] as StandardMaterial3D).emission_energy_multiplier = (9.0 if q[2] else 14.0) if yes else 0.0
		for i in 2:
			glow[i] = 1.0 if b & (1 << i) else 0.0
			flash[i] = glow[i]
		if _turns.is_empty():
			for i in 2:
				_turns.append([null, i, 1.0, _flare(i, null, Vector3(-0.30 if i == 0 else 0.30, 0.075, 0), 1.0)])
		for q: Array in _turns:
			_shine(q[3], flash[q[1]] * clampf(absf(to.normalized().z) * 1.6, 0.25, 1.0), grow)
	else:
		for i in _turns.size():
			var q: Array = _turns[i]
			var a := _t * TAU * TURNS * float(q[2]) + i * 1.9
			(q[0] as Node3D).rotation.y = a
			# The mirror throws it out along its -Z.
			var ahead := Vector3(-sin(a), 0, -cos(a))
			var way := Vector2(to.x - (q[0] as Node3D).position.x, to.z).normalized()
			var hit := maxf(Vector2(ahead.x, ahead.z).dot(way), 0.0)
			_shine(q[3], pow(hit, 14.0) * 1.0 + pow(hit, 3.0) * 0.16, grow)
			var k := 0.45 + 0.55 * maxf(sin(a * 2.0 + 0.6), 0.0)
			glow[q[1]] = maxf(glow[q[1]], k)
			if i % 2 == 0 or kind == "Dome":
				for s: Array in _spots:
					if s[1] == q[1]:
						(s[0] as Node3D).rotation = Vector3(-0.07, a, 0)
						(s[0] as SpotLight3D).light_energy = 16.0
		for w: Array in _whites:
			var yes: bool = (int(_t * 4.4) % 2 == 0) == (w[1] == 0)
			(w[0] as StandardMaterial3D).emission_energy_multiplier = (6.0 if w[2] else 5.0) if yes else 0.0
	for i in _omni.size():
		(_omni[i] as OmniLight3D).light_energy = 3.2 * glow[i]
	for q: Array in _lens:
		(q[0] as StandardMaterial3D).emission_energy_multiplier = 1.5 * glow[q[1]]

func _shine(m: MeshInstance3D, k: float, grow: float) -> void:
	m.visible = k > 0.02
	if m.visible:
		m.scale = Vector3.ONE * grow * (0.55 + 0.45 * k)
		m.transparency = clampf(1.0 - k, 0.0, 1.0)

func _dark() -> void:
	for l: OmniLight3D in _omni:
		l.visible = false
	for s: Array in _spots:
		s[0].visible = false
	for q: Array in _turns:
		(q[3] as Node3D).visible = false
	for list: Array in [_leds, _whites, _lens]:
		for q: Array in list:
			(q[0] as StandardMaterial3D).emission_energy_multiplier = 0.0

func _player() -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.unit_size = 17.0
	p.max_distance = 700.0
	p.max_db = 2.0
	p.volume_db = -5.0
	p.attenuation_filter_cutoff_hz = 3800.0         # what's far away loses its edge
	p.attenuation_filter_db = -18.0
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	if AudioServer.get_bus_index(&"Effects") >= 0:
		p.bus = &"Effects"
	p.position = Vector3(0, 0.1, -0.12)
	add_child(p)
	return p

func _noise() -> void:
	if tone != _playing:
		_playing = tone
		if tone > 0 and tone < TONES.size() and sound(TONES[tone]):
			if _snd == null:
				_snd = _player()
			_snd.stream = sound(TONES[tone])
			_snd.play()
		elif _snd:
			_snd.stop()
	if horn and _blow == null and sound("horn"):
		_blow = _player()
		_blow.volume_db = -2.0
		_blow.stream = sound("horn")
	if _blow and _blow.playing != horn:
		_blow.playing = horn
	if _snd and _snd.playing:
		_snd.volume_db = -26.0 if horn else -5.0
