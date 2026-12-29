extends Node
# The supercharger and the turbo. They go on an engine that's out of the car, any engine, and stay on it from then on.
# What an engine has on it is written into the name of its looks, like: make_boost:sc+tb;car03engine
# One copy of this sits on every car for the push, the sound and the spinning. The functions at the top are for the mod.

const SELF := "res://glovebox/mods/fast-parts/boost.gd"
const MODEL := "res://glovebox/mods/fast-parts/v8.glb"
const ENGINES := "res://addons/tld_items/tld_engines.gd"
const PART := "res://addons/tld_items/car01_part.tscn"
const DIR := "res://glovebox/mods/fast-parts/"
const ALL := ["sc", "tb", "t2"]           # one supercharger and two turbos at most, the second turbo is on the other side
const NAMES := { "sc": "Supercharger", "tb": "Turbocharger", "t2": "Turbocharger" }
const KILOS := { "sc": 24.0, "tb": 14.0 }
const PUSH := { "sc": 0.45, "tb": 0.65, "t2": 0.50 }    # how much more engine
const MARK := "|make_boost:"
const NEAR := 25.0
const TURNS := { "SpinCrank": 1.0, "SpinPump": 1.45, "SpinSteer": 2.2, "SpinAlt": 2.5, "SpinBlow": 1.6 }

static var _parts := {}      # what is in v8.glb: name: [mesh, place]
static var _tried := false
static var _sounds := {}

# ---------- what an engine has ----------

static func on_it(src: String) -> Array:
	return Array(src.get_slice(MARK, 1).get_slice(";", 0).split("+", false)) if src.contains(MARK) else []

static func base_of(src: String, kind: String) -> String:
	if src.contains(MARK):
		return src.get_slice(";", 1)
	if src.contains("|make_engine:"):
		return "fast"
	if src.contains("tld_engines.gd|make:"):
		return src.get_slice("|make:", 1)
	return str((load(ENGINES) as GDScript).call("key_of", kind))

static func source(mods: Array, base: String) -> String:
	var m := ALL.filter(func(k: String) -> bool: return k in mods)
	if m.is_empty():
		return "maker:res://glovebox/mods/fast-parts/parts.gd|make_engine:fast" if base == "fast" else "maker:%s|make:%s" % [ENGINES, base]
	return "maker:%s%s%s;%s" % [SELF, MARK, "+".join(m), base]

static func data(what: String) -> Dictionary:
	return { type = "glovebox_other", title = NAMES[what], mass = KILOS[what], source = "maker:%s|make_mod:%s" % [SELF, what], boxes = [[Vector3(0.3, 0.3, 0.3), Transform3D()]] }

# ---------- looks ----------

static func pieces() -> Dictionary:
	if not _tried:
		_tried = true
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(MODEL), "", st) == OK:
			var made := doc.generate_scene(st)
			for m: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
				_parts[str(m.name)] = [m.mesh, m.transform]
			made.free()
	return _parts

static func _add(into: Node3D, names: Array, at: Transform3D) -> void:
	for n: String in names:
		if not pieces().has(n):
			continue
		var m := MeshInstance3D.new()
		m.name = n
		m.mesh = _parts[n][0]
		m.transform = at * (_parts[n][1] as Transform3D)
		m.set_meta(&"tld_no_wear", true)
		if n.begins_with("Spin"):
			m.set_meta(&"glovebox_spin", true)
		into.add_child(m, true)      # a second one gets a number, not a made-up name

# The V8 itself. A blower takes the place of its air cleaner.
static func v8(into: Node3D, blown: bool) -> bool:
	if not pieces().has("Engine"):
		return false
	_add(into, ["Engine", "SpinCrank", "SpinPump", "SpinAlt", "SpinSteer"] + ([] if blown else ["Filter"]), Transform3D())
	return true

static func home_frame(_what: String) -> Transform3D:
	return Transform3D()

static func make_mod(into: Node3D, what: String) -> void:
	var low := Vector3(0, 0.0, 0) if what == "sc" else Vector3(-0.1, 0.12, 0)
	_add(into, ["Blower", "SpinBlow"] if what == "sc" else ["Turbo", "SpinTurbo"], Transform3D(Basis(), low))

static func make_boost(into: Node3D, what: String) -> void:
	var mods := what.get_slice(";", 0).split("+", false)
	var base := what.get_slice(";", 1)
	var top := Vector3(0, 0.235, 0)
	var side := Vector3(0.55, -0.03, 0.05)
	var left := Vector3(-0.55, -0.03, 0.05)
	var k := 1.0
	if base == "fast":
		(load(DIR + "parts.gd") as GDScript).call("make_engine", into, "fast+sc" if "sc" in mods else "fast")
	else:
		var E: GDScript = load(ENGINES)
		E.call("make", into, base)
		var b: AABB = E.call("spec", base).box
		if b.size.y > 0.01:
			k = clampf(b.size.x / 0.80, 0.42, 1.15)
			top = Vector3(b.get_center().x, b.end.y - 0.02 * k, b.get_center().z)
			side = Vector3(b.end.x + 0.19 * k, b.get_center().y, b.get_center().z)
			left = Vector3(b.position.x - 0.19 * k, b.get_center().y, b.get_center().z)
	var s := Basis.from_scale(Vector3.ONE * k)
	if "sc" in mods:
		_add(into, ["Blower", "SpinBlow"], Transform3D(s, top))
	var r := Transform3D(s, side)
	var l := Transform3D(Basis(Vector3.UP, PI) * s, left)
	if _tight(into):
		# No room beside the engine in there: they stand on it, facing the front.
		var f := Basis(Vector3.UP, PI * 0.5) * Basis.from_scale(Vector3.ONE * 0.5)
		r = Transform3D(f, Vector3(0.035, 0.30, -0.255))
		l = Transform3D(f, Vector3(-0.115, 0.30, -0.255))
	if "tb" in mods:
		_add(into, ["Turbo", "SpinTurbo"], r)
	if "t2" in mods:
		_add(into, ["Turbo", "SpinTurbo"], l)

static func _tight(n: Node) -> bool:
	while n:
		if n.scene_file_path.ends_with("/peel.tscn"):
			return true
		n = n.get_parent()
	return false

static func sound(file: String, loop: bool) -> AudioStream:
	if not _sounds.has(file):
		var s := AudioStreamWAV.load_from_file(DIR + file) if FileAccess.file_exists(DIR + file) else null
		if s and loop:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = 0
			s.loop_end = int(s.get_length() * s.mix_rate)
		_sounds[file] = s
	return _sounds[file]

# ---------- on the car ----------

var car: Node3D
var mods := []
var spool := 0.0             # how fast the turbo spins, 0 to 1
var _mount: Node3D
var _force := 0.0
var _power := 0.0
var _set_force := -1.0
var _set_power := -1.0
var _spin: Array[Node3D] = []
var _look: Variant = null
var _t := 0.0
var _gas := 0.0
var _whine: AudioStreamPlayer3D
var _whistle: AudioStreamPlayer3D
var _blow: AudioStreamPlayer3D
var _angle := 0.0

func _ready() -> void:
	car = get_parent()
	process_physics_priority = 6      # after the fast engine has had its say
	engine_changed()

# The game calls this right after it has worked out the engine's numbers.
func engine_changed() -> void:
	_mount = null
	for m: Node in car.get("mounts"):
		if m.has_meta(&"engine"):
			_mount = m as Node3D
	mods = on_it(str(_mount.get("look_src"))) if _mount and _mount.get("mounted") == true else []
	_look = null
	_set_force = -1.0
	_set_power = -1.0
	if not mods.is_empty() and "top_speed" in car:
		car.set("top_speed", float(car.get("top_speed")) * 1.2)
	set_physics_process(true)
	set_process(true)

func more() -> float:
	return (PUSH.sc if "sc" in mods else 0.0) + ((PUSH.tb if "tb" in mods else 0.0) + (PUSH.t2 if "t2" in mods else 0.0)) * spool

func _physics_process(_dt: float) -> void:
	if car.get("_remote") == true:
		return
	# The game keeps the engine's own numbers and works from those. When it or the fast engine changes them, start from there.
	var f := "_base_force" if "_base_force" in car else "engine_force"
	var p := "_base_power" if "_base_power" in car else "engine_power"
	var now := float(car.get(f))
	var nowp := float(car.get(p))
	if not is_equal_approx(now, _set_force):
		_force = now
	if not is_equal_approx(nowp, _set_power):
		_power = nowp
	if mods.is_empty():
		if _set_force >= 0.0:
			car.set(f, _force)
			car.set(p, _power)
			_set_force = -1.0
			_set_power = -1.0
		return
	var k := 1.0 + more()
	_set_force = _force * k
	_set_power = _power * k
	car.set(f, _set_force)
	car.set(p, _set_power)

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.5
		_find_spin()
	if _mount == null or mods.is_empty() and _spin.is_empty():
		_quiet()
		return
	var runs := bool(car.get("engine_on"))
	var rpm := float(car.get("rpm")) if car.get("rpm") != null else 0.0
	var r := clampf(rpm / 5500.0, 0.0, 1.3) if runs else 0.0
	var gas := absf(float(car.call("pedal_input"))) if car.has_method("pedal_input") else absf(float(car.get("throttle_input")))
	if not runs:
		gas = 0.0
	var want := gas * smoothstep(0.18, 0.62, r)
	var turbos := int("tb" in mods) + int("t2" in mods)
	if turbos > 0:
		# Off the gas with the turbo spinning: the valve lets the air out.
		if _gas > 0.35 and gas < 0.2 and spool > 0.35:
			_blow_off(spool)
			spool *= 0.45
		spool = move_toward(spool, want, dt * ((0.85 if turbos == 1 else 0.65) if want > spool else 0.9))
	else:
		spool = 0.0
	_gas = maxf(gas, _gas - dt * 6.0) if gas < _gas else gas
	var cam := get_viewport().get_camera_3d()
	var d := cam.global_position.distance_to(_mount.global_position) if cam else INF
	if d < NEAR and not _spin.is_empty() and r > 0.0:
		_angle = fposmod(_angle + rpm / 60.0 * TAU * dt * 0.35, TAU * 100.0)      # slower than real, or it would look still
		for n in _spin:
			if not is_instance_valid(n):
				continue
			if str(n.name).begins_with("SpinTurbo"):
				n.rotation.x = fposmod(n.rotation.x + (4.0 + spool * 50.0) * dt, TAU)
			else:
				for key: String in TURNS:
					if str(n.name).begins_with(key):
						n.rotation.z = -_angle * float(TURNS[key])
	_hear(r, gas, d)

func _find_spin() -> void:
	var l: Variant = _mount.get("_look") if _mount and is_instance_valid(_mount) else null
	if is_same(l, _look) and (l == null or is_instance_valid(l)):
		return
	_look = l
	_spin.clear()
	if is_instance_valid(l):
		for n: Node3D in (l as Node).find_children("Spin*", "MeshInstance3D", true, false):
			_spin.append(n)

func _speaker(file: String, loop: bool, size: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = sound(file, loop) if file != "" else null
	a.unit_size = size
	a.max_distance = 180.0
	if AudioServer.get_bus_index(&"Effects") >= 0:
		a.bus = &"Effects"
	_mount.add_child(a)
	return a

func _hear(r: float, gas: float, d: float) -> void:
	var far := d > 170.0 or r <= 0.0
	if "sc" in mods and not far:
		if not is_instance_valid(_whine):
			_whine = _speaker("whine.wav", true, 5.0)
		if _whine.stream:
			_whine.pitch_scale = 0.35 + r * 1.25
			_whine.volume_db = linear_to_db(clampf(0.05 + r * 0.35 + gas * r * 0.75, 0.0, 1.0)) - 7.0
			if not _whine.playing:
				_whine.play()
	elif is_instance_valid(_whine) and _whine.playing:
		_whine.stop()
	if ("tb" in mods or "t2" in mods) and not far and spool > 0.03:
		if not is_instance_valid(_whistle):
			_whistle = _speaker("spool.wav", true, 4.0)
		if _whistle.stream:
			_whistle.pitch_scale = 0.45 + spool * 0.75 - (0.06 if "tb" in mods and "t2" in mods else 0.0)
			_whistle.volume_db = linear_to_db(clampf(spool * spool * 0.9, 0.0001, 1.0)) - 9.0
			if not _whistle.playing:
				_whistle.play()
	elif is_instance_valid(_whistle) and _whistle.playing:
		_whistle.stop()

func _blow_off(k: float) -> void:
	if not is_instance_valid(_blow):
		_blow = _speaker("", false, 7.0)
	_blow.stream = sound("bov%d.wav" % (3 if k < 0.6 else [1, 2, 3, 1].pick_random()), false)
	_blow.pitch_scale = randf_range(0.94, 1.06)
	_blow.volume_db = lerpf(-8.0, 1.0, clampf(k, 0.0, 1.0))
	_blow.play()

func _quiet() -> void:
	spool = 0.0
	for a: Variant in [_whine, _whistle]:
		if is_instance_valid(a) and a.playing:
			a.stop()
