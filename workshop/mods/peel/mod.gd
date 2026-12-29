extends Node
# Puts the Peel P50 in the spawn list.

const Model := preload("model.gd")
const SCENE := "res://glovebox/mods/peel/peel.tscn"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	Model.start()
	var c := RigidBody3D.new()
	c.name = "PeelP50"
	c.set_script(load("res://glovebox/mods/peel/car.gd"))
	_scene = PackedScene.new()
	_scene.pack(c)
	c.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("Peel P50", SCENE, "The smallest car ever made. One seat, one door, three wheels.", "Vehicles")
	var pic := "res://glovebox/mods/peel/peel.png"
	if FileAccess.file_exists(pic):
		glovebox.items[-1]["picture"] = pic
