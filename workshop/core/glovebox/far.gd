extends Node
# Far down the road the game's own invisible walls go wrong. It builds the solid part of the raised pavement in tunnels, and the stone
# walls on bends, from points that count from the start of the map. Hundreds of kilometres out those numbers are too big for the physics
# to make the shapes from, and what it makes then is missing, or sticks out into the lanes. This builds the same body again with points
# that count from the body itself, and takes the game's one away.

const NAMES: Array[StringName] = [&"PavementCore", &"BendWall"]
const NEAR := 20000.0       # metres. Up to here the game's own are fine

var glovebox: Node
var made := 0

func _ready() -> void:
	get_tree().node_added.connect(_added)

func _added(n: Node) -> void:
	if n is StaticBody3D and n.name in NAMES and not n.has_meta(&"glovebox"):
		_again.call_deferred(n)

func _again(old: Variant) -> void:
	if not is_instance_valid(old) or not (old as Node).is_inside_tree() or (old as Node).is_queued_for_deletion():
		return
	var body := old as StaticBody3D
	var mid := Vector3.INF
	for c in body.get_children():
		if not c is CollisionShape3D:
			continue
		var s := (c as CollisionShape3D).shape as ConvexPolygonShape3D
		if s == null or s.points.is_empty() or c.transform != Transform3D.IDENTITY:      # the game has changed it
			return
		if mid == Vector3.INF:
			mid = s.points[0]
	if mid == Vector3.INF or mid.length() < NEAR:
		return
	var b := StaticBody3D.new()
	b.set_meta(&"glovebox", true)
	for k in body.get_meta_list():
		b.set_meta(k, body.get_meta(k))
	b.collision_layer = body.collision_layer
	b.collision_mask = body.collision_mask
	b.physics_material_override = body.physics_material_override
	b.transform = body.transform.translated_local(mid)
	for c in body.get_children():
		if c is CollisionShape3D:
			var pts := (c.shape as ConvexPolygonShape3D).points
			for i in pts.size():
				pts[i] -= mid
			var s := ConvexPolygonShape3D.new()
			s.points = pts
			var cs := CollisionShape3D.new()
			cs.shape = s
			b.add_child(cs)
		elif c is Node3D:                 # the stones you see
			body.remove_child(c)
			c.position -= mid
			b.add_child(c)
	var at := body.get_parent()
	var called := body.name
	at.remove_child(body)
	body.queue_free()
	b.name = called
	at.add_child(b)
	made += 1
	glovebox.once("far", "Far from the start: rebuilding the game's walls in tunnels and on bends, so they don't stick out into the road.")
