extends Node
# Window tint: a roll of film you put on a car's windows, and a page where you pick how dark and which color.

const DIR := "res://glovebox/mods/window-tint/"
const SCENE := DIR + "tint.tscn"
const Tint := preload("tint.gd")
const NODE := ^"GloveboxTint"
const REACH := 3.0
const CLICK := "res://assets/shared/sounds/radiobutton.ogg"

var glovebox: Node
var dark := 0.75
var color := Color(0.02, 0.02, 0.025)
var front := false
var _scene: PackedScene      # keeps it known to the game under that name
var _spot: Node3D
var _car: Node3D             # whose window you look at with the roll in your hands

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
		return mod.call("words")
	func get_take_off_text(_by: Node = null) -> String:
		return mod.call("words")
	func held_press(_by: Node) -> bool:
		return mod.call("use")
	func take_off_press(_by: Node) -> void:
		mod.call("use")
	func use_press(_by: Node) -> void:
		mod.call("use")

func _ready() -> void:
	dark = clampf(glovebox.kept("tint_dark", dark), 0.1, 0.98)
	color = glovebox.kept("tint_color", color)
	front = glovebox.kept("tint_front", front)
	var r := RigidBody3D.new()
	r.name = "WindowTint"
	r.set_script(load(DIR + "item.gd"))
	for k in r.get_children():
		r.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(r)
	r.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("Window tint", SCENE, "A roll of film. Hold it, look at a car's window and press E, F or click: all its windows get darker. Do it again to take it off. The settings icon has how dark, the color and the windshield.", "Vehicle parts", "Window tint")
	glovebox.items[-1]["picture"] = DIR + "tint.png"
	glovebox.items[-1]["found"] = { chance = 0.3 }
	glovebox.add_panel(_panel, "Window tint")
	_spot = Spot.new()
	_spot.name = "Spot"
	_spot.mod = self
	add_child(_spot)

func car_added(car: Node) -> void:
	if not is_instance_valid(car) or car.has_node(NODE) or not car is Node3D:
		return
	var t := Tint.new()
	t.name = "GloveboxTint"
	t.car = car
	car.add_child(t)

# ---------- the page ----------

func _panel() -> Control:
	var row := HFlowContainer.new()
	row.name = "WindowTint"
	var l := Label.new()
	l.text = "How dark"
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 10
	s.max_value = 98
	s.step = 1
	s.value = roundf(dark * 100.0)
	s.custom_minimum_size = Vector2(170, 34)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var n := Label.new()
	n.text = "%d%%" % int(s.value)
	n.custom_minimum_size.x = 52
	row.add_child(n)
	s.value_changed.connect(func(v: float) -> void:
		dark = v / 100.0
		n.text = "%d%%" % int(v)
		glovebox.keep("tint_dark", dark))
	var pick := ColorPickerButton.new()
	pick.color = color
	pick.edit_alpha = false
	pick.custom_minimum_size = Vector2(90, 34)
	pick.tooltip_text = "Color"
	pick.color_changed.connect(func(c: Color) -> void:
		color = Color(c, 1.0)
		glovebox.keep("tint_color", color))
	row.add_child(pick)
	var w := CheckBox.new()
	w.text = "The windshield too"
	w.button_pressed = front
	w.toggled.connect(func(v: bool) -> void:
		front = v
		glovebox.keep("tint_front", v))
	row.add_child(w)
	for q: Array in [["Tint the car I'm looking at", true], ["Take its tint off", false]]:
		var b := Button.new()
		b.text = q[0]
		b.pressed.connect(func() -> void:
			var car := _aimed()
			if car and car.has_node(NODE) and car.get_node(NODE).call("has_windows"):
				put(car, q[1])
			elif car:
				get_node(^"/root/Core").call("toast", "This one has no windows.")
			else:
				get_node(^"/root/Core").call("toast", "Look at a car first."))
		row.add_child(b)
	return row

func _aimed() -> Node:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	return _car_of((tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null)

static func _car_of(n: Node) -> Node:
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	return n

func put(car: Node, on: bool) -> void:
	car.get_node(NODE).call("choose", dark if on else 0.0, color, front)
	_sound(car as Node3D)

# ---------- the roll ----------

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
	return is_instance_valid(_car)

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
	_car = car as Node3D
	_spot.global_position = hit.at
	# In front of the glass and whatever is right behind it.
	return maxf(from.distance_to(hit.at) - 0.06, 0.02)

func _same() -> bool:
	return bool(_car.get_node(NODE).call("is_like", dark, color, front))

func words() -> String:
	return "" if not aims() else "Take the tint off" if _same() else "Tint the windows"

func use() -> bool:
	if holding() == null or not aims():
		return false
	put(_car, not _same())
	return true

func _sound(car: Node3D) -> void:
	if not ResourceLoader.exists(CLICK):
		return
	var s := AudioStreamPlayer3D.new()
	s.stream = load(CLICK)
	s.pitch_scale = 0.7
	s.max_distance = 20.0
	car.add_child(s)
	s.finished.connect(s.queue_free)
	s.play()
