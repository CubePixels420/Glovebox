extends Node
# Puts the RV in the spawn list.

const Model := preload("model.gd")
const SCENE := "res://glovebox/mods/rv/rv.tscn"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name
var _ext: PackedScene

func _ready() -> void:
	Model.start()
	var h := Node.new()
	h.name = "Hush"
	h.set_script(load("res://glovebox/mods/rv/hush.gd"))
	add_child(h)
	var c := RigidBody3D.new()
	c.name = "RV"
	c.set_script(load("res://glovebox/mods/rv/car.gd"))
	_scene = PackedScene.new()
	_scene.pack(c)
	c.free()
	_scene.take_over_path(SCENE)
	var e := RigidBody3D.new()
	e.name = "FireExtinguisher"
	e.set_script(load("res://glovebox/mods/rv/extinguisher.gd"))
	for k in e.get_children():
		e.remove_child(k)
		k.free()
	_ext = PackedScene.new()
	_ext.pack(e)
	e.free()
	_ext.take_over_path("res://glovebox/mods/rv/extinguisher.tscn")
	glovebox.add_item("RV", SCENE, "A camper with a kitchen, a bathroom and beds. Drive it, or live in it.", "Vehicles")
	glovebox.items[-1]["found"] = { garage = false }   # too tall
	var pic := "res://glovebox/mods/rv/rv.png"
	if FileAccess.file_exists(pic):
		glovebox.items[-1]["picture"] = pic
	glovebox.add_item("Fire extinguisher", "res://glovebox/mods/rv/extinguisher.tscn", "Hold the left mouse button to spray. It cools a hot engine and kills hornets. Hangs in the RV by the door.")
	pic = "res://glovebox/mods/rv/extinguisher.png"
	if FileAccess.file_exists(pic):
		glovebox.items[-1]["picture"] = pic
