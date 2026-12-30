extends Node3D
# Whether this car has the banner, and the banner itself. Shared with the other players and saved with the car.

const Pane := preload("pane.gd")

var car: Node3D
var on := false
var _bits := []              # [pane's mesh instance, number, our mesh instance, corners in the car's space]
var _until := 0
var _t := 0.0
var _try := 0.0

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

static var _front: StandardMaterial3D
static var _back: StandardMaterial3D
static var _film: StandardMaterial3D      # on a car you look out through it, like window film

static func looks() -> Array:
	if _front == null:
		_front = StandardMaterial3D.new()
		var img := Image.new()
		if img.load_png_from_buffer(FileAccess.get_file_as_bytes("res://glovebox/mods/window-banner/word.png")) == OK:
			img.generate_mipmaps()
			_front.albedo_texture = ImageTexture.create_from_image(img)
		_front.texture_repeat = false
		_front.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_front.roughness = 0.45
		_front.metallic_specular = 0.35
		_back = StandardMaterial3D.new()
		_back.albedo_color = Color(0.03, 0.03, 0.032)
		_back.roughness = 0.9
		_film = StandardMaterial3D.new()
		_film.albedo_color = Color(0.02, 0.02, 0.022, 0.12)
		_film.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_film.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return [_front, _back]

func glass() -> Node:
	var sc := get_tree().current_scene
	var g := sc.get_node_or_null(^"Glass") if sc else null
	return g if g and g.has_method("_islands_of") and g.has_method("_arrays") and g.has_method("_glass_list") else null

func put(yes: bool) -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")
	_set_on(yes)

func _set_on(yes: bool) -> void:
	if on == yes:
		return
	on = yes
	_clear()
	_try = 0.0
	if on:
		_build()

func _clear() -> void:
	for b: Array in _bits:
		if is_instance_valid(b[2]):
			(b[2] as Node).queue_free()
	_bits.clear()

func _build() -> void:
	var g := glass()
	if g == null or not car.is_inside_tree():
		return
	var look := looks()
	for m: Array in Pane.cut(car, g, Pane.find(car, g), look[0], _film):
		var mi := MeshInstance3D.new()
		mi.name = "GloveboxBannerStrip"
		mi.mesh = m[2]
		mi.set_meta(&"tld_no_wear", true)
		mi.set_meta(&"glass_seen", true)
		mi.set_meta(&"glass_surfs", PackedInt32Array())
		mi.visibility_range_end = 220.0
		(m[0] as Node).add_child(mi)
		_bits.append([m[0], m[1], mi, m[3]])
	_shown()

# No glass, no banner. When the glass is mended it's back.
func _shown() -> void:
	var g := glass()
	for b: Array in _bits:
		if is_instance_valid(b[0]) and is_instance_valid(b[2]):
			(b[2] as Node3D).visible = not (g and gone(g, b[0], b[1]))

static func gone(g: Node, mi: MeshInstance3D, i: int) -> bool:
	var key := str(g.call("_key_of", mi, i))
	return key != "" and int(((g.get("_state") as Dictionary).get(key, [0]) as Array)[0]) >= 2

func _process(dt: float) -> void:
	if not on:
		return
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.25
	if _bits.is_empty() or _bits.any(func(b: Array) -> bool: return not is_instance_valid(b[2])):
		_try -= 0.25
		if _try <= 0.0:
			_try = 2.0
			_clear()
			_build()
		return
	_shown()

# How far along the ray the banner is.
func hit(from: Vector3, dir: Vector3, most: float) -> float:
	if not on:
		return INF
	var inv := car.global_transform.affine_inverse()
	var a := inv * from
	var d := (inv.basis * dir).normalized()
	var best := INF
	for b: Array in _bits:
		if not is_instance_valid(b[2]) or not (b[2] as Node3D).is_visible_in_tree():
			continue
		var t: PackedVector3Array = b[3]
		for i in range(0, t.size(), 3):
			var p: Variant = Geometry3D.ray_intersects_triangle(a, d, t[i], t[i + 1], t[i + 2])
			if p is Vector3:
				best = minf(best, a.distance_to(p))
	return best if best <= most else INF

func save_data() -> Dictionary:
	return { on = true } if on else {}

func load_data(d: Dictionary) -> void:
	_set_on(d.get("on", false) == true)

func get_net_state() -> Array:
	return [on]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() == 1 and state[0] is bool and Time.get_ticks_msec() > _until:
		_set_on(state[0])
