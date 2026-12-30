extends Node
# Another player's body is walked along here by your own game, with its own ground, and pulled to where their game says it is.
# If the ground is higher or lower over there than here (a mod's floor, a thing that isn't on their computer, a place that isn't built the
# same), it's pushed out of the ground and pulled back into it, many times a second. They don't notice, everybody else does.
# When that happens, their body simply goes where they say it is for a while, only never under the ground here.

const TURN := 0.03      # metres up or down in one step that count
const TURNS := 5        # so many times up and down...
const IN := 0.8         # ...within so many seconds
const SLOW_TURNS := 4   # and somebody who stands still: so many big ones...
const SLOW_IN := 4.0    # ...within so many seconds
const OFF := 0.28       # metres too high or low, on average
const FIRST := 4.0      # seconds it lasts, and twice as long every time it was still wrong
const MOST := 64.0
const QUIET := 0.3      # seconds without news from them before they stop

var glovebox: Node
var _who := {}          # id: what we know about a player
var _after: Node

class After extends Node:
	var feet: Node
	func _physics_process(dt: float) -> void:
		feet.call("_look", dt)

func _ready() -> void:
	process_physics_priority = -100         # before they move
	add_to_group(&"origin_shift")
	_after = After.new()
	_after.name = "After"
	_after.feet = self
	_after.process_physics_priority = 200   # and once they have
	add_child(_after)

func _others() -> Array[Node3D]:
	var out: Array[Node3D] = []
	var net := get_node_or_null(^"/root/Net")
	if net == null or not bool(net.call("is_online")):
		_who.clear()
		return out
	for peer: int in net.get("players"):
		if peer == int(net.call("my_id")):
			continue
		var p := net.call("player_node", peer) as Node3D
		if p and p.get("remote") == true and "hold_still" in p and p.get("_net_error") is Vector3:
			out.append(p)
	return out

# How fast they say they go. The body forgets that when it's held, so it's read here first.
func _physics_process(dt: float) -> void:
	for p in _others():
		var id := p.get_instance_id()
		if not _who.has(id):
			_who[id] = { y = p.global_position.y, up = 0.0, turns = [], big = [], off = 0.0, at = Vector3.ZERO, to = Vector3.ZERO, t = 0.0, hold = 0.0, long = FIRST, v = Vector3.ZERO, quiet = 0.0, since = 99.0 }
		var w: Dictionary = _who[id]
		if w.hold <= 0.0:
			_turned(p, w)          # what the news from them did since the last step
		if w.hold > 0.0:
			w.quiet += dt
			if float(p.get("_net_quiet")) == 0.0:          # news
				w.to = p.global_position + (p.get("_net_error") as Vector3)
				w.v = p.get("velocity")
				w.quiet = 0.0
			elif w.quiet > QUIET:
				w.v = Vector3.ZERO
			p.set("_net_error", Vector3.ZERO)
			p.set("_net_off_n", 0)
	for id: int in _who.keys():
		if not is_instance_id_valid(id):
			_who.erase(id)

func _look(dt: float) -> void:
	for p in _others():
		var w: Variant = _who.get(p.get_instance_id())
		if w == null:
			continue
		w.t += dt
		var walks: bool = int(p.get("mode")) == CharacterController.Mode.WALK
		if w.hold > 0.0:
			w.hold -= dt
			if w.hold <= 0.0 or not walks:
				w.hold = 0.0
				w.since = 0.0
				w.turns.clear()
				w.big.clear()
				w.off = 0.0
				p.set("hold_still", false)
				p.set("velocity", w.v)
			else:
				_carry(p, w, dt)
			w.y = p.global_position.y
			continue
		w.since += dt
		var far: bool = absf(p.global_position.y - w.y) > 2.5
		_turned(p, w)              # and what their step here did
		if not walks or p.get("_ride") != null or p.get("hold_still") == true or far:
			w.turns.clear()
			w.off = 0.0
			continue
		while not w.turns.is_empty() and w.t - w.turns[0] > IN:
			w.turns.pop_front()
		w.off = lerpf(w.off, absf((p.get("_net_error") as Vector3).y), 1.0 - exp(-dt * 2.5))
		while not w.big.is_empty() and w.t - w.big[0] > SLOW_IN:
			w.big.pop_front()
		if (p.get("_net_stood") as Vector3) == Vector3.INF:
			w.big.clear()
		if w.turns.size() >= TURNS or w.big.size() >= SLOW_TURNS or w.off > OFF:
			_hold(p, w)

func _carry(p: Node3D, w: Dictionary, dt: float) -> void:
	w.to += w.v * dt
	var want: Vector3 = w.to
	var q := PhysicsRayQueryParameters3D.create(want + Vector3.UP * 1.3, want, Layers.WORLD)
	q.exclude = [(p as CollisionObject3D).get_rid()]
	var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and (hit.normal as Vector3).y > 0.6:
		want.y = hit.position.y
	w.at += w.v * dt
	w.at = want if w.at.distance_to(want) > 3.0 else (w.at as Vector3).lerp(want, 1.0 - exp(-dt * 12.0))
	p.global_position = w.at

func on_origin_shift(offset: Vector3) -> void:
	for id: int in _who:
		_who[id].at -= offset
		_who[id].to -= offset
		_who[id].y -= offset.y

func _turned(p: Node3D, w: Dictionary) -> void:
	var dy: float = p.global_position.y - w.y
	w.y = p.global_position.y
	if absf(dy) > TURN:
		if dy * w.up < 0.0:
			w.turns.append(w.t)
			if absf(dy) > 0.2:
				w.big.append(w.t)
		w.up = dy

func _hold(p: Node3D, w: Dictionary) -> void:
	w.long = minf(w.long * 2.0, MOST) if w.since < 3.0 else FIRST
	w.hold = w.long
	w.v = p.get("velocity")
	w.quiet = 0.0
	w.at = p.global_position
	w.to = p.global_position + (p.get("_net_error") as Vector3)
	w.turns.clear()
	w.big.clear()
	w.off = 0.0
	p.set("hold_still", true)
	var at := FloatingOrigin.to_world_of(p, p.global_position)
	var land := get_tree().get_first_node_in_group(&"alapok_terrain")
	var ground: float = land.call("height_at", p.global_position) - p.global_position.y if land and land.has_method("height_at") else NAN
	var q := PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP * 1.2, p.global_position + Vector3.DOWN * 1.5, Layers.WORLD | Layers.VEHICLES | Layers.PROPS)
	q.exclude = [(p as CollisionObject3D).get_rid()]
	var hit := p.get_world_3d().direct_space_state.intersect_ray(q)
	glovebox.once("feet%d_%d" % [roundi(at.x / 20.0), roundi(at.z / 20.0)], "Steadied another player at %.0f, %.1f, %.0f: the ground there is different on their computer. Here the land is %.2f m above their feet, and they stand on %s." % [at.x, at.y, at.z, ground,
			"%s, %.2f m above them" % [str((hit.collider as Node).name), hit.position.y - p.global_position.y] if not hit.is_empty() else "nothing"])
