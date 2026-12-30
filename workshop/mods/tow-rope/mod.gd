extends Node
# A tow rope: one hook on the front of a car, the other one on the hitch of another car.

const DIR := "res://glovebox/mods/tow-rope/"
const SCENE := DIR + "rope.tscn"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	var r := RigidBody3D.new()
	r.name = "TowRope"
	r.set_script(load(DIR + "rope.gd"))
	for k in r.get_children():
		r.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(r)
	r.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("Tow rope", SCENE, "Hold it, look at the front of a car and click, then at the hitch of another car and click again. Then drive. To take it off, look at the rope or a hook and press F.", "Vehicle parts")
	glovebox.items[-1]["picture"] = DIR + "rope.png"
	glovebox.items[-1]["found"] = { chance = 1.5, big = false }
