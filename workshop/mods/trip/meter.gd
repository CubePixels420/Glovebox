extends Node
# Counts the metres. One of these is in every world.

const FASTEST := 260.0       # m/s. More than that in one step is waking up somewhere else

var metres := 0.0
var _known := false
var _t := 0.0
var _was := Vector3.INF

func _enter_tree() -> void:
	add_to_group(&"saveable")

func save_data() -> Dictionary:
	return { metres = metres }

func load_data(d: Dictionary) -> void:
	var m: Variant = d.get("metres")
	if (m is float or m is int) and is_finite(float(m)):
		metres = maxf(float(m), 0.0)
		_known = true

func _physics_process(dt: float) -> void:
	var needs := get_parent().get_node_or_null(^"Needs")
	var p: Variant = needs.get("player") if needs else null
	if not is_instance_valid(p) or not p is Node3D or not (p as Node3D).is_inside_tree():
		_was = Vector3.INF
		return
	_t += dt
	if not _known and _t > 2.0:      # nothing saved: what the game has counted until now
		_known = true
		var st: Variant = needs.get("stats")
		if st is Dictionary:
			metres += 1000.0 * (float(st.get("km_driven", 0.0)) + float(st.get("km_walked", 0.0)))
	var now := FloatingOrigin.to_world_of(p, (p as Node3D).global_position)
	var by := (now - _was).length() if _was != Vector3.INF else 0.0
	_was = now
	if by > 0.002 and by < FASTEST * dt and float(needs.get("_dead_t")) < 0.0:
		metres += by
