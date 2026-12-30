extends "res://addons/tld_items/tld_exhaustbow.gd"
# The game's bow. What it shoots doesn't go through a partition either.

const Shield := preload("shield.gd")

func hit_player(o: Node, at: Vector3, dir: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam and not Shield.first(get_tree(), cam.global_position, at).is_empty():
		return true
	return super(o, at, dir)
