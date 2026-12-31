extends Node
# Puts the old plane in the spawn list.

const DIR := "res://glovebox/mods/plane/"
const SCENE := DIR + "plane.tscn"
const Model := preload("model.gd")

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	Model.start()
	# Other mods change what a car is while they load, so this waits for them.
	_make.call_deferred()
	glovebox.add_item("Old plane", SCENE, "Sit on the left. Hold Space for more throttle, Ctrl for less and to brake on the ground. W nose down, S nose up, A and D roll, the left and right arrows are the rudder. It wants about 100 km/h to take off.", "Vehicles")
	glovebox.add_slider("plane_quick", "Old plane: how fast it answers", "In percent. Lower is calmer and heavier, higher rolls and turns quicker.", 50.0, 200.0, 10.0, 100.0, func(v: float) -> void: (load(DIR + "flight.gd") as GDScript).set("quick", v / 100.0))
	glovebox.items[-1]["found"] = { chance = 0.0 }           # nowhere but at the airfields, it needs the room
	if FileAccess.file_exists(DIR + "plane.png"):
		glovebox.items[-1]["picture"] = DIR + "plane.png"

func _make() -> void:
	var c := RigidBody3D.new()
	c.name = "OldPlane"
	c.set_script(load(DIR + "plane.gd"))
	_scene = PackedScene.new()
	_scene.pack(c)
	c.free()
	_scene.take_over_path(SCENE)
