extends Node
# Puts the SUV in the spawn list.

const Model := preload("model.gd")
const RV := preload("res://glovebox/mods/rv/model.gd")
const SCENE := "res://glovebox/mods/suv/suv.tscn"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	RV.start()
	Model.start()
	var c := RigidBody3D.new()
	c.name = "SUV"
	c.set_script(load("res://glovebox/mods/suv/car.gd"))
	_scene = PackedScene.new()
	_scene.pack(c)
	c.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("SUV", SCENE, "A big square one from the nineties with a V8 and four driven wheels. Seven seats, a tailgate and a ball for a trailer.", "Vehicles")
	var pic := "res://glovebox/mods/suv/suv.png"
	if FileAccess.file_exists(pic):
		glovebox.items[-1]["picture"] = pic
