extends Node
# Guns work while you carry them, not only in shooting position. The game's own gun scripts do all the work; these only let them.

const GUN := "res://addons/tld_items/tld_firearm.gd"
const AIRGUN := "res://addons/tld_items/tld_airgun.gd"

var glovebox: Node
var guns: Array[GDScript] = []

func _ready() -> void:
	var here := (get_script() as Script).resource_path.get_base_dir()
	for e: Array in [["firearm.gd", GUN], ["airgun.gd", AIRGUN]]:
		var s := load(here.path_join(e[0])) as GDScript if ResourceLoader.exists(e[1]) else null
		if s and s.can_instantiate():
			s.take_over_path(e[1])
			guns.append(s)
		else:
			glovebox.say("%s didn't load, so that gun works the usual way." % e[0])
	glovebox.add_switch("loose_guns", "Shoot guns you carry", "Fire and reload without pressing Tab first. The shot goes where the gun points.", true, func(on: bool) -> void:
		for s in guns:
			s.set("loose_on", on))
