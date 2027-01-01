extends "res://glovebox/mods/rv/stow.gd"
# What fits in the bar. The last number is how far in front of it you reach in: the bar is solid for the game.

const HERE := [
	[["BarDrawerA"], Vector3(0.475, 0.166, 0.412), Vector3(0.66, 0.238, 0.675), "up", "drawer", 0.02],
	[["BarDrawerB"], Vector3(0.475, 0.166, 1.505), Vector3(0.66, 0.238, 1.768), "up", "drawer", 0.02],
	[["BarDoorA"], Vector3(0.465, -0.076, 0.368), Vector3(0.685, 0.142, 0.705), "left", "cupboard", 0.10],
	[["BarDoorB"], Vector3(0.465, -0.076, 1.475), Vector3(0.685, 0.142, 1.812), "left", "cupboard", 0.10],
	[["BarFridgeA"], Vector3(0.405, -0.070, 0.736), Vector3(0.680, 0.232, 1.075), "left", "fridge", 0.05],
	[["BarFridgeB"], Vector3(0.405, -0.070, 1.105), Vector3(0.680, 0.232, 1.444), "left", "fridge", 0.05],
]

func plan() -> Array:
	return HERE
