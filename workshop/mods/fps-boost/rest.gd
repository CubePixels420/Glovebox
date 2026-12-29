extends Node
# Things you left far behind can stay awake for no reason: a pile that never quite settles, a car that rocks on a slope. The game then
# works out their physics all the time, wherever you are. Far away from everybody they're put to sleep. Come back or touch them and
# they wake up. It also counts what's awake, for log.txt.

const FAR := 250.0           # metres from the nearest player
const STILL := 0.7           # slower than this it may sleep right away
const PATIENCE := 20.0       # seconds before something faster is stopped too, if nobody drives it
const EVERY := 2.0

var on := true
var _all := {}               # id -> how long it has been moving about out there
var _t := 5.0
var rested := 0

func _ready() -> void:
	get_tree().node_added.connect(_added)
	for n in get_tree().root.find_children("*", "RigidBody3D", true, false):
		_added(n)

func _added(n: Node) -> void:
	if n is RigidBody3D:
		_all[n.get_instance_id()] = 0.0

func _players() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p: Node3D in get_tree().get_nodes_in_group(&"player"):
		out.append(p.global_position)
	return out

static func _gap(b: Node3D, who: Array[Vector3]) -> float:
	var d := INF
	for p in who:
		d = minf(d, b.global_position.distance_to(p))
	return d

static func _mine(b: Node) -> bool:
	var far: Variant = b.get("_remote")       # on some things that's the name of a function
	if far is bool and far:
		return false
	var e := b.get_node_or_null(^"NetEntity")
	return e == null or not e.has_method("is_local_owner") or bool(e.call("is_local_owner"))

func _physics_process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = EVERY
	var who := _players()
	if who.is_empty():
		return
	for id: int in _all.keys():
		var b := instance_from_id(id) as RigidBody3D
		if b == null:
			_all.erase(id)
			continue
		if not on or not b.is_inside_tree() or b.freeze or b.sleeping or not b.can_sleep or _gap(b, who) < FAR or not _mine(b):
			_all[id] = 0.0
			continue
		_all[id] += EVERY
		var slow := b.linear_velocity.length() < STILL and b.angular_velocity.length() < 1.5
		if slow or _all[id] > PATIENCE and not (b.has_method("driver") and b.call("driver") != null):
			b.linear_velocity = Vector3.ZERO
			b.angular_velocity = Vector3.ZERO
			b.sleeping = true
			rested += 1

# For log.txt: how many things there are, how many are awake, and what they are.
func words() -> String:
	var who := _players()
	var awake := 0
	var far := 0
	var names := {}
	for id: int in _all:
		var b := instance_from_id(id) as RigidBody3D
		if b == null or not b.is_inside_tree() or b.sleeping or b.freeze:
			continue
		awake += 1
		var away := not who.is_empty() and _gap(b, who) > FAR
		far += int(away)
		var n := (b.scene_file_path.get_file().get_basename() if b.scene_file_path != "" else str(b.name).rstrip("0123456789_")) + (" (far)" if away else "")
		names[n] = int(names.get(n, 0)) + 1
	var list := names.keys()
	list.sort_custom(func(a: String, c: String) -> bool: return names[a] > names[c])
	return "%d things, %d awake, %d of them far away, %d put to rest so far, %d nodes, %d players. Awake: %s" % [_all.size(), awake, far, rested, Performance.get_monitor(Performance.OBJECT_NODE_COUNT), who.size(), ", ".join(list.slice(0, 8).map(func(n: String) -> String: return "%d %s" % [names[n], n]))]
