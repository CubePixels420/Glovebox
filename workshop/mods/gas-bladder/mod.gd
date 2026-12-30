extends Node
# Gas you drink stays gas. It sits in the pee bar until you pee, and it goes back into a tank or a can when you aim there.

var glovebox: Node
var ours: Array[GDScript] = []

func _ready() -> void:
	var here := (get_script() as Script).resource_path.get_base_dir()
	for e: Array in [["needs.gd", "res://addons/tld_items/tld_needs.gd"], ["fluids.gd", "res://addons/tld_items/tld_fluids.gd"]]:
		var s := load(here.path_join(e[0])) as GDScript if ResourceLoader.exists(e[1]) else null
		if s == null or not s.can_instantiate():
			glovebox.say("%s didn't load, so gas works the usual way." % e[0])
			return
		ours.append(s)
	ours[0].take_over_path("res://addons/tld_items/tld_needs.gd")
	ours[1].take_over_path("res://addons/tld_items/tld_fluids.gd")
	glovebox.add_switch("gas_bladder", "Drink gas and pee it back out", "Gas and diesel you drink go into the pee bar instead of hurting you. Aim at an open fuel tank or a can and pee to put it back. Two litres at most.", true, func(on: bool) -> void:
		for s in ours:
			s.set("gas_on", on))
	glovebox.add_switch("pee_fuel", "Engines run on pee", "Open the fuel cap, aim at it and pee. It goes in the tank and the engine burns it.", true, func(on: bool) -> void:
		ours[0].set("pee_on", on))
