extends Node
# Puts the rescue helicopter in the spawn list. Everything it has in common with the other helicopters is in heli/.

const DIR := "res://glovebox/mods/heli-rescue/"
const BASE := "res://glovebox/mods/heli/kinds.gd"
# What's the same in every cockpit comes from the first helicopter. This one's seats are higher up and further forward.
const UP := Vector3(0, 0.19, -0.38)
const OUT := 0.03

var glovebox: Node

func _ready() -> void:
	if not FileAccess.file_exists(BASE):
		glovebox.say("The rescue helicopter needs the Helicopter mod.")
		return
	var borrow := {}
	for n: String in ["Dash", "DashTrim", "Gauges", "Needle_1", "Needle_2", "Needle_3", "Needle_4", "Needle_5", "Needle_6", "Lamp_Warn", "RadioPlace"]:
		borrow[n] = Transform3D(Basis(), UP)
	for n: String in ["Seat_1", "Cyclic_L", "Pedal_L1", "Pedal_L2"]:
		borrow[n] = Transform3D(Basis(), UP + Vector3(-OUT, 0, 0))
	for n: String in ["Seat_2", "Cyclic_R", "Pedal_R1", "Pedal_R2"]:
		borrow[n] = Transform3D(Basis(), UP + Vector3(OUT, 0, 0))
	borrow["Collective_L"] = Transform3D(Basis(), UP + Vector3(-0.058, 0, 0))
	for n: String in ["Overhead", "Switch_Cabin", "Switch_Search", "Switch_Gyro", "Lever_Brake"]:
		borrow[n] = Transform3D(Basis(), Vector3(0, 0.180, -0.30))
	borrow["Lamp_Dome"] = Transform3D(Basis(), Vector3(0, 0.308, -0.20))
	(load(BASE) as GDScript).call("add", self, { dir = DIR, scene = DIR + "heli-rescue.tscn", script = DIR + "ship.gd", name = "RescueHelicopter", label = "Rescue helicopter",
		about = "Five seats, sliding doors and a winch. Space goes up, Ctrl goes down. Page Down lets the cable down, Page Up pulls it up, End hooks something on. Somebody on the ground can sit on the seat at the end of it.",
		picture = DIR + "icon.png", files = ["ship.glb"], borrow = borrow })
