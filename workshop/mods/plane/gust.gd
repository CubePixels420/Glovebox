extends Node3D
# The wind that comes in through an open door, or where a door is missing. You hear it as soon as the thing moves, and up high also when
# it hovers. The further the door is open and the faster you go, the louder it blows. The helicopter and the plane both have this.

const QUIET := -50.0
static var _files := {}
var ship: Node3D
var open := 0.0              # how open it is, 0 to 1. The engine comes in with it
var _in := 0.0
var _v := 0.0
var _at := Vector3.INF
var _gap := 0.0
var _air := 0.0
var _p: AudioStreamPlayer3D

func _ready() -> void:
	var f := str((get_script() as Script).resource_path).get_base_dir() + "/gust.ogg"
	if not _files.has(f):
		var s: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(f)) if FileAccess.file_exists(f) else null
		if s:
			s.loop = true
		_files[f] = s
	_p = AudioStreamPlayer3D.new()
	_p.stream = _files[f]
	_p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	_p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	_p.attenuation_filter_cutoff_hz = 20500.0
	_p.max_db = 6.0
	_p.panning_strength = 0.6
	add_child(_p)

func _process(dt: float) -> void:
	if not is_instance_valid(ship) or not ship.is_inside_tree() or _p.stream == null:
		return
	dt = minf(dt, 0.1)
	_gap += dt
	var now := ship.global_position
	if _at == Vector3.INF:
		_at = now
		_gap = 0.0
	elif _gap > 0.045:
		var v := (now - _at).length() / _gap
		if v < 160.0:            # the world jumps now and then
			_v = lerpf(_v, v, 1.0 - exp(-_gap * 4.0))
		_at = now
		_gap = 0.0
	# All the doors together. The hood isn't one.
	var shut := 1.0
	var mid := Vector3.ZERO
	var much := 0.0
	for o: Variant in ship.get("openings"):
		if not is_instance_valid(o) or not (str((o as Node).name).ends_with("door") or o.name == &"Trunk"):
			continue
		var a := 1.0 if o.get("mounted") != true else smoothstep(0.02, 0.55, float(o.get("amount")))
		shut *= 1.0 - a * 0.8
		mid += (o as Node3D).position * a
		much += a
	open = move_toward(open, (1.0 - shut) / 0.8 if much > 0.0 else 0.0, dt * 4.0)
	open = clampf(open, 0.0, 1.2)
	_in = move_toward(_in, 1.0 if ship.has_method("inside") and bool(ship.call("inside")) else 0.0, dt * 5.0)
	var high := 0.0
	if ship.get("landed") != true:
		var h: Variant = ship.get("altitude") if "altitude" in ship else ship.get("height")
		high = 0.30 * smoothstep(4.0, 60.0, float(h) if h is float else 0.0)
	var want := maxf(smoothstep(0.4, 3.0, _v) * (0.10 + pow(clampf(_v / 62.0, 0.0, 1.25), 0.8)), high)
	_air = lerpf(_air, want, 1.0 - exp(-dt * 3.0))
	var cam := get_viewport().get_camera_3d()
	var d := cam.global_position.distance_to(ship.global_position) if cam else 100.0
	var vol := linear_to_db(maxf(open * _air, 0.00001)) + lerpf(-13.0 - 14.0 * log(maxf(d, 5.0) / 5.0) / log(10.0), 3.0, _in)
	if vol < QUIET or much <= 0.0 and open < 0.01:
		if _p.playing:
			_p.stop()
		return
	if much > 0.0:
		_p.position = _p.position.lerp(mid / much, 1.0 - exp(-dt * 6.0))
	_p.volume_db = minf(vol, 6.0)
	_p.pitch_scale = 0.78 + clampf(_air, 0.0, 1.3) * 0.42
	if not _p.playing:
		_p.play(randf() * 8.0)
