extends Node
# Puts the falling and drowning on everybody who works or drives around here.

const Fall := preload("fall.gd")
const NAME := "GloveboxFall"

var glovebox: Node
var _t := 0.0

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.4
	for m: Node in get_tree().get_nodes_in_group(&"tld_munkas"):
		if m is CharacterBody3D and not m.has_node(NodePath(NAME)):
			var f := Fall.new()
			f.name = NAME
			f.set("man", m)
			m.add_child(f)
