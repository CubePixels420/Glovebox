extends Node
# Rear window sticker: metal lettering across the rear window. The page has the two words, the color, the size and a steel look.

const DIR := "res://glovebox/mods/rear-sticker/"
const SCENE := DIR + "sticker.tscn"
const Sticker := preload("sticker.gd")
const Words := preload("words.gd")
const NODE := ^"GloveboxRearSticker"
const REACH := 3.0
const CLICK := "res://assets/shared/sounds/radiobutton.ogg"

var glovebox: Node
var words := "GLOVE\nBOX"
var color := Color.WHITE
var size := 1.0
var steel := false
var _scene: PackedScene      # keeps it known to the game under that name
var _spot: Node3D
var _car: Node3D             # whose rear window you look at with the sticker in your hands

class Spot extends Node3D:
	var mod: Node
	var vehicle: Node:
		get: return self
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
		return mod.call("look", from, dir, most)
	func can_interact(_by: Node) -> bool:
		return true
	func get_interact_text() -> String:
		return mod.call("says")
	func get_take_off_text(_by: Node = null) -> String:
		return mod.call("says")
	func held_press(_by: Node) -> bool:
		return mod.call("use")
	func take_off_press(_by: Node) -> void:
		mod.call("use")
	func use_press(_by: Node) -> void:
		mod.call("use")

func _ready() -> void:
	words = Words.clean(str(glovebox.kept("sticker_words", words)))
	color = glovebox.kept("sticker_color", color)
	size = clampf(glovebox.kept("sticker_size", size), 0.3, 1.0)
	steel = glovebox.kept("sticker_steel", steel) == true
	var r := RigidBody3D.new()
	r.name = "RearSticker"
	r.set_script(load(DIR + "item.gd"))
	for k in r.get_children():
		r.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(r)
	r.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("Rear window sticker", SCENE, "Metal band lettering for the rear window. Hold it, look at a car's rear window and press E, F or click. Do it again to take it off. The settings icon has the two words, the color, the size and a steel look.", "Vehicle parts", "Rear window sticker")
	glovebox.items[-1]["picture"] = DIR + "sticker.png"
	glovebox.items[-1]["found"] = { chance = 0.3 }
	glovebox.add_panel(_panel, "Rear window sticker")
	_spot = Spot.new()
	_spot.name = "Spot"
	_spot.mod = self
	add_child(_spot)

func car_added(car: Node) -> void:
	if not is_instance_valid(car) or not car is Node3D or car.has_node(NODE) or not car.get("seats") is Array or (car.get("seats") as Array).is_empty():
		return
	var s := Sticker.new()
	s.name = "GloveboxRearSticker"
	s.car = car
	car.add_child(s)

# ---------- the page ----------

func _panel() -> Control:
	var box := VBoxContainer.new()
	box.name = "RearSticker"
	var row := HFlowContainer.new()
	box.add_child(row)
	var show := TextureRect.new()
	show.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	show.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	show.custom_minimum_size = Vector2(0, 190)
	show.texture = Words.picture(words)
	var look := ShaderMaterial.new()
	look.shader = Shader.new()
	look.shader.code = "shader_type canvas_item;\nuniform sampler2D words : filter_linear_mipmap, repeat_disable;\nuniform vec4 hue : source_color = vec4(1.0);\nuniform float steel = 0.0;\n" + Words.METAL + "void fragment() {\n	vec2 wide = vec2(textureSize(words, 0));\n	float lod = max(log2(max(length(dFdx(UV) * wide), length(dFdy(UV) * wide))), 0.6);\n	COLOR = vec4(mix(hue.rgb, forged(words, UV, lod, vec2(0.0), hue.rgb), steel), texture(words, UV).a);\n}"
	var fresh := func() -> void:
		show.texture = Words.picture(words)
		look.set_shader_parameter("words", show.texture)
		look.set_shader_parameter("hue", color)
		look.set_shader_parameter("steel", 1.0 if steel else 0.0)
	show.material = look
	fresh.call()
	var two := words.split("\n")
	var rows := []
	for k in 2:
		var t := LineEdit.new()
		t.text = two[k] if k < two.size() else ""
		t.placeholder_text = ["Top", "Bottom"][k]
		t.max_length = Words.MOST
		t.custom_minimum_size = Vector2(170, 34)
		rows.append(t)
		t.text_changed.connect(func(_v: String) -> void:
			words = Words.clean(str(rows[0].text) + "\n" + str(rows[1].text))
			fresh.call()
			glovebox.keep("sticker_words", words)
			_new_look())
		row.add_child(t)
	var f := OptionButton.new()
	for n: String in ["Plain", "Steel"]:
		f.add_item(n)
	f.selected = 1 if steel else 0
	f.item_selected.connect(func(i: int) -> void:
		steel = i == 1
		fresh.call()
		glovebox.keep("sticker_steel", steel)
		_new_look())
	row.add_child(f)
	var pick := ColorPickerButton.new()
	pick.color = color
	pick.edit_alpha = false
	pick.custom_minimum_size = Vector2(90, 34)
	pick.tooltip_text = "Color"
	pick.color_changed.connect(func(c: Color) -> void:
		color = Color(c, 1.0)
		fresh.call()
		glovebox.keep("sticker_color", color)
		_new_look())
	row.add_child(pick)
	var l := Label.new()
	l.text = "Size"
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 30
	s.max_value = 100
	s.step = 1
	s.value = roundf(size * 100.0)
	s.custom_minimum_size = Vector2(150, 34)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var n := Label.new()
	n.text = "%d%%" % int(s.value)
	n.custom_minimum_size.x = 52
	row.add_child(n)
	s.value_changed.connect(func(v: float) -> void:
		size = v / 100.0
		n.text = "%d%%" % int(v)
		glovebox.keep("sticker_size", size))
	for q: Array in [["Put it on the car I'm looking at", true], ["Take its sticker off", false]]:
		var b := Button.new()
		b.text = q[0]
		b.pressed.connect(func() -> void:
			var car := _aimed()
			if car and car.has_node(NODE) and not (car.get_node(NODE).call("panes") as Array).is_empty():
				put(car, q[1])
			elif car:
				get_node(^"/root/Core").call("toast", "This one has no rear window.")
			else:
				get_node(^"/root/Core").call("toast", "Look at a car first."))
		row.add_child(b)
	box.add_child(show)
	return box

func _new_look() -> void:
	var h := holding()
	if h:
		h.call("paint")

func _aimed() -> Node:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	return _car_of((tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null)

static func _car_of(n: Node) -> Node:
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	return n

func put(car: Node, on: bool) -> void:
	car.get_node(NODE).call("choose", words if on else "", color, size, steel)
	if not ResourceLoader.exists(CLICK):
		return
	var s := AudioStreamPlayer3D.new()
	s.stream = load(CLICK)
	s.pitch_scale = 0.75
	s.max_distance = 20.0
	car.add_child(s)
	s.finished.connect(s.queue_free)
	s.play()

# ---------- in your hands ----------

func _me() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			return p as Node3D
	return null

func holding() -> Node:
	var me := _me()
	var it := me.get_node_or_null(^"Interactor") if me else null
	var h: Variant = it.get("held") if it else null
	if not is_instance_valid(h) or not h is Node or not (h as Node).get_script() is Script:
		return null
	return h if ((h as Node).get_script() as Script).resource_path == DIR + "item.gd" else null

func aims() -> bool:
	return is_instance_valid(_car) and _car.has_node(NODE)

func look(from: Vector3, dir: Vector3, _most: float) -> float:
	_car = null
	if holding() == null:
		return INF
	var sc := get_tree().current_scene
	var g := sc.get_node_or_null(^"Glass") if sc else null
	if g == null or not g.has_method("_find"):
		return INF
	var hit: Dictionary = g.call("_find", from, from + dir * REACH)
	if hit.is_empty():
		return INF
	var car := _car_of(hit.mi)
	if car == null or not car.has_node(NODE):
		return INF
	# The same window can be there twice, its inside and its outside. So it's the place that counts.
	var at: Vector3 = (car as Node3D).global_transform.affine_inverse() * (hit.at as Vector3)
	var s: Node = car.get_node(NODE)
	if not (s.call("panes") as Array).any(func(e: Dictionary) -> bool: return (e.b as AABB).grow(0.06).has_point(at)):
		return INF
	_car = car as Node3D
	_spot.global_position = hit.at
	return maxf(from.distance_to(hit.at) - 0.06, 0.02)

func _same() -> bool:
	return words != "" and bool(_car.get_node(NODE).call("is_like", words, color, size, steel))

func says() -> String:
	return "" if not aims() else "Take the sticker off" if _same() else "Put the sticker on"

func use() -> bool:
	if holding() == null or not aims():
		return false
	if words == "":
		get_node(^"/root/Core").call("toast", "Write something on it first: the settings icon next to it in the menu.")
		return true
	put(_car, not _same())
	return true
