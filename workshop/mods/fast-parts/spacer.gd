extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# A wheel spacer: a turned metal ring that's bolted to the hub before the wheel, so the wheel stands further out.
# They stack: every wheel has room for a few, one on top of the other. They wait at every wheel. The game treats it like any other part, so it's saved and every player sees it.

const TYPE := "glovebox_spacer"
const SELF := "res://glovebox/mods/fast-parts/spacer.gd"
const HUB := 0.1            # radius of a car's hub
const FACE := 0.065         # how far out of the wheel's middle the rim sits on the hub
const MOST := 200.0
const LEAST := 10.0
const TUCK := -150.0         # below zero it isn't a spacer but a narrower hub: the wheel goes in
const THIN := 0.012          # what that looks like
const STACK := 4           # how many fit on one hub

var wheel: VehicleWheel
var thick := 0.0            # metres, 0 when there's none
var side := 1.0
var big := 1.0              # hubs of buses are bigger
var straight := Vector3.ZERO
var under: VehicleMount     # the one it goes on top of. The first one goes on the hub
var over: VehicleMount
var _bare: Node3D
var _hub: Array = []        # the hub's own pieces, which stay where they are when the wheel moves out

static func data(mm: float) -> Dictionary:
	mm = roundf(limit(mm))
	return { type = TYPE, title = name_of(mm), mass = 0.6 + absf(mm) * 0.02, source = "maker:%s|make_spacer:%d" % [SELF, int(mm)],
			boxes = [[Vector3(maxf(mm * 0.001, 0.03), HUB * 2.0, HUB * 2.0), Transform3D()]] }

static func limit(mm: float) -> float:
	return clampf(mm, TUCK, -LEAST) if mm < 0.0 else clampf(mm, LEAST, MOST)

static func name_of(mm: float) -> String:
	return "Wheel spacer, %d mm" % int(mm) if mm > 0.0 else "Narrow hub, %d mm" % int(mm)

static func fit(car: Node, w: VehicleWheel, on: VehicleMount = null, n := 1) -> VehicleMount:
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = "Spacer_" + str(w.name) + ("_%d" % n if n > 1 else "")
	m.set("under", on)
	if on:
		on.set("over", m)
	m.part_type = TYPE
	m.title = "Wheel spacer"
	m.part_mass = 2.0
	m.set("wheel", w)
	m.set("side", -1.0 if w.position.x < 0.0 else 1.0)
	m.set("big", clampf(w.radius / 0.3, 0.8, 1.7) if w.radius > 0.42 or w.radius < 0.25 else 1.0)
	m.set("straight", w.mount if on == null else on.get("straight"))
	m.vehicle = car
	m.add_box(Vector3(0.06, HUB * 2.0, HUB * 2.0), Vector3.ZERO, false)
	car.add_child(m)
	(car.get("mounts") as Array).append(m)
	m.set_mounted(false)
	return m

func _ready() -> void:
	super()
	set_process(mounted)
	if under:
		return
	for c in wheel.find_children("*", "MeshInstance3D", true, false):
		var n := str(c.name).to_lower()
		if (n.contains("kerekagy") or n.begins_with("screw") or n.begins_with("cylinder")) and not str(wheel.get_path_to(c)).begins_with("Look"):
			_hub.append([c, (c as Node3D).position])
	# With the wheel off, the game doesn't draw the hub at all. Behind a spacer it does show.
	if not _hub.is_empty():
		_bare = Node3D.new()
		_bare.name = "GloveboxHub_" + str(wheel.name)
		for h: Array in _hub:
			var copy := MeshInstance3D.new()
			copy.mesh = (h[0] as MeshInstance3D).mesh
			for i in copy.mesh.get_surface_count():
				copy.set_surface_override_material(i, (h[0] as MeshInstance3D).get_active_material(i))
			var x := Transform3D()
			var n: Node = h[0]
			while n and n != wheel:
				x = (n as Node3D).transform * x
				n = n.get_parent()
			_bare.add_child(copy)
			copy.transform = x
		_bare.visible = false
		get_parent().add_child.call_deferred(_bare)

# It goes on the bare hub or on another one, and comes off only when the wheel is off.
func fits(type: String, _is_engine := false) -> bool:
	return type == TYPE and is_instance_valid(wheel) and not wheel.mounted and (under == null or under.mounted)

# Only the outermost one can come off.
func _shut() -> bool:
	return is_instance_valid(wheel) and wheel.mounted or over != null and over.mounted

func ray_hit(from: Vector3, dir: Vector3) -> float:
	return INF if _shut() else super(from, dir)

func ray_mesh(from: Vector3, dir: Vector3) -> float:
	return INF if _shut() else super(from, dir)

func set_look(src: String) -> void:
	super(src)
	var mm := mm_of(look_src)
	title = name_of(mm) if mm != 0.0 else "Wheel spacer"
	_move()

func set_mounted(on: bool) -> void:
	super(on)
	set_process(on)
	_move()

static func mm_of(src: String) -> float:
	var t := src.get_slice("make_spacer:", 1) if src.contains("make_spacer:") else ""
	return limit(t.to_float()) if t.is_valid_float() else 0.0

# How thick the pile is up to and with this one.
func pile() -> float:
	return thick + (float(under.call("pile")) if under else 0.0)

func _move() -> void:
	if not is_instance_valid(wheel):
		return
	thick = mm_of(look_src) * 0.001 if mounted else 0.0
	if not _boxes.is_empty():
		_boxes[0][0] = Vector3(maxf(thick, 0.03), HUB * 2.0 * big, HUB * 2.0 * big)
	var first: VehicleMount = self
	while first.get("under"):
		first = first.get("under")
	first.call("_settle")

# The first one of the pile moves the wheel out by all of them together.
func _settle() -> void:
	var last: VehicleMount = self
	while last.get("over"):
		last = last.get("over")
	var all: float = last.call("pile")
	wheel.mount.x = straight.x + side * all
	# A car that has come to rest doesn't move its wheels by itself.
	wheel.position.x = wheel.mount.x
	for h: Array in _hub:
		if is_instance_valid(h[0]):
			var up := Basis()
			var p: Node = (h[0] as Node).get_parent()
			while p and p != wheel:
				up = (p as Node3D).transform.basis * up
				p = p.get_parent()
			(h[0] as Node3D).position = (h[1] as Vector3) + up.inverse() * Vector3(-side * maxf(all, 0.0), 0, 0)
	var on: VehicleMount = self
	while on:
		on.call("_follow", all)
		on = on.get("over")

func _follow(all := -1.0) -> void:
	if all < 0.0:
		var last: VehicleMount = self
		while last.get("over"):
			last = last.get("over")
		all = last.call("pile")
	var x := wheel.transform
	var out := x.basis.x.normalized() * side
	var hub := x.origin - out * all
	var low := pile() - thick
	transform = Transform3D(x.basis, hub + out * (FACE * big + low + (thick * 0.5 if thick >= 0.0 else thick + THIN * 0.5)))
	base = transform     # where the game looks for a free place when you hold one
	if under:
		return
	if is_instance_valid(_bare):
		_bare.visible = mounted and not wheel.mounted
		_bare.transform = Transform3D(x.basis, hub)
	if wheel.hub and is_instance_valid(wheel.hub):
		wheel.hub.transform = Transform3D(x.basis, hub)

func _process(_dt: float) -> void:
	if mounted and is_instance_valid(wheel):
		_follow()

# ---------- the model ----------

static var _made := {}

static func make_spacer(into: Node3D, what: String) -> void:
	var mm := maxf(limit(what.to_float()), THIN * 1000.0)
	var k := 1.0
	var flip := false
	var on: Node = into
	for i in 3:
		on = on.get_parent() if on else null
		if on and "straight" in on:
			k = on.get("big")
			flip = float(on.get("side")) < 0.0
	if not _made.has(mm):
		_made[mm] = _build(mm * 0.001)
	var metal := _metal()
	for e: Array in _made[mm]:
		var m := MeshInstance3D.new()
		m.name = e[0]
		m.mesh = e[1]
		m.material_override = _paint() if e[2] == "red" else (metal if e[2] == "metal" else _dark())
		into.add_child(m)
	into.transform = Transform3D(Basis(Vector3.UP, PI if flip else 0.0) * Basis.from_scale(Vector3(1.0, k, k)), Vector3.ZERO)

static func _paint() -> Material:
	return (load("res://glovebox/mods/fast-parts/parts.gd") as GDScript).call("paint")

static var _metal_mat: Material
static var _dark_mat: Material

static func _metal() -> Material:
	if _metal_mat == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.62, 0.62, 0.63)
		m.metallic = 0.75
		m.roughness = 0.38
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 5.0
		var tex := "res://assets/shared/surfaces/metal2_2_middle/metal_damaged_1k_albedo.png"
		if ResourceLoader.exists(tex):
			m.albedo_texture = load(tex)
			m.albedo_color = Color(1.0, 1.0, 1.0)
		_metal_mat = m
	return _metal_mat

static func _dark() -> Material:
	if _dark_mat == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.16, 0.16, 0.17)
		m.metallic = 0.6
		m.roughness = 0.45
		_dark_mat = m
	return _dark_mat

const ROUND := 32
const BOLTS := 5
const RING := 0.062        # the bolts stand on a circle this big
const BORE := 0.034

# The body is turned: a profile spun round the axle. Thin ones are plain discs; from 35 mm there's a waist with ribs, to save weight.
static func _build(t: float) -> Array:
	var h := t * 0.5
	var c := minf(0.0025, h * 0.3)
	var lip := minf(0.011, h * 0.62)
	var shape: PackedVector2Array      # x along the axle, y out from it
	var waist := t >= 0.035
	if waist:
		var deep := 0.074
		shape = [Vector2(-h, BORE), Vector2(-h, HUB - c), Vector2(-h + c, HUB), Vector2(-h + lip, HUB), Vector2(-h + lip + 0.006, deep),
				Vector2(h - lip - 0.006, deep), Vector2(h - lip, HUB), Vector2(h - c, HUB), Vector2(h, HUB - c), Vector2(h, BORE)]
	else:
		shape = [Vector2(-h, BORE), Vector2(-h, HUB - c), Vector2(-h + c, HUB), Vector2(h - c, HUB), Vector2(h, HUB - c), Vector2(h, BORE)]
	var body := SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	_spin(body, shape, Vector3.ZERO, ROUND, true)
	if waist:
		for i in BOLTS:
			_rib(body, TAU * (i + 0.5) / BOLTS, h - lip + 0.001, 0.07, HUB - 0.004, 0.006)
	# A red band round the edge, like the rims of the grip wheels.
	var band := SurfaceTool.new()
	band.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := HUB + 0.0008
	if waist:
		for s: float in [-1.0, 1.0]:
			_spin(band, [Vector2(s * (h - lip * 0.5) - lip * 0.28, HUB - 0.001), Vector2(s * (h - lip * 0.5) - lip * 0.28, r), Vector2(s * (h - lip * 0.5) + lip * 0.28, r), Vector2(s * (h - lip * 0.5) + lip * 0.28, HUB - 0.001)], Vector3.ZERO, ROUND, false)
	else:
		_spin(band, [Vector2(-h * 0.45, HUB - 0.001), Vector2(-h * 0.45, r), Vector2(h * 0.45, r), Vector2(h * 0.45, HUB - 0.001)], Vector3.ZERO, ROUND, false)
	# The ring in the middle that the wheel centres on, studs for the wheel, and sunk nuts that hold the spacer itself.
	_spin(body, [Vector2(h - 0.001, BORE - 0.004), Vector2(h + 0.006, BORE - 0.004), Vector2(h + 0.007, BORE - 0.002), Vector2(h + 0.007, BORE + 0.002), Vector2(h - 0.001, BORE + 0.004)], Vector3.ZERO, ROUND, false)
	var bolts := SurfaceTool.new()
	bolts.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in BOLTS:
		var a := TAU * i / BOLTS
		var at := Vector3(0, cos(a) * RING, sin(a) * RING)
		_spin(bolts, [Vector2(h - 0.001, 0.0), Vector2(h - 0.001, 0.0062), Vector2(h + 0.022, 0.0062), Vector2(h + 0.025, 0.004), Vector2(h + 0.025, 0.0)], at, 10, false)
		var b := TAU * (i + 0.5) / BOLTS
		var nut := Vector3(0, cos(b) * RING, sin(b) * RING)
		_spin(bolts, [Vector2(h - 0.001, 0.0125), Vector2(h + 0.0012, 0.0125), Vector2(h + 0.0012, 0.0095)], nut, 16, false)
		_spin(bolts, [Vector2(h - 0.001, 0.0095), Vector2(h + 0.0035, 0.0095), Vector2(h + 0.005, 0.0075), Vector2(h + 0.005, 0.0)], nut, 6, false)
	return [["Body", body.commit(), "metal"], ["Band", band.commit(), "red"], ["Studs", bolts.commit(), "dark"]]

# Spins a profile round the axle. Every face gets its own flat normal along the profile and a smooth one round it.
static func _spin(st: SurfaceTool, shape: PackedVector2Array, at: Vector3, steps: int, closed: bool) -> void:
	var n := shape.size()
	for i in n if closed else n - 1:
		var a := shape[i]
		var b := shape[(i + 1) % n]
		var d := (b - a).normalized()
		var out := Vector2(-d.y, d.x)
		for k in steps:
			var p := TAU * k / steps
			var q := TAU * (k + 1) / steps
			var np := p if steps > 6 else (p + q) * 0.5
			var nq := q if steps > 6 else np
			var v := [_at(a, p), _at(b, p), _at(b, q), _at(a, q)]
			var m := [_at(out, np), _at(out, np), _at(out, nq), _at(out, nq)]
			for j: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(m[j])
				st.add_vertex(at + v[j])

static func _at(p: Vector2, a: float) -> Vector3:
	return Vector3(p.x, cos(a) * p.y, sin(a) * p.y)

static func _rib(st: SurfaceTool, a: float, half: float, low: float, high: float, wide: float) -> void:
	var o := Vector3(0, cos(a), sin(a))
	var s := Vector3(0, -sin(a), cos(a)) * wide
	var x := Vector3(half, 0, 0)
	for f: Array in [[o * high - x - s, o * high + x - s, o * high + x + s, o * high - x + s, o], [o * low - x + s, o * high - x + s, o * high + x + s, o * low + x + s, s.normalized()], [o * low - x - s, o * low + x - s, o * high + x - s, o * high - x - s, -s.normalized()]]:
		for j: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(f[4])
			st.add_vertex(f[j])
