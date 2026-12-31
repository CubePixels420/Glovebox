extends Node
# NOS for every car: the bottle, and the tank it's filled from.

const DIR := "res://glovebox/mods/nos/"
const Place := preload("place.gd")
const PART := "res://addons/tld_items/car01_part.tscn"
const TANK := DIR + "tank.tscn"

var glovebox: Node
var _scene: PackedScene
var _label: Label
var _until := 0

func _ready() -> void:
	var t := RigidBody3D.new()
	t.name = "NosTank"
	t.set_script(load(DIR + "tank.gd"))
	for k in t.get_children():
		t.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(t)
	t.free()
	_scene.take_over_path(TANK)
	glovebox.add_item("NOS bottle", func() -> Dictionary: return { scene = PART, data = Place.data(1.0) }, "Goes on the floor on the passenger side of any car. Turn the valve to open it: it purges out of the side of the hood, and then it blows in when you floor it. More power and more revs in every gear. With the valve open a full bottle lasts five minutes, so close it when you don't need it.", "Vehicle parts")
	glovebox.items[-1]["picture"] = DIR + "bottle.png"
	glovebox.items[-1]["found"] = { chance = 0.45, with = ["Nitrous refill tank"] }
	glovebox.add_item("Nitrous refill tank", TANK, "Fills NOS bottles. Hold it, look at a bottle and keep the left mouse button down. Enough for three.", "Vehicle parts")
	glovebox.items[-1]["picture"] = DIR + "tank.png"
	glovebox.items[-1]["found"] = { chance = 0.25 }
	get_tree().node_added.connect(_added)

func car_added(car: Node) -> void:
	if str(car.get("vclass")) in ["bike", "trailer"] or car.has_node(^"GloveboxNos") or car.has_method("tail_dead"):       # it does nothing for a propeller
		return
	var m := Place.put_on(car)
	var r := Node3D.new()
	r.name = "GloveboxNosRig"
	r.set_script(load(DIR + "rig.gd"))
	r.set("car", car)
	r.set("mount", m)
	r.add_to_group(&"glovebox_nos")
	car.add_child(r)

func _added(n: Node) -> void:
	if n is VehiclePart:
		_look_at.call_deferred(n)

func _look_at(n: Node) -> void:
	if is_instance_valid(n) and str(n.get("part_type")) == Place.TYPE:
		n.add_to_group(&"glovebox_nos")

# A bottle that isn't in a car is filled up.
func pour_into(part: Node, much: float) -> void:
	var full: float = Place.fill_of(str((part.get("data") as Dictionary).get("source", ""))) + much
	_filled(str(get_tree().current_scene.get_path_to(part)), full)
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		_filled.rpc(str(get_tree().current_scene.get_path_to(part)), full)

@rpc("any_peer", "call_remote", "reliable")
func _filled(path: String, full: float) -> void:
	var n := get_tree().current_scene.get_node_or_null(NodePath(path)) if get_tree().current_scene else null
	if n == null or not n is VehiclePart or str(n.get("part_type")) != Place.TYPE or not is_finite(full):
		return
	(n.get("data") as Dictionary)["source"] = Place.src_of(full)
	var needle := n.find_child("Needle", true, false) as Node3D
	if needle:
		needle.transform = (load(DIR + "look.gd") as GDScript).call("needle", full)

# One line at the bottom of the screen while you hold the tank to a bottle.
func hint(t: String) -> void:
	if not is_instance_valid(_label):
		var c := CanvasLayer.new()
		c.layer = 6
		add_child(c)
		_label = Label.new()
		_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_label.offset_top = -170
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.add_theme_font_size_override("font_size", 20)
		_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_label.add_theme_constant_override("outline_size", 6)
		c.add_child(_label)
	_label.text = t
	_label.visible = true
	_until = Time.get_ticks_msec() + 150

func _process(_dt: float) -> void:
	if is_instance_valid(_label) and _label.visible and Time.get_ticks_msec() > _until:
		_label.visible = false
