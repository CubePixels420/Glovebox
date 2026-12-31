extends Node
# Things out of mods used to be gone after loading a world. The game only makes something again when what it saved of it belongs to a scene
# and says where it was, and things that are put together in code don't. This adds that to every loose thing from a Glovebox mod.

var glovebox: Node

func _ready() -> void:
	get_tree().node_added.connect(_added)

func _added(n: Node) -> void:
	if not n is RigidBody3D or not n.scene_file_path.begins_with("res://glovebox/mods/") or n is Vehicle or n.is_in_group(&"vehicle"):
		return
	if n.get_node_or_null(^"SaveTransform") == null:
		var t := SaveTransform.new()
		n.add_child(t)
	_own(n)
	if not n.is_node_ready():
		n.ready.connect(_own.bind(n), CONNECT_ONE_SHOT)      # what it only makes then

static func _own(n: Node) -> void:
	for c in n.get_children():
		if c.owner == null and (c.is_in_group(&"saveable") or c is SaveTransform):
			c.owner = n
