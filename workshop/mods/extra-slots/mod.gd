extends Node
# More places in the inventory. hud.gd does the work, on top of the game's own.

const HUD := "res://addons/tld_items/tld_hud.gd"

var glovebox: Node

func _ready() -> void:
	var s := load((get_script() as Script).resource_path.get_base_dir().path_join("hud.gd")) as GDScript if ResourceLoader.exists(HUD) else null
	if s == null or not s.can_instantiate():
		glovebox.say("The extra slots didn't load, so you have the usual ones.")
		return
	s.take_over_path(HUD)
	glovebox.add_slider("extra_slots", "Extra slots", "More places in your inventory, on the keys after 4. If you take one away while there's something in it, it stays until that's out.", 0, s.get("MOST"), 1, 1, func(v: float) -> void:
		s.set("extra", int(v)))
