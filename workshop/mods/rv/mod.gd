extends Node
# Puts the RV in the spawn list.

const Model := preload("model.gd")
const SCENE := "res://glovebox/mods/rv/rv.tscn"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	Model.start()
	var c := RigidBody3D.new()
	c.name = "RV"
	c.set_script(load("res://glovebox/mods/rv/car.gd"))
	_scene = PackedScene.new()
	_scene.pack(c)
	c.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("RV", SCENE, "A camper with a kitchen, a bathroom and beds. Drive it, or live in it.", "Vehicles")
	var pic := "res://glovebox/mods/rv/rv.png"
	if FileAccess.file_exists(pic):
		glovebox.items[-1]["picture"] = pic
