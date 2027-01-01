extends Node
# Light film: a roll you put on a car's headlights and tail lights, one at a time.

const DIR := "res://glovebox/mods/light-film/"
const SCENE := DIR + "film.tscn"
const Film := preload("film.gd")
const NODE := ^"GloveboxLightFilm"
const REACH := 2.6
const CLICK := "res://assets/shared/sounds/radiobutton.ogg"

var glovebox: Node
var film := 0
var _scene: PackedScene      # keeps it known to the game under that name
var _spot: Node3D
var _car: Node3D
var _light := ""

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
	film = clampi(int(glovebox.kept("light_film", film)), 0, Film.NAMES.size() - 1)
	var r := RigidBody3D.new()
	r.name = "LightFilm"
	r.set_script(load(DIR + "item.gd"))
	for k in r.get_children():
		r.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(r)
	r.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("Light film", SCENE, "A roll of film for one light at a time. Hold it, look at a headlight or a tail light and press E, F or click. Clear makes a red tail light white. Do it again to take it off. The settings icon has smoked, yellow, red and blue.", "Vehicle parts", "Light film")
	glovebox.items[-1]["picture"] = DIR + "film.png"
	glovebox.items[-1]["found"] = { chance = 0.3 }
	glovebox.add_panel(_panel, "Light film")
	_spot = Spot.new()
	_spot.name = "Spot"
	_spot.mod = self
	add_child(_spot)

func car_added(car: Node) -> void:
	if not is_instance_valid(car) or not car is Node3D or car.has_node(NODE) or Film.lights(car).is_empty():
		return
	var f := Film.new()
	f.name = "GloveboxLightFilm"
	f.car = car
	car.add_child(f)

func _panel() -> Control:
	var row := HFlowContainer.new()
	row.name = "LightFilm"
	var l := Label.new()
	l.text = "Which film"
	row.add_child(l)
	var o := OptionButton.new()
	for n: String in Film.NAMES:
		o.add_item(n)
	o.selected = film
	o.item_selected.connect(func(i: int) -> void:
		film = i
		glovebox.keep("light_film", i)
		var h := holding()
		if h:
			h.call("paint"))
	row.add_child(o)
	return row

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
	return is_instance_valid(_car) and _light != "" and _car.has_node(NODE)

func look(from: Vector3, dir: Vector3, _most: float) -> float:
	_car = null
	_light = ""
	if holding() == null:
		return INF
	var best := INF
	for car in get_tree().get_nodes_in_group(&"vehicle"):
		var f := car.get_node_or_null(NODE)
		if f == null or (car as Node3D).global_position.distance_squared_to(from) > 225.0:
			continue
		var a: Array = f.call("aim", from, dir, minf(best, REACH))
		if a[0]:
			best = a[1]
			_car = car
			_light = str((a[0] as Node).name)
	if best == INF:
		return INF
	_spot.global_position = from + dir * best
	return maxf(best - 0.08, 0.02)       # in front of the lamp, which is a part you could take off

func _same() -> bool:
	return int((_car.get_node(NODE).get("on") as Dictionary).get(_light, -1)) == film

func words() -> String:
	return "" if not aims() else "Take the film off" if _same() else "Put film on this light"

func use() -> bool:
	if holding() == null or not aims():
		return false
	_car.get_node(NODE).call("choose", _light, -1 if _same() else film)
	if ResourceLoader.exists(CLICK):
		var s := AudioStreamPlayer3D.new()
		s.stream = load(CLICK)
		s.pitch_scale = 0.7
		s.max_distance = 20.0
		_car.add_child(s)
		s.finished.connect(s.queue_free)
		s.play()
	return true
