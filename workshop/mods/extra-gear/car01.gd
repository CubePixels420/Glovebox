extends "res://addons/tld_items/car01_vehicle.gd"
# The starter car's fifth gear. Everything else about it is the game's own.

const TALL := 0.78          # of the fourth

class Shift extends "res://addons/tld_items/tld_gearshift.gd":
	func step(car: Vehicle, gas: float, brake: float, tops: Array, back_top: float, pulls: bool, dt: float) -> void:
		if car.has_meta(&"glovebox_gear"):
			tops.append(car.call("extra_top"))
		elif int(car.get("gear")) > tops.size():
			car.set("gear", tops.size())
		super(car, gas, brake, tops, back_top, pulls, dt)

func _init() -> void:
	shift = Shift.new()

# The car can go faster with it, but the gears it always had end where they did.
func gear_top(g: int) -> float:
	var t := super(g) / float(get_meta(&"glovebox_gear", 1.0))
	return t / TALL if g > GEAR_RATIOS.size() and has_meta(&"glovebox_gear") else t

func extra_top() -> float:
	return gear_top(GEAR_RATIOS.size() + 1)
