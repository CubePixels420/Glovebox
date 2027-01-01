extends Node
# When the host leaves and nobody takes the game over, the game throws away the body you had as a guest and puts you in the one that was
# there from the start. It only tells everything about your new body when one is spawned, and this one isn't. Then the crosshair, your fists and
# your needs belong to somebody who's gone: no icons, no punches. Here they're told after all.

const EVERY := 0.5

var glovebox: Node
var _t := 0.0

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = EVERY
	var sc := get_tree().current_scene
	if sc == null or not sc.has_method("_on_net_spawned") or not "player" in sc:
		return
	var hud := sc.get_node_or_null(^"Hud")
	if hud == null or not "interactor" in hud:
		return
	var mine: Array[Node] = []
	for p in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true and p.is_inside_tree() and not p.is_queued_for_deletion() and sc.is_ancestor_of(p):
			mine.append(p)
	if mine.size() != 1:             # somewhere in between
		return
	var me := mine[0]
	var it: Variant = hud.get("interactor")
	if is_instance_valid(it) and it is Node and me.is_ancestor_of(it):
		return
	var was: Variant = sc.get("player")
	if is_instance_valid(was) and is_same(was, me):
		sc.set("player", null)       # or it thinks there's nothing to do
	sc.call("_on_net_spawned", me)
	it = hud.get("interactor")
	if not is_instance_valid(it) or not me.is_ancestor_of(it):
		sc.set("player", me)
		glovebox.once("self", "Your hands belong to a player who's gone, and the game didn't take the new ones.")
		return
	glovebox.say("The host left and you got another body: your hands, the crosshair and your needs work with it again.")
	# Still dead? Then the new one lies there too until you press Respawn.
	var needs := sc.get_node_or_null(^"Needs")
	if needs and float(needs.get("_dead_t") if needs.get("_dead_t") != null else -1.0) >= 0.0 and needs.has_method("_hold_still"):
		needs.call("_hold_still", true)
