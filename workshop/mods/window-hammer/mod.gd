extends Node
# Knows how the game keeps its broken windows, and puts them back. Shot door locks too.

const GAPS := "res://addons/tld_items/tld_glass_gaps.gd"
const DIR := "res://glovebox/mods/window-hammer/"
const SCENE := DIR + "hammer.tscn"
const TINK := "res://assets/shared/sounds/collide08.ogg"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	var h := RigidBody3D.new()
	h.name = "WindowHammer"
	h.set_script(load(DIR + "hammer.gd"))
	for k in h.get_children():
		h.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(h)
	h.free()
	_scene.take_over_path(SCENE)
	glovebox.add_item("Window hammer", SCENE, "Hold it, look at a broken window and click. The first tap puts the glass back, the second one takes the cracks away. It fixes shot door locks and knocks out dents too.", "Weapons")
	glovebox.items[-1]["picture"] = DIR + "hammer.png"

func _glass() -> Node:
	var scene := get_tree().current_scene
	var g := scene.get_node_or_null(^"Glass") if scene else null
	return g if g and g.has_method("_islands_of") and g.get("_state") is Dictionary else null

# The nearest cracked or broken pane on this line.
func find(from: Vector3, to: Vector3) -> Dictionary:
	var pane := _pane(from, to)
	for car in get_tree().get_nodes_in_group(&"vehicle"):
		var l := car.get_node_or_null(^"GloveboxLocks")
		if l == null or not l.has_method("broken_on") or (car as Node3D).global_position.distance_to(from) > 12.0:
			continue
		var hit: Dictionary = l.call("broken_on", from, to)
		if not hit.is_empty() and (pane.is_empty() or from.distance_to(hit.at) < from.distance_to(pane.at) + 0.1):
			return hit
	# What other mods let it fix: a bent propeller.
	for n in get_tree().get_nodes_in_group(&"glovebox_hammer"):
		var hit: Dictionary = n.call("hammer_seek", from, to)
		if not hit.is_empty() and (pane.is_empty() or from.distance_to(hit.at) < from.distance_to(pane.at) + 0.1):
			return hit
	return pane if not pane.is_empty() else _dent(from, to)

# Bent metal, when there's no window to fix there.
func _dent(from: Vector3, to: Vector3) -> Dictionary:
	var best := {}
	for car in get_tree().get_nodes_in_group(&"vehicle"):
		var d := car.get_node_or_null(^"GloveboxDents")
		if d == null or (car as Node3D).global_position.distance_to(from) > 14.0:
			continue
		var hit: Dictionary = d.call("seek", from, to)
		if not hit.is_empty() and (best.is_empty() or from.distance_to(hit.at) < from.distance_to(best.at)):
			best = hit
	return best

func _pane(from: Vector3, to: Vector3) -> Dictionary:
	var g := _glass()
	if g == null or (g.get("_state") as Dictionary).is_empty():
		return {}
	var best := {}
	var near := INF
	for w: WeakRef in g.get("_meshes"):
		var mi := w.get_ref() as MeshInstance3D
		if mi == null or not mi.is_visible_in_tree() or not (mi.has_meta(&"glass_gone") or mi.has_node(^"GlassCrack_0") or mi.get_child_count() > 0):
			continue
		if not bool(g.call("_seg_box", from, to, (mi.global_transform * (g.call("_box", mi) as AABB)).grow(0.05))):
			continue
		var inv := mi.global_transform.affine_inverse()
		var panes: Array = g.call("_islands_of", mi)
		for i in panes.size():
			var key := str(g.call("_key_of", mi, i))
			var state := int(((g.get("_state") as Dictionary).get(key, [0]) as Array)[0])
			if state < 1:
				continue
			var t: float = g.call("_seg_tris", inv * from, inv * to, mi, panes[i])
			if t < near:
				near = t
				best = { key = key, at = from.lerp(to, t), state = state }
	return best

func tap(hit: Dictionary) -> void:
	if hit.has("fix"):
		if is_instance_valid(hit.fix):
			hit.fix.call("hammer_mend")
		_sound(hit.at, true)
		return
	if hit.has("dents"):
		if is_instance_valid(hit.dents):
			hit.dents.call("mend", hit.i)
		return
	if hit.has("lock"):
		if is_instance_valid(hit.lock):
			hit.lock.call("mend", hit.door)
		_sound(hit.at, true)
		return
	_mend(str(hit.key), hit.at)
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		_mend_there.rpc(str(hit.key), int(hit.state))

@rpc("any_peer", "call_remote", "reliable")
func _mend_there(key: String, state: int) -> void:
	var g := _glass()
	if g and int(((g.get("_state") as Dictionary).get(key, [0]) as Array)[0]) == state:
		_mend(key, Vector3.INF)

# One step back: broken becomes cracked, cracked becomes whole. Both sides of the glass, like the game breaks them.
func _mend(key: String, at: Vector3) -> void:
	var g := _glass()
	var r: Array = g.call("_resolve", key) if g else []
	if r.is_empty():
		return
	var states: Dictionary = g.get("_state")
	var was: Array = states.get(key, [0])
	var panes: Array = [[r[0], r[1], key]] + (g.call("_twins", r[0], r[1]) as Array)
	# Only one side shows the cracks.
	var drawn: Array = g.call("_drawn_of", panes) if g.has_method("_drawn_of") else []
	var broken := false
	for e: Array in panes:
		var mi := e[0] as MeshInstance3D
		var i := int(e[1])
		var st: Array = states.get(e[2], [0])
		if int(st[0]) >= 2:
			broken = true
			_back(g, mi, i)
			var look := int(st[4]) if st.size() > 4 else 0
			states[e[2]] = [1, st[1], st[2], st[3], look, []]
			if drawn.has(e):
				g.call("_crack", mi, i, Vector3(st[1], st[2], st[3]), drawn[0], look, 0)
		elif int(st[0]) == 1:
			states.erase(e[2])
			for crack: Node in (g.call("_cracks_of", mi, i) as Array) if g.has_method("_cracks_of") else []:
				crack.queue_free()
	if broken:
		_fill_gaps(g, r[0])
	if at == Vector3.INF:
		at = (r[0] as Node3D).global_position
	_sound(at, int(was[0]) == 1)

# Where a window of a car is out, you can reach and climb through. So the hole goes too, and the ones that are still there are cut again.
func _fill_gaps(g: Node, mi: MeshInstance3D) -> void:
	var car: Variant = g.call("_top_of", mi)
	if not ResourceLoader.exists(GAPS) or not is_instance_valid(car) or not car is Node3D or not car.is_in_group(&"vehicle") or not g.has_method("_car_gap"):
		return
	(load(GAPS) as GDScript).call("whole", car)
	var states: Dictionary = g.get("_state")
	for k: String in states:
		if int((states[k] as Array)[0]) < 2:
			continue
		var r: Array = g.call("_resolve", k)
		if not r.is_empty() and is_same(g.call("_top_of", r[0]), car):
			g.call("_car_gap", [[r[0], r[1], k]])

func _back(g: Node, mi: MeshInstance3D, i: int) -> void:
	var gone: Dictionary = mi.get_meta(&"glass_gone", {})
	gone.erase(i)
	mi.set_meta(&"glass_gone", gone)
	if gone.is_empty():
		mi.mesh = mi.get_meta(&"glass_orig", mi.mesh)
	else:
		g.call("_hide", mi, gone.keys()[0])       # draws it again without the ones that are still gone
	# In a building the pane also keeps you out again.
	var box := (mi.global_transform * ((g.call("_islands_of", mi) as Array)[i].aabb as AABB)).grow(0.08)
	for w: Variant in mi.get_meta(&"glass_cols", []):
		var cs := (w as WeakRef).get_ref() as CollisionShape3D if w is WeakRef else null
		if cs and box.has_point(cs.global_position):
			cs.set_deferred(&"disabled", false)

func _sound(at: Vector3, whole: bool) -> void:
	if not ResourceLoader.exists(TINK) or get_tree().current_scene == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load(TINK)
	p.pitch_scale = 2.3 if whole else 1.7
	p.volume_db = -4.0
	p.max_distance = 25.0
	get_tree().current_scene.add_child(p)
	p.global_position = at
	p.finished.connect(p.queue_free)
	p.play()
