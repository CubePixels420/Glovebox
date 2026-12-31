extends Node
# Puts the helicopter in the spawn list.

const DIR := "res://glovebox/mods/heli/"
const SCENE := DIR + "heli.tscn"
const Model := preload("model.gd")

var glovebox: Node
var _boom := true
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	Model.start()
	# Other mods change what a car is while they load, so this waits for them.
	_make.call_deferred()
	glovebox.add_item("Helicopter", SCENE, "Sit in front on the left. Space starts it and goes up, Ctrl goes down, W and S tilt it, A and D turn it. Let go of everything and it stays where it is.", "Vehicles")
	glovebox.add_switch("heli_boom", "Helicopters explode when they crash", "When one falls out of the sky or flies into a mountain, it blows up and burns out. In multiplayer it goes by the settings of whoever flies it.", true, func(on: bool) -> void:
		_boom = on
		if _scene:
			_tell())
	glovebox.items[-1]["found"] = { garage = false }       # it wouldn't get out of there
	if FileAccess.file_exists(DIR + "heli.png"):
		glovebox.items[-1]["picture"] = DIR + "heli.png"

func _make() -> void:
	var c := RigidBody3D.new()
	c.name = "Helicopter"
	c.set_script(load(DIR + "heli.gd"))
	_scene = PackedScene.new()
	_scene.pack(c)
	c.free()
	_scene.take_over_path(SCENE)
	_tell()

func _tell() -> void:
	(load(DIR + "heli.gd") as GDScript).set("explodes", _boom)
