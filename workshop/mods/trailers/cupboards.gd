extends "res://glovebox/mods/rv/stow.gd"
# What fits in the camper's cupboards. The last number is how far in front of it you reach in: the furniture is solid for the game.

const HERE := [
	[["KitchenDrawer"], Vector3(-0.82, 1.151, 0.20), Vector3(-0.44, 1.24, 0.80), "up", "drawer", 0.02],
	[["KitchenDoorA"], Vector3(-0.89, 0.605, 0.175), Vector3(-0.44, 0.848, 0.495), "right", "cupboard", 0.035],
	[["KitchenDoorA"], Vector3(-0.89, 0.870, 0.175), Vector3(-0.44, 1.105, 0.495), "right", "cupboard", 0.035],
	[["KitchenDoorB"], Vector3(-0.89, 0.605, 0.52), Vector3(-0.44, 0.848, 0.72), "right", "cupboard", 0.035],
	[["KitchenDoorB"], Vector3(-0.89, 0.870, 0.52), Vector3(-0.44, 1.105, 0.72), "right", "cupboard", 0.035],
	[["OvenDoor"], Vector3(-0.85, 0.836, 0.90), Vector3(-0.44, 0.978, 1.37), "right", "oven", 0.035],
	[["OvenDoor"], Vector3(-0.85, 0.992, 0.90), Vector3(-0.44, 1.135, 1.37), "right", "oven", 0.035],
	[["UpperDoor1"], Vector3(-0.895, 2.078, 0.165), Vector3(-0.635, 2.332, 0.585), "right", "cupboard", 0.03],
	[["UpperDoor2"], Vector3(-0.895, 2.078, 0.615), Vector3(-0.635, 2.332, 1.03), "right", "cupboard", 0.03],
	[["UpperDoor3"], Vector3(-0.895, 2.078, 1.06), Vector3(-0.635, 2.332, 1.48), "right", "cupboard", 0.03],
	[["FridgeDoor"], Vector3(0.485, 0.850, 0.845), Vector3(0.89, 1.068, 1.40), "left", "fridge", 0.07],
	[["FridgeDoor"], Vector3(0.485, 1.082, 0.845), Vector3(0.89, 1.318, 1.40), "left", "fridge", 0.07],
	[["FridgeTopDoor"], Vector3(0.465, 1.410, 0.82), Vector3(0.89, 1.965, 1.425), "left", "cupboard", 0.05],
	[["FridgeTopDoor"], Vector3(0.475, 2.063, 0.82), Vector3(0.89, 2.33, 1.425), "left", "cupboard", 0.05],
	[["DinetteDoorL1"], Vector3(-0.895, 0.53, -0.83), Vector3(-0.485, 0.845, -0.43), "right", "cupboard", 0.03],
	[["DinetteDoorL2"], Vector3(-0.895, 0.53, -0.395), Vector3(-0.485, 0.845, 0.01), "right", "cupboard", 0.03],
	[["DinetteDoorR1"], Vector3(0.485, 0.53, -0.83), Vector3(0.895, 0.845, -0.43), "left", "cupboard", 0.03],
	[["DinetteDoorR2"], Vector3(0.485, 0.53, -0.395), Vector3(0.895, 0.845, 0.01), "left", "cupboard", 0.03],
	[["BedDoor1", "HatchLeft"], Vector3(-0.895, 0.53, 1.63), Vector3(-0.285, 0.85, 2.32), "front", "cupboard", 0.05],
	[["BedDoor2"], Vector3(-0.26, 0.53, 1.63), Vector3(0.215, 0.85, 2.32), "front", "cupboard", 0.05],
	[["BedDoor3"], Vector3(0.555, 0.53, 1.63), Vector3(0.895, 0.85, 2.32), "front", "cupboard", 0.05],
]

func plan() -> Array:
	return HERE
