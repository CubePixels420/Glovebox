extends "res://glovebox/mods/rv/fit.gd"
# Everything in the camper that opens, slides or turns. It works the way it does in the RV.

const Camper := preload("model.gd")

func moves() -> Dictionary:
	return Camper.moves

func _title(n: String) -> String:
	return "hatch" if n == "HatchLeft" else super(n)
