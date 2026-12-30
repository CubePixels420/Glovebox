extends Node
# A switch that turns punching off. Left click still opens doors and works switches.

var glovebox: Node
var on := true
var boxing: Node
var fighter: Node

func _ready() -> void:
	var f := Node.new()
	f.set_script(load("res://glovebox/mods/punching/fingers.gd"))
	f.name = "Fingers"
	add_child(f)
	glovebox.add_switch("punching", "Punching", "Off: left click never throws a punch. It still opens doors and works switches.", true, func(v: bool) -> void:
		on = v
		_apply())
	get_tree().node_added.connect(func(n: Node) -> void:
		if n.name == &"Boxing" and "player" in n:
			n.ready.connect(_found.bind(n), CONNECT_ONE_SHOT))

func _found(n: Node) -> void:
	boxing = n
	fighter = n.get("player")
	_apply()

# Without a player to swing for, the game never raises the fists.
func _apply() -> void:
	if not is_instance_valid(boxing):
		return
	if on and is_instance_valid(fighter):
		boxing.set("player", fighter)
	elif not on:
		boxing.set("player", null)
