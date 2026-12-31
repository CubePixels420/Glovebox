extends Node3D
# The carpets cut to fit a car's floors: one in the cabin, and one in the trunk or on the bed if you want. Everybody works out the
# shape on their own from the car, so only the spot and the kind of carpet are shared and saved.

const Look := preload("look.gd")
const Hand := preload("hand.gd")
const Cut := preload("cut.gd")
const MOST := 4

var car: Node3D
var list: Array = []         # [spot in the car, style, mesh instance or null, what cut.gd found]
var _until := 0
var _t := 0.0
var _fails := 0
var _ready_cut: Array = []

func _init() -> void:
	name = "GloveboxFloor"

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")
	if not list.is_empty():
		add_to_group(&"glovebox_floors")

func _mark() -> void:
	if list.is_empty():
		remove_from_group(&"glovebox_floors")
	else:
		add_to_group(&"glovebox_floors")

# The number of the carpet this spot of the car's floor has, or -1.
func at(spot: Vector3) -> int:
	for i in list.size():
		if on(list[i][3], spot):
			return i
	return -1

# Is this one's carpet mostly where the new one goes?
func _same(g: Dictionary, e: Array) -> bool:
	if on(g, e[0]):
		return true
	for o: Array in list:
		if o[0] == e[0] and not (o[3] as Dictionary).is_empty():
			var f: PackedVector3Array = o[3].faces
			var step := maxi(1, f.size() / 90)
			var n := 0
			var there := 0
			for i in range(0, f.size() - 2, step * 3):
				n += 1
				there += int(on(g, (f[i] + f[i + 1] + f[i + 2]) / 3.0))
			return there * 4 > n
	return false

static func on(g: Dictionary, spot: Vector3) -> bool:
	if g.is_empty() or not (g.box as AABB).grow(0.05).has_point(spot):
		return false
	var f: PackedVector3Array = g.faces
	for k in range(0, f.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(spot + Vector3.UP * 0.04, Vector3.DOWN, f[k], f[k + 1], f[k + 2])
		if hit is Vector3 and absf((hit as Vector3).y - spot.y) < 0.04:
			return true
	return false

# Host only, see board.gd. An empty style takes the carpet out. Gives back null when there's no floor there, or else the styles of other
# carpets that lay on the same floor and had to make room.
func put(spot: Vector3, style: String) -> Variant:
	var i := at(spot)
	var s := spots()
	var out := []
	if i >= 0:
		s.remove_at(i)
	if style != "":
		var taken := {}
		for k in list.size():
			if k != i:
				Cut.places(list[k][3], taken)
		var g := Cut.cut(car, spot, taken)
		if g.is_empty():
			return null
		for k in range(s.size() - 1, -1, -1):
			if _same(g, s[k]):
				out.append(s[k][1])
				s.remove_at(k)
		if s.size() >= MOST:
			return null
		s.append([spot, style])
		_ready_cut = [spot, g]
	_take(s)
	_ready_cut = []
	_until = Time.get_ticks_msec() + 1500
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		_now.rpc(s)
	return out

@rpc("authority", "call_remote", "reliable")
func _now(s: Array) -> void:
	if fine(s):
		_until = Time.get_ticks_msec() + 1000
		_take(s)

func spots() -> Array:
	return list.map(func(e: Array) -> Array: return [e[0], e[1]])

static func fine(s: Variant) -> bool:
	if not s is Array or (s as Array).size() > MOST:
		return false
	for e: Variant in s:
		if not (e is Array and e.size() == 2 and e[0] is Vector3 and (e[0] as Vector3).is_finite() and e[1] is String and Look.RUGS.has(e[1])):
			return false
	return true

func _take(s: Array) -> void:
	var keep := []
	for e: Array in s:
		var had: Array = []
		for o: Array in list:
			if o[1] == e[1] and (o[0] as Vector3).distance_to(e[0]) < 0.01:
				had = o
		# One that was cut around another starts over when that one's gone.
		if not had.is_empty() and list.find(had) != keep.size() and is_instance_valid(had[2]):
			(had[2] as Node).queue_free()
			had[2] = null
		keep.append(had if not had.is_empty() else [e[0], e[1], null, {}])
	for o: Array in list:
		if not keep.any(func(k: Array) -> bool: return is_same(k, o)) and is_instance_valid(o[2]):
			o[2].queue_free()
	list = keep
	if is_inside_tree():
		_mark()
	_fails = 0
	_t = 0.0
	_lay()

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.5
	if list.any(func(e: Array) -> bool: return not is_instance_valid(e[2])):
		_lay()

# The inside of a car is there a moment after the car, and right after loading that can take a bit.
func _lay() -> void:
	if not is_instance_valid(car) or not car.is_inside_tree() or _fails > 40:
		return
	var inside := car.get("cargo") as Node
	if inside == null or inside.get_child_count() == 0 or car.get("_cargo_thread") != null:
		return
	var taken := {}
	for e: Array in list:
		if is_instance_valid(e[2]):
			Cut.places(e[3], taken)
			continue
		var g: Dictionary = _ready_cut[1] if not _ready_cut.is_empty() and _ready_cut[0] == e[0] else Cut.cut(car, e[0], taken)
		if g.is_empty():
			_fails += 1
			continue
		e[3] = g
		e[2] = _show(g, e[1])
		Cut.places(g, taken)

func _show(g: Dictionary, style: String) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = "FloorCarpet"
	m.mesh = g.mesh
	m.material_override = Look.cloth(style, false)
	var long: float = (g.box as AABB).size.z
	var wide := maxf((g.box as AABB).size.x, 0.2)
	var n := maxi(1, roundi(long / (wide * 1.7)))
	(m.material_override as ShaderMaterial).set_shader_parameter("size", Vector2(long / n, wide))
	(m.material_override as ShaderMaterial).set_shader_parameter("every", long / n if n > 1 else 0.0)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visibility_range_end = 60.0
	for k: StringName in [&"tld_no_wear", &"no_cargo", &"glass_seen", &"glovebox_floor"]:
		m.set_meta(k, true)
	add_child(m)
	var mod := get_node_or_null(^"/root/Glovebox/camping")
	if mod:
		mod.call("carpet_laid")          # soft steps
	return m

func save_data() -> Dictionary:
	return { floors = spots() } if not list.is_empty() else {}

func load_data(d: Dictionary) -> void:
	if fine(d.get("floors", [])):
		_take(d.get("floors", []))

func get_net_state() -> Array:
	return spots()

func apply_net_state(s: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() > _until and fine(s) and str(s) != str(spots()):
		_take(s)
