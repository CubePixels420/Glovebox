extends Node3D
# One of these is on every car. It holds the tubes under the sills and the lamps in the wheel arches, once somebody fits
# them, and shares and saves what they're set to.

const MODES := ["STEADY", "BREATHE", "FLASH", "RAINBOW"]
const WHAT := ["BOTH", "UNDERGLOW", "ROCK LIGHTS"]
const NAMES := ["RED", "RED", "ORANGE", "ORANGE", "YELLOW", "LIME", "LIME", "GREEN", "GREEN", "GREEN", "MINT", "MINT", "CYAN", "SKY", "SKY", "BLUE", "BLUE", "BLUE", "PURPLE", "PURPLE", "PINK", "PINK", "PINK", "RED"]
const WHITE := 24
const FAR := 45.0

var car: RigidBody3D
var fitted := false
var on := false
var mode := 0
var what := 0
var hue := 13
var _until := 0
var _under: Array[SpotLight3D] = []
var _rock: Array[SpotLight3D] = []
var _tube: StandardMaterial3D       # shared by this car's tubes
var _puck: StandardMaterial3D
var _built := false
var _t := 0.0
static var _case: StandardMaterial3D

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	car = get_parent()
	set_process(false)

# ---------- what the remote and the menu do ----------

func fit(yes: bool) -> void:
	_claim()
	fitted = yes
	on = yes
	_changed()

func toggle() -> void:
	_claim()
	on = not on
	_changed()

func turn(by: int) -> void:
	_claim()
	hue = posmod(hue + by, 25)
	_changed()

func next_mode() -> void:
	_claim()
	mode = (mode + 1) % MODES.size()
	_changed()

func next_what() -> void:
	_claim()
	what = (what + 1) % WHAT.size()
	_changed()

func colour_name() -> String:
	return "RAINBOW" if mode == 3 else "WHITE" if hue == WHITE else NAMES[hue]

static func colour(h: int) -> Color:
	return Color(1.0, 0.95, 0.88) if h == WHITE else Color.from_hsv(h / 24.0, 1.0, 1.0)

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

# ---------- sharing and saving ----------

func get_net_state() -> Array:
	return [fitted, on, mode, what, hue]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() >= _until:
		_take(s)

func save_data() -> Dictionary:
	return { glow = [1 if fitted else 0, 1 if on else 0, mode, what, hue] } if fitted else {}

func load_data(d: Dictionary) -> void:
	var s: Variant = d.get("glow", [])
	if s is Array:
		_take(s)

func _take(s: Array) -> void:
	if s.size() < 5:
		return
	for v in s:
		if not (v is bool or v is int or v is float):
			return
	var was := get_net_state()
	fitted = bool(s[0])
	on = bool(s[1])
	mode = clampi(int(s[2]), 0, MODES.size() - 1)
	what = clampi(int(s[3]), 0, WHAT.size() - 1)
	hue = clampi(int(s[4]), 0, WHITE)
	if was != get_net_state():
		_changed()

# ---------- light ----------

func _changed() -> void:
	if fitted and not _built:
		_build()
	for c in get_children():
		if c is MeshInstance3D:
			c.visible = fitted
	set_process(fitted)
	_shine()

func _process(dt: float) -> void:
	_t += dt
	_shine()

func _shine() -> void:
	if not _built:
		return
	var lit := fitted and on and (not car.has_method("has_battery") or bool(car.call("has_battery")))
	var c := colour(hue)
	var k := 1.0
	match mode:
		1: k = 0.12 + 0.88 * (0.5 - 0.5 * cos(_t * 2.2))
		2: k = 1.0 if fmod(_t, 0.5) < 0.25 else 0.0
		3: c = Color.from_hsv(fmod(_t * 0.12, 1.0), 1.0, 1.0)
	_light(_under, _tube, c, k if lit and what != 2 else 0.0, 5.0)
	_light(_rock, _puck, c, k if lit and what != 1 else 0.0, 3.5)

func _light(lamps: Array[SpotLight3D], m: StandardMaterial3D, c: Color, k: float, most: float) -> void:
	for l in lamps:
		l.visible = k > 0.01
		l.light_color = c
		l.light_energy = most * k
	m.albedo_color = Color(0.75, 0.76, 0.78).lerp(c, 0.8 if k > 0.01 else 0.0)
	m.emission = c
	m.emission_energy_multiplier = 3.0 * k

# ---------- fitting ----------

func _build() -> void:
	_built = true
	if _case == null:
		_case = StandardMaterial3D.new()
		_case.albedo_color = Color(0.05, 0.05, 0.055)
		_case.roughness = 0.6
	_tube = StandardMaterial3D.new()
	_tube.emission_enabled = true
	_tube.roughness = 0.25
	_puck = _tube.duplicate()
	# Something without wheels says itself where they go.
	if car.has_method("glow_places"):
		var g: Dictionary = car.call("glow_places")
		for q: AABB in g.bars:
			var up := Vector3(0, q.size.y * 0.25, 0)
			_bar(q.get_center() + up, Vector3(q.size.x, q.size.y * 0.5, q.size.z), _case)
			_bar(q.get_center() - up, Vector3(q.size.x * 0.6, q.size.y * 0.5, q.size.z - 0.03), _tube)
		for q: Vector3 in g.lamps:
			_under.append(_lamp(q, 1.6))
		return
	var box: AABB = car.get("_body_box")
	var wheels := []
	for w: Node in car.get("mounts"):
		if w is VehicleWheel and (w as VehicleWheel).radius > 0.13:
			wheels.append(w)
	var bike := str(car.get("vclass")) == "bike"
	var front := box.position.z
	var back := box.end.z
	for w: VehicleWheel in wheels:
		front = maxf(front, w.mount.z + w.radius) if w.mount.z < box.get_center().z else front
		back = minf(back, w.mount.z - w.radius) if w.mount.z >= box.get_center().z else back
	# Mirrors stick out on one side only sometimes, so it goes by the narrower side.
	var half := minf(-box.position.x, box.end.x)
	var mid := 0.0
	var solid := _shell(box)
	var low := box.position.y
	var a := front + 0.10
	var b := back - 0.10
	# The tubes, one under each sill, between the wheels.
	if not bike and b - a > 0.35:
		var best := []             # [height, how far out]
		for s in [-1.0, 1.0]:
			var x := half - 0.03
			while x > half * 0.45:
				var hits := []
				for z in [a + 0.05, a * 0.7 + b * 0.3, (a + b) * 0.5, a * 0.3 + b * 0.7, b - 0.05]:
					var y := _under_at(solid, mid + s * x, z, box)
					if y < box.position.y + box.size.y * 0.45:
						hits.append(y)
				if hits.size() >= 3:
					# From the edge a little further in, so that they sit under the sill and not in it.
					x -= 0.09
					for z in [a + 0.05, (a + b) * 0.5, b - 0.05]:
						for d in [-0.02, 0.0, 0.02]:
							var y := _under_at(solid, mid + s * (x + d), z, box)
							if y < box.position.y + box.size.y * 0.45:
								hits.append(y)
					best = [minf(hits.min(), best[0]), minf(x, best[1])] if not best.is_empty() else [hits.min(), x]
					break
				x -= 0.03
		if not best.is_empty():
			low = maxf(low, best[0])
			for s in [-1.0, 1.0]:
				var at := Vector3(mid + s * best[1], best[0], (a + b) * 0.5)
				_bar(at + Vector3(0, -0.006, 0), Vector3(0.034, 0.012, b - a), _case)
				_bar(at + Vector3(0, -0.018, 0), Vector3(0.018, 0.014, b - a - 0.03), _tube)
	# The light they make: a few lamps along the middle.
	var n := clampi(ceili(box.size.z / 2.6), 1, 4)
	for i in n:
		var z := box.position.z + box.size.z * (i + 0.5) / n
		_under.append(_lamp(Vector3(mid, minf(low, box.position.y + 0.25) - 0.02, z), clampf(half * 1.5 + 0.7, 1.2, 2.8)))
	# A lamp in every wheel arch, at most eight.
	for w: VehicleWheel in wheels.slice(0, 8):
		if bike:
			continue
		var s := signf(w.mount.x - mid) if absf(w.mount.x - mid) > 0.12 else 0.0
		var p := Vector3(w.mount.x - s * 0.06, 0.0, w.mount.z)
		var top := _arch(solid, p, w)
		p.y = top - 0.010
		var m := MeshInstance3D.new()
		m.mesh = _disc(0.034, 0.020)
		m.material_override = _case
		_put(m, p)
		m = MeshInstance3D.new()
		m.mesh = _disc(0.026, 0.008)
		m.material_override = _puck
		_put(m, p - Vector3(0, 0.013, 0))
		_rock.append(_lamp(p - Vector3(s * 0.05, 0.05, 0), w.radius + 0.75))

func _put(m: MeshInstance3D, at: Vector3) -> void:
	m.position = at
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visibility_range_end = FAR
	m.set_meta(&"tld_no_wear", true)
	add_child(m)

func _bar(at: Vector3, size: Vector3, mat: Material) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	_put(m, at)

static func _disc(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 16
	c.rings = 1
	return c

# It shines down only. That way nothing gets through the floor into the cabin, and it needs no shadows.
func _lamp(at: Vector3, reach: float) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), at)
	l.spot_range = reach
	l.spot_angle = 84.0
	l.spot_angle_attenuation = 0.25
	l.spot_attenuation = 1.0
	l.light_specular = 0.2
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = FAR
	l.distance_fade_length = 15.0
	l.visible = false
	add_child(l)
	return l

# ---------- measuring ----------

# The car's own metal, as [triangles, from the car to them].
func _shell(box: AABB) -> Array:
	var out := []
	var inv := car.global_transform.affine_inverse()
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.skin != null or not m.is_visible_in_tree() or is_ancestor_of(m):
			continue
		var p := m.get_parent()
		var skip := false
		while p and p != car:
			skip = skip or p is VehicleMount and not p is VehicleOpening or p is VehicleCargo or p is VehicleOpening and float(p.get("amount")) > 0.02
			p = p.get_parent()
		if skip:
			continue
		var xf := inv * m.global_transform
		var b := xf * m.get_aabb()
		if b.size.length() < 0.35 or not box.grow(0.3).intersects(b):
			continue
		out.append([m.mesh.generate_triangle_mesh(), xf, xf.affine_inverse(), b])
	return out

# How high the lowest metal is right above this spot.
func _under_at(solid: Array, x: float, z: float, box: AABB) -> float:
	return _up(solid, Vector3(x, box.position.y - 0.3, z))

static func _up(solid: Array, from: Vector3) -> float:
	var best := INF
	for e: Array in solid:
		var b: AABB = e[3]
		if e[0] == null or from.x < b.position.x or from.x > b.end.x or from.z < b.position.z or from.z > b.end.z or b.end.y < from.y or b.position.y > best:
			continue
		var inv: Transform3D = e[2]
		var r: Dictionary = (e[0] as TriangleMesh).intersect_ray(inv * from, (inv.basis * Vector3.UP).normalized())
		if not r.is_empty():
			best = minf(best, ((e[1] as Transform3D) * (r.position as Vector3)).y)
	return best

# The roof of a wheel arch, or just above the tyre where there isn't one.
func _arch(solid: Array, p: Vector3, w: VehicleWheel) -> float:
	var hub := w.position.y
	var top := _up(solid, Vector3(p.x, hub + w.radius * 0.7, p.z))
	return top if top < hub + w.radius + 0.45 and top > hub + w.radius * 0.95 else hub + w.radius + 0.09
