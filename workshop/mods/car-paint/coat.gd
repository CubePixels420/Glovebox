extends Node
# Sits on every car and remembers the paint chosen for it. Saved, and shared with other players.

const PAINT := "res://addons/tld_items/tld_paintwork.gd"
# name, metal, smoothness, clear coat, its roughness
const FINISHES := [["Matte", 0.0, 0.12, 0.0, 1.0], ["Gloss", 0.0, 0.72, 0.8, 0.06], ["Satin", 0.0, 0.42, 0.25, 0.4], ["Metallic", 0.65, 0.62, 0.8, 0.08], ["Chrome", 1.0, 0.96, 0.0, 0.0]]

var car: Node
var chosen := false
var color := Color.WHITE
var finish := 1
var _local_until := 0
var _tries := 0
var _t := 0.0

func _enter_tree() -> void:
	add_to_group(&"saveable")
	add_to_group(&"net_sync")

func choose(c: Color, f: int) -> void:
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

func save_data() -> Dictionary:
	return { chosen = chosen, color = color, finish = finish }

func load_data(d: Dictionary) -> void:
	_take(d.get("chosen") == true, d.get("color"), d.get("finish"))

func get_net_state() -> Array:
	return [chosen, color, finish]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() >= 3 and Time.get_ticks_msec() >= _local_until:
		_take(state[0] == true, state[1], state[2])

func _take(on: bool, c: Variant, f: Variant) -> void:
	if not on or not c is Color or not (f is int or f is float) or not is_finite((c as Color).r + (c as Color).g + (c as Color).b):
		return
	if chosen and color.is_equal_approx(c) and finish == int(f):
		return
	chosen = true
	color = Color((c as Color).clamp(), 1.0)
	finish = clampi(int(f), 0, FINISHES.size() - 1)
	show_it()
