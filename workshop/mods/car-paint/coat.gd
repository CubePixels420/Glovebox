extends Node
# Sits on every car and remembers the paint chosen for it. Saved, and shared with other players.

const PAINT := "res://addons/tld_items/tld_paintwork.gd"
# name, metal, smoothness, clear coat, its roughness
const FINISHES := [["Matte", 0.0, 0.12, 0.0, 1.0], ["Gloss", 0.0, 0.72, 0.8, 0.06], ["Satin", 0.0, 0.42, 0.25, 0.4], ["Metallic", 0.65, 0.62, 0.8, 0.08], ["Chrome", 1.0, 0.96, 0.0, 0.0]]

var car: Node
var chosen := false
var color := Color.WHITE
var finish := 1
var toy := false             # the Peel as a toy car: red, with a yellow roof
var _tops: Array = []        # [painted mesh, its shape when the roof was made, the yellow piece]
var _local_until := 0
var _tries := 0
var _t := 0.0

func _enter_tree() -> void:
	add_to_group(&"saveable")
	add_to_group(&"net_sync")

const RED := Color(0.70, 0.012, 0.018)
const YELLOW := Color(1.0, 0.80, 0.03)

func choose(c: Color, f: int, as_toy := false) -> void:
	toy = as_toy
	color = Color(c, 1.0)
	finish = clampi(f, 0, FINISHES.size() - 1)
	chosen = true
	_local_until = Time.get_ticks_msec() + 1500
	for k in get_children():
		if k.has_method("take_control"):
			k.call("take_control")
	show_it()

# Parts that are put on later, such as a door from another car, get the finish too.
func _process(dt: float) -> void:
	if not chosen:
		return
	_t -= dt
	if _t <= 0.0:
		_t = 1.0
		if _tries > 0:
			_tries -= 1
			show_it()
		else:
			_finish()
			if toy and _tops.any(func(q: Array) -> bool: return not is_instance_valid(q[0]) or not is_instance_valid(q[2]) or q[0].mesh != q[1]):
				_roof()

func show_it() -> void:
	var P := load(PAINT) as GDScript
	var cond: Variant = car.get("_cond")
	if P == null or not cond is Dictionary or (cond as Dictionary).is_empty():
		_tries = 8       # the car isn't finished yet
		return
	_tries = 0
	for piece: String in (cond as Dictionary).keys():
		var slots: Array = cond[piece]
		if not P.call("has_paint", car, piece):
			continue
		# Bare rust can't hold paint, so painted panels become new. Everything else keeps its wear.
		var want := slots.map(func(s: Array) -> int: return 0 if P.call("is_paint", s) else int(s[3]))
		if want != slots.map(func(s: Array) -> int: return int(s[3])):
			car.call("set_condition", piece, want)
		P.call("spray", car, piece, color, 1.0)
	_finish()
	_roof()

func _finish() -> void:
	var P := load(PAINT) as GDScript
	var f: Array = FINISHES[finish]
	var cond: Dictionary = car.get("_cond")
	for piece: String in cond:
		for s: Array in cond[piece]:
			if not is_instance_valid(s[0]) or not P.call("is_paint", s):
				continue
			var m := (s[0] as MeshInstance3D).get_surface_override_material(int(s[1]))
			if m == null or not m.has_meta(&"spray_of") or m.get_meta(&"glovebox_finish", -1) == finish:
				continue          # only this car's own copy of the paint
			if m is ShaderMaterial:
				for p: Array in [[&"metallic", f[1]], [&"smoothness", f[2]], [&"clearcoat", f[3]], [&"clearcoat_roughness", f[4]]]:
					(m as ShaderMaterial).set_shader_parameter(p[0], p[1])
			elif m is BaseMaterial3D:
				m.set("metallic", f[1])
				m.set("roughness", 1.0 - float(f[2]))
			m.set_meta(&"glovebox_finish", finish)

# ---------- the yellow roof ----------

# Everything painted above the bottom of the windows gets a thin yellow skin. It's cut off straight there, right through the triangles.
func _roof() -> void:
	for q: Array in _tops:
		if is_instance_valid(q[2]):
			q[2].queue_free()
	_tops.clear()
	if not toy or not (car is Node3D and car.is_inside_tree()):
		return
	var to_car := (car as Node3D).global_transform.affine_inverse()
	var line := INF
	for g: Node in car.find_children("DoorWindow", "MeshInstance3D", true, false):
		line = (to_car * _shut(g) * (g as MeshInstance3D).global_transform * (g as MeshInstance3D).get_aabb()).position.y - 0.012
	if line == INF:
		return
	var P := load(PAINT) as GDScript
	var cond: Dictionary = car.get("_cond")
	for piece: String in cond:
		for s: Array in cond[piece]:
			var mi := s[0] as MeshInstance3D if is_instance_valid(s[0]) else null
			if mi == null or not P.call("is_paint", s):
				continue
			var m := mi.get_surface_override_material(int(s[1]))
			var top := _above(mi.mesh, int(s[1]), to_car * _shut(mi) * mi.global_transform, line)
			if top == null or m == null:
				continue
			m = m.duplicate()
			m.set_meta(&"spray_of", "roof")
			P.call("set_albedo", m, YELLOW)
			top.surface_set_material(0, m)
			var n := MeshInstance3D.new()
			n.name = "GloveboxRoof"
			n.mesh = top
			n.set_meta(&"tld_no_wear", true)
			mi.add_child(n)
			_tops.append([mi, mi.mesh, n])

# Undoes an open door, in the world's space.
func _shut(n: Node) -> Transform3D:
	while n and n != car:
		if n is VehicleOpening:
			var o := (n.get_parent() as Node3D).global_transform
			return o * n.base * n.transform.affine_inverse() * o.affine_inverse()
		n = n.get_parent()
	return Transform3D()

static func _above(mesh: Mesh, surf: int, to: Transform3D, line: float) -> ArrayMesh:
	var a := mesh.surface_get_arrays(surf)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nm: Variant = a[Mesh.ARRAY_NORMAL]
	var uv: Variant = a[Mesh.ARRAY_TEX_UV]
	var ix: Variant = a[Mesh.ARRAY_INDEX]
	if nm == null or v.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var some := false
	var count: int = (ix as PackedInt32Array).size() if ix else v.size()
	for i in range(0, count - 2, 3):
		var poly: Array = []
		var c: Array = []
		for k in 3:
			var j: int = ix[i + k] if ix else i + k
			c.append([v[j], nm[j], uv[j] if uv else Vector2.ZERO, (to * v[j]).y - line])
		for k in 3:
			var p: Array = c[k]
			var q: Array = c[(k + 1) % 3]
			if p[3] >= 0.0:
				poly.append(p)
			if (p[3] >= 0.0) != (q[3] >= 0.0):
				var t: float = p[3] / (p[3] - q[3])
				poly.append([p[0].lerp(q[0], t), (p[1] as Vector3).lerp(q[1], t).normalized(), p[2].lerp(q[2], t), 0.0])
		for k in range(1, poly.size() - 1):
			some = true
			for p: Array in [poly[0], poly[k], poly[k + 1]]:
				st.set_normal(p[1])
				st.set_uv(p[2])
				st.add_vertex(p[0] + (p[1] as Vector3) * 0.0012)
	if not some:
		return null
	st.generate_tangents()
	return st.commit()

func save_data() -> Dictionary:
	return { chosen = chosen, color = color, finish = finish, toy = toy }

func load_data(d: Dictionary) -> void:
	_take(d.get("chosen") == true, d.get("color"), d.get("finish"), d.get("toy") == true)

func get_net_state() -> Array:
	return [chosen, color, finish, toy]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() >= 3 and Time.get_ticks_msec() >= _local_until:
		_take(state[0] == true, state[1], state[2], state.size() > 3 and state[3] == true)

func _take(on: bool, c: Variant, f: Variant, as_toy := false) -> void:
	if not on or not c is Color or not (f is int or f is float) or not is_finite((c as Color).r + (c as Color).g + (c as Color).b):
		return
	if chosen and color.is_equal_approx(c) and finish == int(f) and toy == as_toy:
		return
	chosen = true
	toy = as_toy
	color = Color((c as Color).clamp(), 1.0)
	finish = clampi(int(f), 0, FINISHES.size() - 1)
	show_it()
