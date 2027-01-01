extends Node
# Puts the limousine in the spawn list.

const Model := preload("model.gd")
const SCENE := "res://glovebox/mods/limo/limo.tscn"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	if not ResourceLoader.exists("res://assets/items/cars/full/car05_full/car05_full.tscn"):
		return
	Model.start()
	var c := RigidBody3D.new()
	c.name = "Limousine"
	c.set_script(load("res://glovebox/mods/limo/car.gd"))
	_scene = PackedScene.new()
	_scene.pack(c)
	c.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("Limousine", SCENE, "Six meters long, eight seats. In the back are a sofa, a bar with two fridges, curtains, a partition to the driver, a starry ceiling and lights in six colors. The knob on the bar changes the lights.", "Vehicles")
	var pic := "res://glovebox/mods/limo/limo.png"
	if FileAccess.file_exists(pic):
		glovebox.items[-1]["picture"] = pic
