extends Node
# Dead scorpions are food. The game decides what's edible by name, so a dead scorpion gets the name of a crunchy snack.

const FOOD := "kiflike"     # a fifth of a full stomach, and it crunches

var glovebox: Node

func _ready() -> void:
	get_tree().node_added.connect(_added)

func _added(n: Node) -> void:
	if n is RigidBody3D and n.is_in_group(&"tld_scorpion_corpse") and not str(n.name).contains(FOOD):
		n.name = "%s_%s" % [n.name, FOOD]
		n.tree_exiting.connect(_gone.bind(n))

# Once it's eaten, the scorpion behind it goes too, or it would be back after loading.
func _gone(body: Node) -> void:
	if not body.is_queued_for_deletion():
		return
	var net := get_node_or_null(^"/root/Net")
	var online: bool = net != null and net.call("is_online")
	if online and not net.call("is_server"):
		return
	for s in get_tree().get_nodes_in_group(&"tld_scorpion"):
		if is_same(s.get("_corpse"), body) and not s.is_queued_for_deletion():
			var ent: Node = net.call("entity_of", s) if online else null
			if ent:
				net.call_deferred("despawn", ent.get("net_id"))
			else:
				s.queue_free()
