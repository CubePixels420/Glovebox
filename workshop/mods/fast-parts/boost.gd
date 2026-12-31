extends Node
# The supercharger and the turbo. They go on an engine that's out of the car, any engine, and stay on it from then on.
# What an engine has on it is written into the name of its looks, like: make_boost:sc+tb+v3;car03engine
# v1 to v4 is the blow-off valve on its turbos, v0 is none. Nothing written means the red one.
# One copy of this sits on every car for the push, the sound and the spinning. The functions at the top are for the mod.

const SELF := "res://glovebox/mods/fast-parts/boost.gd"
const MODEL := "res://glovebox/mods/fast-parts/v8.glb"
const ENGINES := "res://addons/tld_items/tld_engines.gd"
const PART := "res://addons/tld_items/car01_part.tscn"
const DIR := "res://glovebox/mods/fast-parts/"
const ALL := ["sc", "tb", "t2"]           # one supercharger and two turbos at most, the second turbo is on the other side
const NAMES := { "sc": "Supercharger", "tb": "Turbocharger", "t2": "Turbocharger", "v1": "Blow-off valve, red", "v2": "Blow-off valve, blue", "v3": "Blow-off valve, gold", "v4": "Blow-off valve, black" }
const KILOS := { "sc": 24.0, "tb": 14.0 }
# A blower pushes from the first metre and does nothing for the top. A turbo wakes up late and makes the car faster than it ever was.
const PUSH := { "sc": 1.35, "tb": 0.30, "t2": 0.22 }    # how much more engine
const FAR := { "tb": 0.22, "t2": 0.16 }                 # how much higher the top speed is, in every gear
const NOS := &"glovebox_nos"                            # the nos mod says here how hard it's blowing, 0 to 1
const NOS_PUSH := 0.85
const NOS_REVS := 0.22
const GEAR := &"glovebox_gear"                          # the extra-gear mod says here how much faster its extra gear makes the car
const AIR := 0.75                                       # how much more engine at the very top
const TALL := 0.78                                      # that gear, as a part of the one below it
const MARK := "|make_boost:"
const NEAR := 25.0
const TURNS := { "SpinCrank": 1.0, "SpinPump": 1.45, "SpinSteer": 2.2, "SpinAlt": 2.5, "SpinBlow": 1.6, "SpinLow": 1.0 }

static var _parts := {}      # what is in v8.glb: name: [mesh, place]
static var _tried := false
static var _sounds := {}

# ---------- what an engine has ----------

static func on_it(src: String) -> Array:
	return Array(src.get_slice(MARK, 1).get_slice(";", 0).split("+", false)) if src.contains(MARK) else []

# Which blow-off valve is on it, 0 when there's none.
static func valve(mods: Array) -> int:
	for m: String in mods:
		if m.begins_with("v"):
			return clampi(int(m.trim_prefix("v")), 0, 4)
	return 1

static func base_of(src: String, kind: String) -> String:
	if src.contains(MARK):
		return src.get_slice(";", 1)
	if src.contains("|make_engine:"):
		return "jet" if src.contains(":jet") else "fast"
	if src.contains("tld_engines.gd|make:"):
		return src.get_slice("|make:", 1)
	return str((load(ENGINES) as GDScript).call("key_of", kind))

static func source(mods: Array, base: String) -> String:
	var m := ALL.filter(func(k: String) -> bool: return k in mods)
	if ("tb" in m or "t2" in m) and valve(mods) != 1:
		m.append("v%d" % valve(mods))
	if m.is_empty():
		return "maker:res://glovebox/mods/fast-parts/parts.gd|make_engine:fast" if base == "fast" else "maker:%s|make:%s" % [ENGINES, base]
	return "maker:%s%s%s;%s" % [SELF, MARK, "+".join(m), base]

# A loose turbo can have another valve than the red one: tb-v3
static func data(what: String) -> Dictionary:
	var k := what.get_slice("-", 0)
	var size := Vector3(0.24, 0.38, 0.56) if k == "sc" else Vector3(0.44, 0.36, 0.2) if k == "tb" else Vector3(0.11, 0.08, 0.08)
	return { type = "glovebox_other", title = NAMES[k], mass = KILOS.get(k, 1.5), source = "maker:%s|make_mod:%s" % [SELF, what], boxes = [[size, Transform3D()]] }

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
			if _parts.has("Turbo"):
				_parts["TurboLeft"] = [_mirrored(_parts["Turbo"][0]), _parts["Turbo"][1]]
	return _parts

static func _mirrored(m: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	var flip := Vector3(1, 1, -1)
	for i in m.get_surface_count():
		var a := m.surface_get_arrays(i)
		for k: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL]:
			var v: PackedVector3Array = a[k]
			for q in v.size():
				v[q] *= flip
			a[k] = v
		a[Mesh.ARRAY_TANGENT] = null
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for q in range(0, ix.size(), 3):
			var t := ix[q]
			ix[q] = ix[q + 1]
			ix[q + 1] = t
		a[Mesh.ARRAY_INDEX] = ix
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.surface_set_material(i, m.surface_get_material(i))
	return out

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

# The V8 itself. A blower takes the place of its carburettor, and with only turbos a sealed lid takes the place of its air cleaner.
static func v8(into: Node3D, what: String) -> bool:
	if not pieces().has("Engine"):
		return false
	_add(into, ["Engine", "SpinCrank", "SpinPump", "SpinAlt", "SpinSteer"], Transform3D())
	if not what.contains("+sc"):
		_add(into, ["Carb", "Hat" if what.contains("+tb") else "Filter"], Transform3D())
		if what.contains("+tb"):
			(into.get_child(-1) as Node3D).position = V8_HAT
	return true

static func home_frame(_what: String) -> Transform3D:
	return Transform3D()

static func make_mod(into: Node3D, what: String) -> void:
	if what == "sc":
		_add(into, ["Blower", "SpinBlow", "BlowFilter"], Transform3D(Basis(), -Vector3(0, 0.155, -0.06)))
	elif what.begins_with("tb"):
		var at := Transform3D(Basis(), -Vector3(0.035, 0.05, 0))
		_add(into, ["Turbo", "SpinTurbo"], at)
		_valve(into, at, valve([what.get_slice("-", 1)] if what.contains("-") else []), false)
	else:
		_add(into, ["Valve%d" % valve([what])], Transform3D(Basis.from_scale(Vector3.ONE * 1.15), -(VALVE + Vector3(0.035, 0, 0)) * 1.15))

# The valve sits on a stub on the turbo's outlet. Without one there's a plate on it.
static func _valve(into: Node3D, turbo: Transform3D, n: int, mirror: bool) -> void:
	_add(into, ["Valve%d" % n if n > 0 else "ValveCap"], turbo.translated_local(Vector3(0, 0, -2.0 * VALVE.z)) if mirror else turbo)

const V8_HAT := Vector3(0, 0.325, 0)
const LID := { "Hat": Vector3(0.080, 0.028, 0), "BlowHat": Vector3(0.082, 0.298, 0.0075) }     # where a pipe goes in, on the right
const PORT := Vector3(0.075, 0.150, -0.109)      # where the air leaves the turbo, upwards
const VALVE := Vector3(0.115, 0.134, -0.109)
const AXLE := Vector3(0, 0.106, -0.350)    # the blower's pulley

static func make_boost(into: Node3D, what: String) -> void:
	var mods := what.get_slice(";", 0).split("+", false)
	var base := what.get_slice(";", 1)
	var blown := "sc" in mods
	var turbo := "tb" in mods or "t2" in mods
	var k := 1.0
	var top := Vector3(0, 0.235, 0)
	var crank := Vector3(0, -0.095, -0.350)
	var side := Vector3(0.505, 0.07, 0.0)
	var left := Vector3(-0.505, 0.07, 0.0)
	var hat := Transform3D(Basis(), V8_HAT)
	if base == "fast":
		(load(DIR + "parts.gd") as GDScript).call("make_engine", into, "fast" + ("+sc" if blown else "") + ("+tb" if turbo else ""))
	else:
		var E: GDScript = load(ENGINES)
		E.call("make", into, base)
		var b: AABB = E.call("spec", base).box
		if b.size.y > 0.01:
			var c := b.get_center()
			k = clampf(b.size.x / 0.80, 0.42, 1.15)
			var at := _outside(into, base, b, k)
			top = Vector3(c.x, at.y - 0.01 * k, clampf(b.position.z + 0.34 * k, c.z - 0.12, c.z + 0.12))
			crank = Vector3(c.x, b.position.y + b.size.y * 0.4, top.z + AXLE.z * k)
			side = Vector3(at.x + 0.15 * k, c.y + 0.06 * k, c.z)
			left = Vector3(at.z - 0.15 * k, c.y + 0.06 * k, c.z)
			hat = Transform3D(Basis.from_scale(Vector3.ONE * k), Vector3(c.x, at.y + 0.015 * k, c.z))
		if turbo and not blown:
			_add(into, ["Hat"], hat)
	var s := Basis.from_scale(Vector3.ONE * k)
	if blown:
		hat = Transform3D(s, top)
		_add(into, ["Blower", "SpinBlow", "BlowHat" if turbo else "BlowFilter"], hat)
		_add(into, ["SpinLow"], Transform3D(s, crank - s * Vector3(0, 0, AXLE.z)))
		_belt(into, hat * AXLE, crank, 0.0525 * k, 0.0825 * k, 0.026 * k, 0.005 * k)
	if not turbo:
		return
	# They face the front. The left one is a mirror image, so that both blow up along the engine and not round the outside.
	var fwd := Basis(Vector3.UP, PI * 0.5) * s
	var r := Transform3D(fwd, side)
	var l := Transform3D(fwd, left)
	var tight := _tight(into)
	# Low over the engine: just clear of its top, and up beside the blower when there is one.
	var over := (0.335 if base == "fast" else maxf(top.y + 0.04 * k, side.y + (PORT.y + 0.06) * k)) if not tight else INF
	if tight:
		# No room beside the engine in there: they stand on it, facing the front.
		var f := Basis(Vector3.UP, PI * 0.5) * Basis.from_scale(Vector3.ONE * 0.5)
		r = Transform3D(f, Vector3(0.035, 0.30, -0.255))
		l = Transform3D(f, Vector3(-0.115, 0.30, -0.255))
	# One turbo goes on the right. A second one goes on the left by itself, and each gets its own pipe into the lid.
	var lid: Vector3 = LID["BlowHat" if blown else "Hat"]
	if "tb" in mods:
		_add(into, ["Turbo", "SpinTurbo"], r)
		_valve(into, r, valve(mods), false)
		_pipe(into, r, hat, lid, over, false)
	if "t2" in mods:
		_add(into, ["Turbo" if tight else "TurboLeft", "SpinTurbo"], l)
		_valve(into, l, valve(mods), not tight)
		_pipe(into, l, hat, lid * Vector3(-1, 1, 1), over, not tight)

# How far an engine really sticks out in its middle: right, up, left. Its box counts every hose and fan too.
static var _edges := {}
static func _outside(into: Node3D, base: String, b: AABB, k: float) -> Vector3:
	if _edges.has(base):
		return _edges[base]
	var c := b.get_center()
	var out := Vector3(-INF, -INF, INF)
	for m: MeshInstance3D in into.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null:
			continue
		var x := Transform3D()
		var n: Node = m
		while n and n != into:
			x = (n as Node3D).transform * x
			n = n.get_parent()
		var f := m.mesh.get_faces()
		for i in range(0, f.size(), 3):
			for v: Vector3 in [f[i], f[i + 1], f[i + 2], (f[i] + f[i + 1] + f[i + 2]) / 3.0]:
				v = x * v
				if absf(v.z - c.z) > 0.2 * k:
					continue
				if absf(v.x - c.x) < 0.11 * k:
					out.y = maxf(out.y, v.y)
				if absf(v.y - c.y) < 0.12 * k:
					out.x = maxf(out.x, v.x)
					out.z = minf(out.z, v.x)
	if not is_finite(out.y) or out.y < c.y:
		out.y = b.end.y
	if not is_finite(out.x) or out.x < c.x:
		out.x = b.end.x
	if not is_finite(out.z) or out.z > c.x:
		out.z = b.position.x
	_edges[base] = out
	return out

static func _paint(piece: String, name: String) -> Material:
	var m: Mesh = _parts[piece][0] if pieces().has(piece) else null
	for i in (m.get_surface_count() if m else 0):
		if m.surface_get_material(i) and m.surface_get_material(i).resource_name == name:
			return m.surface_get_material(i)
	return null

static func _made(into: Node3D, name: String, st: SurfaceTool, paint: Material, onto: ArrayMesh = null) -> ArrayMesh:
	var mesh := st.commit(onto)
	mesh.surface_set_material(mesh.get_surface_count() - 1, paint)
	if onto == null:
		var m := MeshInstance3D.new()
		m.name = name
		m.mesh = mesh
		m.set_meta(&"tld_no_wear", true)
		into.add_child(m, true)
	return mesh

# The pipe from a turbo into the lid, close to the engine, with a blue sleeve at each end.
static func _pipe(into: Node3D, turbo: Transform3D, hat: Transform3D, lid: Vector3, over: float, mirror: bool) -> void:
	var a := turbo * (PORT * (Vector3(1, 1, -1) if mirror else Vector3.ONE))
	var up := turbo.basis.y.normalized()
	var b := hat * lid
	var out := (hat.basis * Vector3(signf(lid.x), 0, 0)).normalized()
	var ra := 0.0255 * turbo.basis.x.length()
	var rb := 0.024 * hat.basis.x.length()
	var corners: Array[Vector3] = [a]
	var bend := 2.3 * rb
	var high := b.y - over
	if is_finite(over) and high > bend * 1.6:
		var near := b + out * bend * 1.9
		corners.append(Vector3(a.x, over, a.z))
		corners.append(Vector3(near.x, over, near.z))
		corners.append(near)
	elif b.y - a.y > bend * 0.5:
		corners.append(Vector3(a.x, b.y, a.z))
	else:
		corners.append(a + up * bend)
	corners.append(b - out * 0.01)
	var pts := _round_off(corners, bend)
	var mesh := _made(into, "ChargePipe", _hose(pts, ra, rb), _paint("Turbo", "x_polish"))
	var blue := _paint("Turbo", "x_blue")
	_made(into, "", _hose([a - up * 0.5 * ra, a + up * 0.8 * ra], ra * 1.17, ra * 1.17), blue, mesh)
	_made(into, "", _hose([b + out * 0.008, b + out * (0.008 + 1.3 * rb)], rb * 1.18, rb * 1.18), blue, mesh)

static func _round_off(c: Array[Vector3], bend: float) -> Array[Vector3]:
	var out: Array[Vector3] = [c[0]]
	for i in range(1, c.size() - 1):
		var r := minf(bend, minf(c[i].distance_to(c[i - 1]), c[i].distance_to(c[i + 1])) * 0.48)
		var p := c[i] + (c[i - 1] - c[i]).normalized() * r
		var q := c[i] + (c[i + 1] - c[i]).normalized() * r
		for k in 8:
			var t := k / 7.0
			out.append(p.lerp(c[i], t).lerp(c[i].lerp(q, t), t))
	out.append(c[-1])
	return out

static func _hose(pts: Array[Vector3], ra: float, rb: float) -> SurfaceTool:
	const N := 14
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var u := Vector3.ZERO
	for i in pts.size():
		var d := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		if i == 0:
			u = d.cross(Vector3.FORWARD if absf(d.z) < 0.8 else Vector3.RIGHT).normalized()
		u = (u - d * u.dot(d)).normalized()
		var w := d.cross(u)
		var r := lerpf(ra, rb, float(i) / (pts.size() - 1))
		for q in N:
			var n := u * cos(TAU * q / N) + w * sin(TAU * q / N)
			st.set_normal(n)
			st.set_uv(Vector2(float(q) / N, i))
			st.add_vertex(pts[i] + n * r)
	for i in pts.size() - 1:
		for q in N:
			var e := (q + 1) % N
			for v: int in [i * N + q, (i + 1) * N + e, i * N + e, i * N + q, (i + 1) * N + q, (i + 1) * N + e]:
				st.add_index(v)
	return st

# The belt round the blower's pulley and the one on the crank.
static func _belt(into: Node3D, up: Vector3, low: Vector3, ra: float, rb: float, wide: float, thick: float) -> void:
	var d := maxf(up.y - low.y, 0.02)
	var lean := asin(clampf((rb - ra) / d, -1.0, 1.0))
	var loop: Array[Vector2] = []      # x, y
	var dirs: Array[Vector2] = []
	for i in 13:
		var a := lerpf(lean, PI - lean, i / 12.0)
		dirs.append(Vector2(cos(a), sin(a)))
		loop.append(Vector2(up.x, up.y) + dirs[-1] * ra)
	for i in 17:
		var a := lerpf(PI - lean, TAU + lean, i / 16.0)
		dirs.append(Vector2(cos(a), sin(a)))
		loop.append(Vector2(low.x, low.y) + dirs[-1] * rb)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := loop.size()
	var h := Vector3(0, 0, wide * 0.5)
	for i in n:
		var j := (i + 1) % n
		var a := Vector3(loop[i].x, loop[i].y, up.z)
		var b := Vector3(loop[j].x, loop[j].y, up.z)
		var na := Vector3(dirs[i].x, dirs[i].y, 0)
		var nb := Vector3(dirs[j].x, dirs[j].y, 0)
		var a2 := a + na * thick
		var b2 := b + nb * thick
		_quad(st, [a2 - h, b2 - h, b2 + h, a2 + h], [na, nb, nb, na])
		_quad(st, [a + h, b + h, b - h, a - h], [-na, -nb, -nb, -na])
		_quad(st, [a - h, b - h, b2 - h, a2 - h], [Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD])
		_quad(st, [a2 + h, b2 + h, b + h, a + h], [Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	_made(into, "DriveBelt", st, _paint("Engine", "x_rubber"))

static func _quad(st: SurfaceTool, p: Array, n: Array) -> void:
	for i: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(n[i])
		st.set_uv(Vector2(i % 2, i / 2))
		st.add_vertex(p[i])

static func _tight(n: Node) -> bool:
	while n:
		if n.scene_file_path.ends_with("/peel.tscn"):
			return true
		n = n.get_parent()
	return false

static func sound(file: String, loop: bool) -> AudioStream:
	if not _sounds.has(file):
		if file.ends_with(".ogg"):
			_sounds[file] = AudioStreamOggVorbis.load_from_file(DIR + file) if FileAccess.file_exists(DIR + file) else null
			return _sounds[file]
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
var _whine_fast: AudioStreamPlayer3D
var _loud := 0.0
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
	_reach()
	set_physics_process(true)
	set_process(true)

func more() -> float:
	# How fast it's going for a car like this. Weak ones run out of breath long before the speed they could do.
	var fast := absf(float(car.call("forward_speed")))
	var v := clampf(maxf(fast / maxf(float(car.get("max_speed")) / _taller(), 5.0), (fast - 6.0) / 14.0 * 0.85 if fast < 20.0 else 0.85), 0.0, 1.0)
	var out := float(PUSH.sc) * (1.0 - 0.75 * smoothstep(0.45, 1.05, v)) if "sc" in mods else 0.0
	# The faster it goes, the more air there is to push away.
	out += ((PUSH.tb if "tb" in mods else 0.0) + (PUSH.t2 if "t2" in mods else 0.0)) * spool * (1.0 + 2.6 * smoothstep(0.2, 0.9, v))
	return out + NOS_PUSH * _nos()

# What the extra gear asks for: past the speed the car used to end at, the air takes a lot more to push away.
func air() -> float:
	if not car.has_meta(GEAR):
		return 0.0
	var was := maxf(float(car.get("max_speed")) / _taller(), 3.0)
	return AIR * smoothstep(0.86, 1.02, absf(float(car.call("forward_speed"))) / was)

func _taller() -> float:
	return maxf(float(car.get_meta(GEAR, 1.0)), 1.0)

func _nos() -> float:
	return clampf(float(car.get_meta(NOS, 0.0)), 0.0, 1.0)

var _own := {}               # what the car had before: name: [its own, what we made of it]

# How fast it can go and how high it revs. The game works from the numbers on the car, so they're changed there, and put back.
func _reach() -> void:
	var far := 1.0 + (FAR.tb if "tb" in mods else 0.0) + (FAR.t2 if "t2" in mods else 0.0)
	var revs := 1.0 + (NOS_REVS if _nos() > 0.0 else 0.0)
	for n: String in ["max_speed", "top_speed"]:
		if n in car:
			var now := float(car.get(n))
			var o: Array = _own.get(n, [now, now])
			if now != float(o[1]):
				o[0] = now      # somebody else changed it: that's the car's own now
			var want := float(o[0]) * far * revs * _taller()
			if want != now:
				car.set(n, want)
				want = float(car.get(n))
			o[1] = want
			_own[n] = o
	var works: Variant = car.get("works")
	if works == null or not is_instance_valid(works):
		return
	_swap(works, "engine_info", [["max_rpm", revs]])
	var gear := TALL if car.has_meta(GEAR) else 1.0
	_swap(works, "base", [["diff", 1.0 / far], ["gears", gear], ["shift", revs * _early(works, gear), _own_of("engine_info", "max_rpm", works)]])      # it changes gear later too
	var b: Variant = works.get("base")
	if not is_same(b, _counted):
		_counted = b
		_gears = (works.call("forward_ratios") as Array).size() if b is Dictionary and works.has_method("forward_ratios") else 0
	if _gears > 0 and car.get("gear") is int and int(car.get("gear")) > _gears:
		car.set("gear", _gears)      # it came from a player whose car has one more

var _lazy := 0.0
var _counted: Variant = null
var _gears := 0
var _when := []              # what the next number was worked out for
var _early_k := 1.0
var _speeds := []            # the gears it had: [how short, where it used to change up out of it]

# Some change up so late that they'd never get to the last gear. With the extra one, every car is in it before the speed it used to end at.
func _early(works: Object, gear: float) -> float:
	if gear == 1.0 or not car.has_method("_gearing"):
		return 1.0
	var o: Array = _own.get("max_speed", [])
	var had: Dictionary = (_own.get("base", [null, null, {}]) as Array)[2]
	var now := [o[0] if o else 0.0, _own_of("engine_info", "max_rpm", works), had.get("gears"), car.get("_wheel_r"), _plain("_base_power"), _plain("_base_force")]
	if now == _when:
		return _early_k
	_when = now
	_early_k = 1.0
	_speeds = []
	var ratios: Array = []
	for g: Variant in _own_of("base", "gears", works) if _own_of("base", "gears", works) is Array else []:
		if float(g[0]) > 0.0:
			ratios.append(float(g[0]))
	var sh: Variant = _own_of("base", "shift", works)
	var up := float(sh[1]) if sh is Array and float(sh[1]) > 0.0 else float(now[1]) * 0.65
	var diff := float(had.get("diff")) if had.get("diff") != null else float((car.call("_gearing") as Dictionary).diff)
	if ratios.is_empty() or up <= 0.0 or float(now[0]) <= 0.0:
		return 1.0
	var at := up / maxf(float(ratios[-1]) * diff, 0.01) * TAU * maxf(float(car.get("_wheel_r")), 0.1) / 60.0
	for r: float in ratios:
		_speeds.append([r, up / maxf(r * diff, 0.01) * TAU * maxf(float(car.get("_wheel_r")), 0.1) / 60.0])
	_early_k = clampf(minf(0.84 * float(now[0]), 0.86 * _ends_at(ratios)) / maxf(at, 0.1), 0.5, 1.0)
	# These end just before they'd change up.
	if _plain("_base_power") <= 0.0:
		_early_k = minf(_early_k, 0.92)
	return _early_k

# For an engine without a power of its own the game pulls less in a higher gear. These change up sooner than they used to, and into one
# gear more: neither is to make them weaker. This is what they're missing against the gear they would have been in.
func _as_before() -> float:
	var g := int(car.get("gear"))
	if g < 2 or _speeds.is_empty():
		return 1.0
	var was := mini(g, _speeds.size())
	if car.get("by_hand") != true:
		var v := absf(float(car.call("forward_speed")))
		while was > 1 and v < float(_speeds[was - 2][1]):
			was -= 1
	return pow(maxf(float(_speeds[was - 1][0]) / (float(_speeds[g - 1][0]) if g <= _speeds.size() else float(_speeds[-1][0]) * TALL), 1.0), 0.8)

# How strong the engine is without anything we add.
func _plain(what: String) -> float:
	var now: Variant = car.get(what)
	if not now is float:
		return 0.0
	var set_ := _set_force if what == "_base_force" else _set_power
	return (_force if what == "_base_force" else _power) if _set_force >= 0.0 and is_equal_approx(now, set_) else float(now)

# Where the air holds it, for the ones that never get to the speed they're made for.
func _ends_at(ratios: Array) -> float:
	var force := _plain("_base_force")
	var power := _plain("_base_power")
	if force <= 0.0 or not car.get("wheels") is Array:
		return INF
	if power <= 0.0 and ratios.size() > 1:
		force *= pow(clampf(float(ratios[-1]) / maxf(float(ratios[0]), 0.01), 0.05, 1.0), 0.8)
	var n := (car.get("wheels") as Array).size()
	var lo := 1.0
	var hi := 150.0
	for i in 24:
		var v := (lo + hi) * 0.5
		var pull := minf(force, power / v) if power > 0.0 else force
		pull *= clampf(1.0 - v / maxf(float(car.get("top_speed")), 1.0), 0.0, 1.0)
		if pull > n * v * float(car.get("rolling_resistance")) + float(car.get("mass")) * 9.8 * float(car.get("rolling_coef")) + v * v * float(car.get("air_drag")):
			lo = v
		else:
			hi = v
	return lo

# A number as the car has it without us.
func _own_of(what: String, key: String, works: Object) -> Variant:
	var o: Array = _own.get(what, [])
	var d: Variant = works.get(what)
	if o.size() > 2 and is_same(d, o[0]) and (o[2] as Dictionary).get(key) != null and not _redone(o, key):
		return o[2][key]
	return (d as Dictionary).get(key) if d is Dictionary else null

# Written again by the car itself, in the copy that's ours. The Peel does that with every other engine.
static func _redone(o: Array, key: String) -> bool:
	return o.size() > 3 and (o[3] as Dictionary).has(key) and not is_same(o[0].get(key), o[3][key])

# The game shares these lists between all cars of a kind, so this one gets a copy with its own numbers in it.
func _swap(works: Object, what: String, change: Array) -> void:
	var now: Variant = works.get(what)
	if not now is Dictionary:
		return
	var o: Array = _own.get(what, [])
	var ours := not o.is_empty() and is_same(now, o[0])
	var plain := change.all(func(c: Array) -> bool: return float(c[1]) == 1.0)
	var again: Array = change.filter(func(c: Array) -> bool: return ours and _redone(o, c[0]))
	if ours and o[1] == change and again.is_empty() or not ours and plain:
		return
	var d := (now as Dictionary) if ours else (now as Dictionary).duplicate()
	var had: Dictionary = o[2] if ours else {}
	var made := {}
	for c: Array in again:
		had.erase(c[0])
	for c: Array in change:
		var key := str(c[0])
		var k := float(c[1])
		if not had.has(key):
			had[key] = d.get(key)
			if key == "diff" and float(d.get(key, 0.0)) <= 0.0 and car.has_method("_gearing"):
				had[key] = (car.call("_gearing") as Dictionary).diff      # it's written somewhere else for some cars
		if key == "gears":
			if had[key] is Array and not (had[key] as Array).is_empty():
				d[key] = (had[key] as Array).duplicate()
				if k != 1.0:
					d[key].append([float(had[key][-1][0]) * k, "", ""])
		elif key == "shift" and k != 1.0 and (not had[key] is Array or float(had[key][1]) <= 0.0) and c[2] != null:
			d[key] = [float(c[2]) * 0.45 * k, float(c[2]) * 0.65 * k]         # what the game does when nothing's written
		elif had[key] is Array:
			d[key] = (had[key] as Array).map(func(v: Variant) -> float: return float(v) * k)
		elif had[key] != null:
			d[key] = float(had[key]) * k
		if d.get(key) is Array:
			made[key] = d[key]
	works.set(what, d)
	_own[what] = [d, change, had, made]
	_counted = null

func _physics_process(dt: float) -> void:
	# Standing around with nobody at the wheel: twice a second is enough.
	_lazy = _lazy - dt if car.get("engine_on") != true and (car as RigidBody3D).sleeping else 0.0
	if _lazy > 0.0:
		return
	_lazy = 0.5
	_reach()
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
	var push := air()
	if nowp <= 0.0 and car.has_meta(GEAR) and _gears > 1:
		push = (1.0 + push) * _as_before() - 1.0
	if mods.is_empty() and _nos() <= 0.0 and push <= 0.0:
		if _set_force >= 0.0:
			car.set(f, _force)
			car.set(p, _power)
			_set_force = -1.0
			_set_power = -1.0
		return
	var k := (1.0 + more()) * (1.0 + push)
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
	var rpm := revs()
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
	_fire(runs and turbos > 0 and gas > 0.6, rpm, turbos)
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

# The starter car doesn't count its revs, only how it sounds.
func revs() -> float:
	if car.get("rpm") != null:
		return float(car.get("rpm"))
	var s := car.get_node_or_null(^"Sounds")
	return float(s.get("_rev_s")) * 5500.0 if s and s.get("_rev_s") != null else 0.0

# How high it can rev right now. In neutral the game stops short of the red.
func limit() -> float:
	var info: Variant = (car.get("works") as Object).get("engine_info") if car.get("works") != null else null
	var top := float((info as Dictionary).get("max_rpm", 5500.0)) if info is Dictionary else 5500.0
	var idle := float((info as Dictionary).get("idle_rpm", 800.0)) if info is Dictionary else 0.0
	var hand := bool(car.get("by_hand") == true)
	var shift: Variant = car.get("shift")
	var free: bool = int(car.get("gear")) == 0 or shift != null and float(shift.get("clutch")) > 0.5
	if car.get("rpm") == null:
		return top * (0.84 if hand and free or float(car.call("rev_shown")) > 0.0 else 0.97)
	if free or float(car.get("rev_input")) > 0.0 and not hand:
		return (idle + (top - idle) * (0.85 if hand else 0.5)) * 0.97
	return top * 0.965

var _flames: Node3D
var _on := false
var _burst := 0.0
var _gear := 0
func _fire(gas: bool, rpm: float, turbos: int) -> void:
	var top := limit()
	# An automatic never lets it scream: there it spits when it changes up, and when the car can't go any faster.
	var g := int(car.get("gear")) if car.get("gear") != null else 0
	if g > _gear and _gear > 0 and gas and spool > 0.4 and car.get("by_hand") != true:
		_burst = 0.24
	_gear = g
	_burst -= get_process_delta_time()
	var flat_out := float(car.call("forward_speed")) > float(car.get("max_speed")) * (0.94 if _on else 0.965)
	_on = gas and (rpm > top * (0.9 if _on else 1.0) or flat_out or _burst > 0.0)
	if not _on:
		if is_instance_valid(_flames):
			_flames.set("hot", false)
		return
	if not is_instance_valid(_flames):
		_flames = Node3D.new()
		_flames.name = "Flames"
		_flames.set_script(load(DIR + "flames.gd"))
		_flames.set("car", car)
		add_child(_flames)
	_flames.set("big", 1.0 if turbos == 1 else 1.3)
	_flames.set("hot", true)
	# The limiter cuts the spark for a moment every time, and you hear the revs bounce.
	if int(_flames.get("banged")) > 0:
		_flames.set("banged", 0)
		if car.get("_remote") != true and car.get("rpm") != null:
			car.set("rpm", rpm - top * randf_range(0.02, 0.05))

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
		# Two pieces of a real one, a slow and a fast one, blended by how fast it turns. It hangs on a belt, so it follows the engine.
		if not is_instance_valid(_whine):
			_whine = _speaker("whine_low.wav", true, 6.0)
			_whine_fast = _speaker("whine_high.wav", true, 6.0)
		var hz := 800.0 * clampf(0.06 + r * 0.70, 0.15, 0.95)
		var h := smoothstep(430.0, 560.0, hz)
		var loud := clampf(0.04 + r * 0.22 + gas * r * 0.85, 0.0, 1.0)       # off the gas the air goes round and it's nearly quiet
		_loud = lerpf(_loud, loud, 0.18)
		for a: Array in [[_whine, 600.0, cos(h * PI * 0.5)], [_whine_fast, 700.0, sin(h * PI * 0.5)]]:
			var s := a[0] as AudioStreamPlayer3D
			if s.stream == null:
				continue
			s.pitch_scale = hz / float(a[1])
			s.volume_db = linear_to_db(maxf(_loud * float(a[2]), 0.0001)) - 3.0
			if not s.playing:
				s.play()
	else:
		for s: Variant in [_whine, _whine_fast]:
			if is_instance_valid(s) and s.playing:
				s.stop()

# Each valve has its own sound in three versions. Without one the air slams back through the turbo: stu-tu-tu-tu,
# with the turbo's squeal in front. A short push on the gas only gives a short one.
var _last_blow := 0
func _blow_off(k: float) -> void:
	if not is_instance_valid(_blow):
		_blow = _speaker("", false, 12.0)
		_blow.max_db = 6.0
	var n := valve(mods)
	_last_blow = (_last_blow + randi_range(0, 1)) % 3 + 1
	_blow.stream = sound("valve%d_%d.ogg" % [n, _last_blow] if n > 0 else "flutter_%s%d.ogg" % ["short" if k < 0.55 else "mid" if k < 0.85 else "long", 1 + _last_blow % 2], false)
	if _blow.stream == null:
		return
	_blow.pitch_scale = randf_range(0.97, 1.05)
	_blow.volume_db = lerpf(-4.0, 5.0, clampf(k, 0.0, 1.0))
	_blow.play()

func _quiet() -> void:
	spool = 0.0
	_on = false
	if is_instance_valid(_flames):
		_flames.set("hot", false)
	for s: Variant in [_whine, _whine_fast]:
		if is_instance_valid(s) and s.playing:
			s.stop()
