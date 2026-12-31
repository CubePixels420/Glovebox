extends Node
# Sits on every car and knows how sandy it is. The game that moves the car works it out, everybody else hears it. Saved with the car.

const Look := preload("skin.gd")
const FAR := 80.0
const SMALL := 32.0
const SKIN := "GloveboxSandSkin"
# Not outside, whatever they're called and however they're painted.
const IN_WORDS := ["seat", "carpet", "cockpit", "interior", "floor", "steering", "pedal", "handbrake", "dash", "bodyin", "ashtray", "wiper", "glass", "windsc", "window", "roller", "handle", "mirror", "radiator", "muffler"]
const IN_PIECES := ["engine", "coolant", "radio", "kmh", "visor", "glovebox", "battery", "tank"]
const SOFT := ["karpit", "huzat", "coloredleather", "fabric", "carpet", "vinyl", "wood", "laminate", "lino", "curtain", "enamel", "beige", "ceiling", "interior"]
# The rest of the big pieces, by name: lights, springs and what else isn't bodywork.
const NOT_BODY := ["index", "light", "lamp", "lens", "lining", "marker", "seal", "gomb", "tarto", "tartó", "rugo", "transmission", "icosphere", "rubber", "ruber", "exhaust", "brake", "reverse", "keret", "sash", "chrome line"]
const GROUND := { "sand": 1.0, "dirt": 0.6, "mud": 0.6, "gravel": 0.35, "grass": 0.12, "rock": 0.1 }
const NAMES := ["wheels", "sides", "back", "film"]

var car: Node3D
var mod: Node
var wheels := 0.0            # each from 0 to 1
var sides := 0.0
var back := 0.0
var film := 0.0
var tyres := 0.0
var _skin: ShaderMaterial
var _round: ShaderMaterial
var _on: Array = []          # [mesh, our own mesh on it or null]
var _look_t := 0.0
var _shown := ""
var _until := 0
var _small := false
var _bare := true
var _like := 0               # how the car was put together the last time
var _full := 0.0

func _enter_tree() -> void:
	add_to_group(&"saveable")
	add_to_group(&"net_sync")

func all() -> Array:
	return [wheels, sides, back, film, tyres]

func most() -> float:
	return maxf(maxf(wheels, tyres), maxf(sides, maxf(back, film)))

# ---------- how it gets there ----------

# dt seconds of driving. Called a few times a second, and only where the car is moved.
func drive(dt: float, storm: float, rain: float) -> void:
	var v := car as RigidBody3D
	var speed := v.linear_velocity.length() if v and not v.freeze else 0.0
	var on := 0.0
	var spin := 0.0
	var n := 0
	var road := 0
	for w: Variant in car.get("wheels"):
		if not is_instance_valid(w) or w.get("mounted") == false:
			continue
		n += 1
		if w.get("contact") != true:
			continue
		var g := float(GROUND.get(str(w.get("surface")), 0.0))
		on += g
		road += int(g == 0.0)
		spin += g * clampf(float(w.get("wheelspin")) if w.get("wheelspin") != null else 0.0, 0.0, 1.5)
	if n > 0:
		on /= n
		spin /= n
	var fast: float = mod.pace
	if car.has_meta(&"in_lake"):
		wash("wheels", dt / 14.0)
		wash("sides", dt / 18.0)
		wash("back", dt / 25.0)
		tyres = move_toward(tyres, 0.0, dt / 8.0)
	elif on > 0.0 and (speed > 0.6 or spin > 0.1):
		# Metres in the sand. Faster throws up more, and wheels that spin dig.
		var m := (speed * dt * clampf(0.55 + speed / 22.0, 0.6, 1.7) * on + spin * 9.0 * dt) * fast
		wheels += (1.0 - wheels) * (1.0 - exp(-m / 900.0))
		tyres += (1.0 - tyres) * (1.0 - exp(-m / 140.0))
		var lift := smoothstep(2.0, 14.0, speed)          # at walking pace it stays down
		sides += (1.0 - sides) * (1.0 - exp(-m * lift / 2300.0))
		back += (1.0 - back) * (1.0 - exp(-m * lift / 1700.0))
		film += (0.75 - minf(film, 0.75)) * (1.0 - exp(-m * lift / 14000.0))
	elif road > 0 and speed > 1.0:
		# On the road the wheels throw it off: the tyres first, then the rims and the arches. The faster they turn, the more of it.
		var m := speed * dt * clampf(0.5 + speed / 20.0, 0.5, 2.0)
		tyres *= exp(-m / 130.0)
		wheels *= exp(-m / 550.0)
		if wheels < 0.02:
			wheels = 0.0
		if tyres < 0.02:
			tyres = 0.0
		film *= exp(-smoothstep(16.0, 45.0, speed) * dt / 1500.0)
	if storm > 0.05 and not mod.under_roof(car):
		var s := storm * dt * fast
		film += (1.0 - film) * (1.0 - exp(-s / 170.0))
		sides += (0.7 - minf(sides, 0.7)) * (1.0 - exp(-s / 260.0))
		back += (0.6 - minf(back, 0.6)) * (1.0 - exp(-s / 300.0))
	if rain > 0.02 and not mod.under_roof(car):
		wash("film", dt * rain / 90.0)
		wash("sides", dt * rain / 210.0)
		wash("back", dt * rain / 170.0)
		wash("wheels", dt * rain / 420.0)       # it doesn't get in there well
		tyres = move_toward(tyres, 0.0, dt * rain / 120.0)

func wash(what: String, by: float) -> void:
	set(what, maxf(float(get(what)) - by, 0.0))

# ---------- a sponge ----------

# Rubbing in one place cleans that part of the car.
func rub(at: Vector3, by: float) -> void:
	var what := part_at(at)
	_rubbed(what, by)
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		_rubbed.rpc(what, by)

@rpc("any_peer", "call_remote", "reliable")
func _rubbed(what: String, by: float) -> void:
	if not what in NAMES or not is_finite(by) or by < 0.0:
		return
	by = minf(by, 1.0)
	_until = Time.get_ticks_msec() + 700
	wash(what, by)
	if what == "wheels":
		tyres = maxf(tyres - by, 0.0)
	if what != "film":
		wash("film", by * 0.3)

func part_at(at: Vector3) -> String:
	var p := car.global_transform.affine_inverse() * at
	for w: Variant in car.get("wheels"):
		if is_instance_valid(w) and wheels > 0.02:
			var d: Vector3 = p - (w as Node3D).position
			if Vector2(d.y, d.z).length() < float(w.get("radius")) * 1.75 and absf(d.x) < 0.6:
				return "wheels"
	var b: AABB = car.get("_body_box")
	var h := (p.y - b.position.y) / maxf(b.size.y, 0.1)
	var what := "film"
	if p.z > b.end.z - 0.45 and h < 0.85:
		what = "back"
	elif h < 0.42 or h < 0.65 and absf(p.x) > b.size.x * 0.4:
		what = "sides"
	if float(get(what)) < 0.01:             # then whatever is left there
		for o: String in ["film", "sides", "back", "wheels"]:
			if float(get(o)) > 0.01:
				return o
	return what

func clean() -> void:
	for n: String in NAMES:
		set(n, 0.0)
	tyres = 0.0
	_until = Time.get_ticks_msec() + 700

# ---------- what you see ----------

# Now and then: which pieces are outside now, because doors come off and other wheels go on.
func show_it(near: bool, dt: float, away := 0.0) -> void:
	_look_t -= dt
	if (away > SMALL) != _small:         # from further off only the big pieces
		_small = away > SMALL
		_look_t = minf(_look_t, 0.0)
	if not near or most() < 0.012 or not mod.on:
		_bare = true
		if not _on.is_empty():
			bare()
		if near and _look_t <= 0.0:
			_look_t = 3.0
			var like := _built()
			if like != _like:
				_like = like
				_strangers()
		return
	if _bare:                            # the first sand shows at once
		_bare = false
		_look_t = 0.0
	_full -= dt
	if _look_t <= 0.0:
		_look_t = 2.0
		var like := _built()             # going through a whole camper takes a few milliseconds
		if like != _like or _full <= 0.0 or _on.is_empty():
			_like = like
			_full = 45.0
			_strangers()
			_dress()
			_like = _built()
	var now := "%.2f %.2f %.2f %.2f %.2f" % all()
	if now != _shown and _skin:
		_shown = now
		_skin.set_shader_parameter(&"much", Vector4(wheels, sides, back, film))
		_round.set_shader_parameter(&"rim", wheels * 0.9)
		_round.set_shader_parameter(&"tyre", tyres)

func _built() -> int:
	var l := [car.get_child_count(), _small]
	for k: String in ["wheels", "mounts", "openings"]:
		for w: Variant in car.get(k) if car.get(k) is Array else []:
			if is_instance_valid(w):
				l.append_array([w.get("mounted"), (w as Node).get_child_count()])
	for q: Array in _on:
		if is_instance_valid(q[0]):
			l.append_array([(q[0] as Node).get_child_count(), q[0].mesh, q[0].material_overlay != null])
	return l.hash()

func bare() -> void:
	for q: Array in _on:
		_off(q)
	_on.clear()
	_shown = ""
	_look_t = 0.0

# A door or a wheel that was on another car brings that one's sand along. Here it gets this car's.
func _strangers() -> void:
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if m.material_overlay and m.material_overlay.has_meta(&"glovebox_sand") and not m.material_overlay in [_skin, _round]:
			m.material_overlay = null
		elif str(m.name).begins_with(SKIN) and not m.material_override in [_skin, _round]:
			m.queue_free()

func _off(q: Array) -> void:
	if is_instance_valid(q[1]):
		q[1].queue_free()
	elif is_instance_valid(q[0]) and q[0].material_overlay in [_skin, _round]:
		q[0].material_overlay = null

func _dress() -> void:
	if _skin == null:
		var odd := fposmod(float(str(car.name).hash() % 1000) / 137.0, 7.0)
		_skin = Look.made(false, odd)
		_round = Look.made(true, odd)
	var box: AABB = car.get("_body_box")
	if box.size.z < 0.3:
		return
	_skin.set_shader_parameter(&"low", box.position)
	_skin.set_shader_parameter(&"high", box.end)
	var ws := PackedVector4Array()
	for w: Variant in car.get("wheels"):
		if is_instance_valid(w) and ws.size() < 6:
			var at: Vector3 = (w as Node3D).position
			ws.append(Vector4(at.x, at.y, at.z, float(w.get("radius"))))
	_skin.set_shader_parameter(&"count", ws.size())
	while ws.size() < 6:
		ws.append(Vector4.ZERO)
	_skin.set_shader_parameter(&"wheels", ws)
	# Only this frame's list stays.
	var had := {}
	for q: Array in _on:
		if is_instance_valid(q[0]):
			had[q[0]] = q
	var now: Array = []
	for e: Array in _outside(box):
		var mi: MeshInstance3D = e[0]
		var q: Array = had.get(mi, [])
		if not q.is_empty() and q[2] == mi.mesh and q[3] == e[1] and (is_instance_valid(q[1]) or mi.material_overlay in [_skin, _round]):
			had.erase(mi)
			now.append(q)
			continue
		q = [mi, null, mi.mesh, e[1]]
		var mat := _round if e[2] is VehicleWheel else _skin
		var on := mi
		if not (e[1] as PackedInt32Array).is_empty():
			var cut := Look.only(mi.mesh, e[1])
			if cut == null:
				continue
			on = MeshInstance3D.new()
			on.name = SKIN
			on.mesh = cut
			on.material_override = mat
			on.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			on.set_meta(&"tld_no_wear", true)
			on.visibility_range_end = FAR
			mi.add_child(on)
			q[1] = on
		elif mi.material_overlay == null or mi.material_overlay.has_meta(&"glovebox_sand"):
			mi.material_overlay = mat
		else:
			continue             # something else is on it, a flash or a glow
		mat.set_meta(&"glovebox_sand", true)
		var t: Transform3D
		if e[2] is VehicleWheel:
			t = _under(mi, e[2])
			on.set_instance_shader_parameter(&"radius", float(e[2].get("radius")))
			on.set_instance_shader_parameter(&"rubber", e[3])
		else:
			t = _under(mi, car)
		on.set_instance_shader_parameter(&"rx", Vector4(t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x))
		on.set_instance_shader_parameter(&"ry", Vector4(t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y))
		on.set_instance_shader_parameter(&"rz", Vector4(t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z))
		now.append(q)
	for q: Array in had.values():
		_off(q)
	_on = now

# From a mesh up to the car, or to the wheel it turns with, with every door shut.
func _under(n: Node3D, top: Node) -> Transform3D:
	var t := Transform3D()
	var p: Node = n
	while p and p != top:
		if p is Node3D:
			t = ((p.get("base") as Transform3D) if p is VehicleOpening else (p as Node3D).transform) * t
		p = p.get_parent()
	return t

# Everything outside: [mesh, the surfaces that count or none for all of them, its wheel or null, 1 for rubber].
func _outside(box: AABB) -> Array:
	var P := load("res://addons/tld_items/tld_paintwork.gd") as GDScript
	var cond: Variant = car.get("_cond")
	if P == null or not cond is Dictionary:
		return []
	var got := {}
	for piece: String in cond:
		var low := piece.to_lower()
		var wheel: Node = null
		if piece.contains(":"):
			wheel = car.get_node_or_null(NodePath(piece.get_slice(":", 0)))
		elif IN_PIECES.any(func(w: String) -> bool: return low.contains(w)) and not low.contains("spoiler"):
			continue
		var outer := low.contains("bumper") or low.contains("headlight") or low.contains("spoiler") or low.contains("fender")
		for s: Array in cond[piece]:
			var mi := s[0] as MeshInstance3D if is_instance_valid(s[0]) else null
			if mi == null or mi.mesh == null or not mi.is_inside_tree() or mi.skin != null or int(s[1]) >= mi.mesh.get_surface_count():
				continue
			var kind := str(s[2])
			if wheel is VehicleWheel:
				if not got.has(mi):
					got[mi] = [mi, [], wheel, 1.0 if piece.ends_with(":tyre") else 0.0]
				continue
			var nm := str(mi.name).to_lower()
			if not outer:
				if IN_WORDS.any(func(w: String) -> bool: return nm.contains(w)) or SOFT.any(func(w: String) -> bool: return kind.contains(w)) or kind == "leather":
					continue
				if not P.call("is_paint", s) and not kind.contains("csik") and not kind.contains("metal") and not kind.contains("paint") and not kind.contains("chrome") and not kind.contains("alu") and not kind.contains("rubber") and not kind.contains("plastic") and not kind.contains("tyre"):
					continue
				var b := _under(mi, car) * mi.get_aabb()
				if maxf(absf(b.position.x), absf(b.end.x)) < box.size.x * 0.5 * 0.84 and b.end.z < box.end.z - 0.3 and b.position.z > box.position.z + 0.3 and b.end.y < box.end.y - box.size.y * 0.1:
					continue
			if not got.has(mi):
				got[mi] = [mi, [], null, 0.0]
			if mi.mesh.get_surface_count() > 1 and not (got[mi][1] as Array).has(int(s[1])):
				(got[mi][1] as Array).append(int(s[1]))
	_unlisted(got)
	var out: Array = []
	for mi: MeshInstance3D in got:
		got[mi][1] = PackedInt32Array(got[mi][1])
		var size := (_under(mi, got[mi][2] if got[mi][2] else car) * mi.get_aabb()).size
		if maxf(size.x, maxf(size.y, size.z)) < (0.7 if _small and got[mi][3] < 0.5 else 0.45 if _small else 0.2):
			continue
		out.append(got[mi])
		# Another mod's paint lies over the car's own, so the sand goes on that as well.
		for c in mi.get_children():
			if c is MeshInstance3D and str(c.name).begins_with("Glovebox") and not str(c.name).contains("Sand") and not str(c.name).contains("Banner") and (c as MeshInstance3D).mesh:
				out.append([c, PackedInt32Array(), null, 0.0])
	var sp := car.get_node_or_null(^"GloveboxSpoiler")
	if sp and sp.get("mounted") == true:
		for c: MeshInstance3D in sp.find_children("*", "MeshInstance3D", true, false):
			if c.mesh and str(c.name) != SKIN:
				out.append([c, PackedInt32Array(), null, 0.0])
	return out

# Some cars don't list their wheels and doors with what wears.
func _unlisted(got: Dictionary) -> void:
	for w: Variant in car.get("wheels"):
		if not is_instance_valid(w) or w.get("mounted") == false or got.values().any(func(e: Array) -> bool: return e[2] == w):
			continue
		for m: MeshInstance3D in (w as Node).find_children("*", "MeshInstance3D", true, false):
			if m.mesh and m.skin == null and m.is_visible_in_tree() and not str(m.name).begins_with(SKIN):
				var nm := str(m.name).to_lower()
				got[m] = [m, [], w, 1.0 if nm.contains("tyre") or nm.contains("gumi") or nm.contains("tire") else 0.0]
	for o: Variant in car.get("mounts") if car.get("mounts") is Array else []:
		if is_instance_valid(o) and str(o.name).to_lower().contains("bumper") and o.get("mounted") == true:
			for m: MeshInstance3D in (o as Node).find_children("*", "MeshInstance3D", true, false):
				if m.mesh and m.skin == null and m.is_visible_in_tree() and not got.has(m) and not str(m.name).begins_with(SKIN):
					got[m] = [m, [], null, 0.0]
	for o: Variant in car.get("openings") if car.get("openings") is Array else []:
		if not is_instance_valid(o) or o.get("mounted") == false:
			continue
		var n := str(o.name).to_lower()
		if not (n.contains("door") or n.contains("dr") or n.contains("hood") or n.contains("trunk") or n.contains("gate") or n.contains("hatch")):
			continue
		var kids: Array = (o as Node).get_children().filter(func(c: Node) -> bool: return c is MeshInstance3D and (c as MeshInstance3D).mesh != null)
		if kids.any(func(c: Node) -> bool: return got.has(c)):
			continue
		var big: MeshInstance3D = null
		for m: MeshInstance3D in kids:
			if big == null or m.get_aabb().size.length() > big.get_aabb().size.length():
				big = m
		if big:
			var some := []
			for i in big.mesh.get_surface_count():
				if not _clear(big.get_active_material(i)):
					some.append(i)
			if not some.is_empty():
				got[big] = [big, some if some.size() < big.mesh.get_surface_count() else [], null, 0.0]

	# And bodywork that's in neither list, like the bed of a truck or a trailer.
	var box: AABB = car.get("_body_box")
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.skin != null or got.has(m) or not m.is_visible_in_tree() or str(m.name).begins_with("Glovebox"):
			continue
		if (m.global_transform.basis.get_scale() * m.get_aabb().size).length() < 1.0:
			continue
		var nm := str(m.name).to_lower()
		if IN_WORDS.any(func(w: String) -> bool: return nm.contains(w)) or NOT_BODY.any(func(w: String) -> bool: return nm.contains(w)):
			continue
		var b := _under(m, car) * m.get_aabb()
		if b.size.length() < 1.0 or maxf(absf(b.position.x), absf(b.end.x)) < box.size.x * 0.42 or _loose(m):
			continue
		var some := []
		for i in m.mesh.get_surface_count():
			var mat := m.get_active_material(i)
			var kind := (mat.resource_path.get_file() + mat.resource_name).to_lower() if mat else ""
			if not _clear(mat) and (nm.contains("top") or not SOFT.any(func(w: String) -> bool: return w != "wood" and kind.contains(w))):
				some.append(i)
		if not some.is_empty():
			got[m] = [m, some if some.size() < m.mesh.get_surface_count() else [], null, 0.0]

# On something of its own: a wheel, a thing lying in the car, somebody sitting in it, another mod's part.
func _loose(m: Node) -> bool:
	var p := m
	while p and p != car:
		if p is VehicleWheel or p is CollisionObject3D and not p is VehicleOpening or str(p.name).begins_with("Glovebox"):
			return true
		p = p.get_parent()
	return false

static func _clear(m: Material) -> bool:
	return m is BaseMaterial3D and (m as BaseMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_ALPHA or m != null and (m.resource_path.get_file().begins_with("glass") or m.resource_name.contains("glass"))

# ---------- for the save and for the others ----------

func save_data() -> Dictionary:
	return {} if most() < 0.005 else { sand = all().map(func(x: float) -> float: return snappedf(x, 0.001)) }

func load_data(d: Dictionary) -> void:
	_take(d.get("sand", [0.0, 0.0, 0.0, 0.0, 0.0]))

func get_net_state() -> Array:
	return all().map(func(x: float) -> float: return snappedf(x, 0.01))

func apply_net_state(state: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() >= _until:
		_take(state)

func _take(v: Variant) -> void:
	if not v is Array or (v as Array).size() < 5 or not (v as Array).all(func(x: Variant) -> bool: return (x is float or x is int) and is_finite(float(x))):
		return
	wheels = clampf(v[0], 0.0, 1.0)
	sides = clampf(v[1], 0.0, 1.0)
	back = clampf(v[2], 0.0, 1.0)
	film = clampf(v[3], 0.0, 1.0)
	tyres = clampf(v[4], 0.0, 1.0)
