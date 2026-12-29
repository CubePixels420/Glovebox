extends Node
# A small example mod: a switch on the settings page that turns the gravity down for everything loose, cars included.

var glovebox: Node        # filled in by Glovebox before _ready

func _ready() -> void:
	glovebox.add_switch("low_gravity", "Low gravity", "Cars and loose things fall slowly. In multiplayer, each player needs the same setting.", false, _changed)

func _changed(on: bool) -> void:
	var space := get_viewport().find_world_3d().space
	var normal := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY, normal * (0.25 if on else 1.0))
