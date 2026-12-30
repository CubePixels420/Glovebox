extends Node
# What you hear in the RV. With everything shut the engine hums somewhere under the floor and the desert is far away. Open a window and
# the outside comes in, and at speed the wind with it.

const RV := &"GloveboxRV"
const OUT := &"GloveboxRVOutside"
const WIND := "res://glovebox/mods/weather/wind.ogg"

var _car: Node3D             # the one you're in
var _moved: Array = []       # [player, the bus it was on]
var _k := 0.0                # how far you're in
var _g := 0.0                # how far it's open
var _t := 0.0
var _wind: AudioStreamPlayer

func _ready() -> void:
	for b: StringName in [RV, OUT]:
		if AudioServer.get_bus_index(b) < 0:
			var i := AudioServer.bus_count
			AudioServer.add_bus(i)
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master")
			var f := AudioEffectLowPassFilter.new()
			f.cutoff_hz = 20000.0
			f.resonance = 0.3
			AudioServer.add_bus_effect(i, f)
	_wind = AudioStreamPlayer.new()
	_wind.volume_db = -80.0
	_wind.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	if FileAccess.file_exists(WIND):
		var s := AudioStreamOggVorbis.load_from_file(WIND)
		if s:
			s.loop = true
			_wind.stream = s
	add_child(_wind)

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.25
		_flare()
		var now := _in_one()
		if now != _car and (now != null or _k <= 0.0):
			_put_back()
			_car = now
		if _car and is_instance_valid(_car):
			_take()
	var here := is_instance_valid(_car) and _within(_car)
	_k = move_toward(_k, 1.0 if here else 0.0, dt * 3.0)
	_g = move_toward(_g, float(_car.call("windows_open")) if here else 1.0, dt * 2.5)
	if _k <= 0.0 and not _moved.is_empty():
		_put_back()
		_car = null
	_tune(RV, lerpf(0.0, lerpf(-12.0, -6.0, _g), _k), lerpf(1.0, lerpf(0.055, 0.26, _g), _k))
	_tune(OUT, lerpf(0.0, lerpf(-11.0, 0.0, _g), _k), lerpf(1.0, lerpf(0.05, 0.75, _g), _k))
	var v := (_car as RigidBody3D).linear_velocity.length() if here else 0.0
	var rush := _k * _g * smoothstep(4.0, 34.0, v) if here else 0.0
	if _wind.stream:
		if rush > 0.01:
			_wind.volume_db = -9.0 + linear_to_db(rush)
			_wind.pitch_scale = 0.85 + 0.35 * smoothstep(4.0, 40.0, v)
			if not _wind.playing:
				_wind.play(randf() * 5.0)
		elif _wind.playing:
			_wind.stop()

func _tune(bus: StringName, db: float, open: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, db)
		(AudioServer.get_bus_effect(i, 0) as AudioEffectLowPassFilter).cutoff_hz = 20000.0 * open

func _within(c: Node3D) -> bool:
	var cam := get_viewport().get_camera_3d()
	return cam != null and c.is_inside_tree() and (c.call("cabin") as AABB).has_point(c.get_global_transform_interpolated().affine_inverse() * cam.global_position)

func _in_one() -> Node3D:
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if c.has_method("windows_open") and _within(c as Node3D):
			return c as Node3D
	return null

func _take() -> void:
	var list: Array = []
	var s := _car.get_node_or_null(^"Sounds")
	if s:
		list = s.find_children("*", "AudioStreamPlayer3D", true, false)
	for a: Node in list:
		if a.get("bus") != RV:
			_moved.append([a, a.get("bus")])
			a.set("bus", RV)
	var sc := get_tree().current_scene
	var amb := sc.get_node_or_null(^"Ambience") if sc else null
	for a: Node in amb.find_children("*", "AudioStreamPlayer", true, false) if amb else []:
		if a.get("bus") != OUT:
			_moved.append([a, a.get("bus")])
			a.set("bus", OUT)

func _put_back() -> void:
	for m: Array in _moved:
		if is_instance_valid(m[0]):
			m[0].set("bus", m[1])
	_moved.clear()

func _flare() -> void:
	var sc := get_tree().current_scene
	var f := sc.get_node_or_null(^"LensFlare") if sc else null
	if f == null or (f.get_script() as Script).resource_path != "res://addons/tld_items/tld_lens_flare.gd":
		return
	var better := load("res://glovebox/mods/rv/flare.gd") as GDScript
	if better == null or not better.can_instantiate():
		return
	var was := {}
	for p: Dictionary in f.get_property_list():
		if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			was[p.name] = f.get(p.name)
	f.set_script(better)
	for n: String in was:
		f.set(n, was[n])
