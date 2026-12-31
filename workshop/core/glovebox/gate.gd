extends "res://addons/alapok_net/net.gd"
# The game's own network node, with a doorman. A host used to spawn and delete whatever anyone in his game asked for.
# Now he first looks at what that player may do. See rights.gd.

var doorman: Node

# Since the last days of 2026 the game has a switch of its own, that lets everybody who joins use developer mode or nobody. Nobody means:
# who tries is taken away by ghosts. Whoever was picked under Players counts as somebody the switch is on for.

@rpc("any_peer", "call_remote", "reliable")
func _req_spawn(path: String, pos: Vector3, origin: Vector3i, rot: Quaternion, data: Dictionary) -> void:
	if not is_instance_valid(doorman):
		super(path, pos, origin, rot, data)
		return
	var peer := multiplayer.get_remote_sender_id()
	if not bool(doorman.call("spawn_ok", peer, path)):
		if not bool(doorman.call("lets", peer, "spawn")):
			_say_no(peer)
		return
	var open: Variant = get("_allowed_spawns")
	var dev: Variant = get("_dev_spawns")
	var lent: bool = open is Dictionary and dev is Dictionary and dev.has(path) and not open.has(path) and bool(doorman.call("lets", peer, "spawn"))
	if lent:
		open[path] = true
	super(path, pos, origin, rot, data)
	if lent:
		open.erase(path)

@rpc("any_peer", "call_remote", "reliable")
func _req_despawn(id: int, force: = false) -> void:
	if not is_instance_valid(doorman):
		super(id, force)
		return
	var peer := multiplayer.get_remote_sender_id()
	if not bool(doorman.call("delete_ok", peer, id, force)):
		_say_no(peer)
	elif force and bool(doorman.call("lets", peer, "delete")) and bool(doorman.call("gone_ok", id)):
		despawn(id)
	else:
		super(id, force)

# What the game does with somebody who may not.
func _say_no(peer: int) -> void:
	if has_method("refuse_dev") and bool(doorman.get("ghosts")):
		call("refuse_dev", peer)
