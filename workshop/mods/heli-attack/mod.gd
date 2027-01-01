extends Node
# Puts the attack helicopter in the spawn list. It flies like the first helicopter, see heli/kinds.gd.

const DIR := "res://glovebox/mods/heli-attack/"
const BASE := "res://glovebox/mods/heli/kinds.gd"

var glovebox: Node

func _ready() -> void:
	if not FileAccess.file_exists(BASE):
		glovebox.say("The attack helicopter needs the Helicopter mod.")
		return
	# Its cockpit sits further ahead and a little higher than the first one's, and the two in front sit further apart.
	var borrow := {}
	for n: String in ["Dash", "DashTrim", "Gauges", "Needle_1", "Needle_2", "Needle_3", "Needle_4", "Needle_5", "Needle_6", "Lamp_Warn", "RadioPlace"]:
		borrow[n] = Transform3D(Basis(), Vector3(0, 0.04, -1.20))
	for n: String in ["Seat_1", "Cyclic_L", "Collective_L", "Pedal_L1", "Pedal_L2"]:
		borrow[n] = Transform3D(Basis(), Vector3(-0.08, 0.04, -1.20))
	for n: String in ["Seat_2", "Cyclic_R", "Pedal_R1", "Pedal_R2"]:
		borrow[n] = Transform3D(Basis(), Vector3(0.08, 0.04, -1.20))
	for n: String in ["Overhead", "Switch_Cabin", "Switch_Search", "Switch_Gyro", "Lever_Brake"]:
		borrow[n] = Transform3D(Basis(), Vector3(0, 0.045, -1.07))
	borrow["Lamp_Dome"] = Transform3D(Basis(), Vector3(0, 0.10, -0.55))
	(load(BASE) as GDScript).call("add", self, { dir = DIR, scene = DIR + "heli-attack.tscn", script = DIR + "ship.gd", name = "AttackHelicopter", label = "Attack helicopter",
		about = "Flies like the other helicopters. In front, X changes between rockets, missiles and guns, and the left mouse button fires. Keep a missile's target in the middle of your view until the square turns red. The two behind them fire the miniguns where they look. Load the racks by clicking them on the ground.",
		picture = DIR + "icon.png", files = ["ship.glb"], borrow = borrow })
