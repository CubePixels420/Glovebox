extends Node
# Puts the army helicopter in the spawn list. What flies it comes from the Helicopter mod.

const DIR := "res://glovebox/mods/heli-army/"
const BASE := "res://glovebox/mods/heli/kinds.gd"
const Place := preload("place.gd")
const Mount := preload("gun_mount.gd")

var glovebox: Node

func _ready() -> void:
	if not FileAccess.file_exists(BASE):
		glovebox.say("The army helicopter needs the Helicopter mod.")
		return
	(load(BASE) as GDScript).call("add", self, { dir = DIR, scene = DIR + "heli-army.tscn", script = DIR + "ship.gd", name = "ArmyHelicopter", label = "Army helicopter",
		about = "Seven seats, open at both sides, with a gun in each door. Sit at a gun and hold the left button to fire where you look. With nobody at the guns the pilot fires both straight ahead. On the ground, click the ammo boxes to fill them.",
		picture = DIR + "icon.png", files = ["ship.glb"], borrow = Place.borrowed() })
	glovebox.add_item("Minigun", func() -> Dictionary: return { scene = Mount.PART, data = Mount.data(2000) }, "Six barrels and 2000 rounds, and very heavy. Hold the left button to fire it from the hip. It fits on the gun mounts of the army helicopter: hold it there and press F. The ammo boxes in there fill it.", "Weapons")
	glovebox.items[-1]["picture"] = DIR + "minigun.png"
	glovebox.items[-1]["found"] = { chance = 0.0 }
