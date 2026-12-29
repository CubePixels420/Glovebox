extends "res://addons/alapok_net/net.gd"
# The game's own network node, with a doorman. A host used to spawn and delete whatever anyone in his game asked for.
# Now he first looks at what that player may do. See rights.gd.

var doorman: Node

@rpc("any_peer", "call_remote", "reliable")
func _req_spawn(path: String, pos: Vector3, origin: Vector3i, rot: Quaternion, data: Dictionary) -> void:
	if not is_instance_valid(doorman) or bool(doorman.call("spawn_ok", multiplayer.get_remote_sender_id(), path)):
		super(path, pos, origin, rot, data)

@rpc("any_peer", "call_remote", "reliable")
func _req_despawn(id: int, force: = false) -> void:
	if not is_instance_valid(doorman) or bool(doorman.call("delete_ok", multiplayer.get_remote_sender_id(), id, force)):
		super(id, force)
