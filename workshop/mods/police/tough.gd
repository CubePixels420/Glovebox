extends "res://addons/tld_items/tld_glass.gd"
# The windows of a police car take five hits. The first one cracks them, and until the fifth no bullet gets through (cage.gd).

const SHOTS := 5
var _shots := {}              # pane: how often it was hit

func _apply(key: String, local: Vector3, dir: Vector3, power: float, quiet: bool, to_state: int = -1, look: int = -1) -> void:
	var r: Array = _resolve(key) if to_state < 0 else []
	if r.is_empty() or not _police(r[0]) or int((_state.get(key, [0]) as Array)[0]) >= 2:
		_shots.erase(key)
		super(key, local, dir, power, quiet, to_state, look)
		return
	var keys: Array[String] = [key]
	for o: Array in _twins(r[0], int(r[1])):
		keys.append(str(o[2]))
	var was := int((_state.get(key, [0]) as Array)[0])
	var n := 0
	if was == 1:                 # whole again after a repair: from the start
		n = 1
		for k in keys:
			n = maxi(n, int(_shots.get(k, 0)))
	n += 1
	for k in keys:
		_shots[k] = n
	if n >= SHOTS:
		for k in keys:
			_shots.erase(k)
		super(key, local, dir, power, quiet, 2, look)
	elif was == 0:
		super(key, local, dir, power, quiet, -1, look)
	elif not quiet:
		_sound((r[0] as Node3D).global_transform * local, false)

func _police(mi: Node) -> bool:
	var top := _top_of(mi as MeshInstance3D)
	var b := top.get_node_or_null(^"GloveboxPolice") if top else null
	return b != null and b.get("on") == true
