extends Node
# Outdoor carpets, lawn chairs and folding tables, and the camp that's sometimes set up next to an RV.

const Look := preload("look.gd")
const Hand := preload("hand.gd")
const Board := preload("board.gd")
const DIR := "res://glovebox/mods/camping/"
const RV := "res://glovebox/mods/rv/rv.tscn"
const CAMPS := 0.5           # of the RVs that stand around in the world have something next to them

var glovebox: Node
var _scenes: Array[PackedScene] = []
var _steps: AudioStreamPlayer
var _step_at := 0.0
var _board: Node

func _ready() -> void:
	_board = Board.new()
	add_child(_board)
	var things: GDScript = load(DIR + "furniture.gd")
	var kinds: Dictionary = things.get_script_constant_map().KINDS
	for k: String in Look.RUGS:
		_scene("carpet_" + k, "carpet.gd")
		glovebox.add_item(Look.RUGS[k][0], DIR + "carpet_%s.tscn" % k, "Up to 5 x 4 m. Hold it and click where one corner goes, then click where the opposite corner goes: that's how big it gets. Also on floors, in buildings and in cars. Hold E on it to roll it up, F takes it along. F on a car's floor makes the whole floor of it.")
		glovebox.items[-1]["picture"] = DIR + "carpet_%s.png" % k
		glovebox.items[-1]["found"] = { chance = 0.09, big = true, with = ["Lawn chair, green"] if k in ["desert", "green"] else ["Wooden folding table"] if k == "grey" else [] }
	var found := { chair_green = [0.14, ["Lawn chair, blue"]], chair_blue = [0.14, []], chair_orange = [0.14, ["Camping table"]],
			chair_wood = [0.2, ["Wooden folding table"]], table_wood = [0.12, []], table_camp = [0.16, []] }
	for k: String in kinds:
		_scene(k, "furniture.gd")
		glovebox.add_item(kinds[k][0], DIR + k + ".tscn", "Folds up. Hold it, look at the ground and press E or click to set it up. " + ("Sit down with E, and fold it at its back or legs." if k.begins_with("chair") else "Put things on it. E folds it."))
		glovebox.items[-1]["picture"] = DIR + k + ".png"
		glovebox.items[-1]["found"] = { chance = found[k][0], big = true, with = found[k][1] }

func _scene(n: String, script: String) -> void:
	var b := RigidBody3D.new()
	b.name = n
	b.set_script(load(DIR + script))
	var p := PackedScene.new()
	p.pack(b)
	b.free()
	p.take_over_path(DIR + n + ".tscn")
	_scenes.append(p)

# ---------- soft steps on a carpet ----------

func _process(_dt: float) -> void:
	if not is_instance_valid(_steps):
		return
	var pos := _steps.get_playback_position() if _steps.playing else INF
	if pos < _step_at and pos < 0.1:         # a new step has just begun
		var p := Hand.me(self)
		if p and _on_carpet(p.global_position):
			_steps.volume_db -= 7.0
			_steps.pitch_scale *= 0.72
	_step_at = pos

func _on_carpet(at: Vector3) -> bool:
	for c: Node in get_tree().get_nodes_in_group(&"glovebox_carpet"):
		if bool(c.call("has_on", at)):
			return true
	for f: Node in get_tree().get_nodes_in_group(&"glovebox_floors"):
		var car := f.get("car") as Node3D
		if car and car.global_position.distance_squared_to(at) < 150.0 and int(f.call("at", car.global_transform.affine_inverse() * at)) >= 0:
			return true
	return false

func carpet_laid() -> void:
	if not is_instance_valid(_steps):
		for a in get_tree().current_scene.find_children("*Ambience*", "", true, false) if get_tree().current_scene else []:
			if a.get("_step") is AudioStreamPlayer:
				_steps = a.get("_step")

# ---------- camps ----------

func _online() -> bool:
	var n := get_node_or_null(^"/root/Net")
	return n != null and bool(n.call("is_online"))

func car_added(car: Node) -> void:
	_board.call("car_added", car)
	if car.scene_file_path != RV or _online() and not bool(get_node(^"/root/Net").call("is_server")):
		return
	await get_tree().create_timer(1.5).timeout
	if not is_instance_valid(car) or not car.is_inside_tree() or car.has_meta(&"save_placed") or not car is RigidBody3D:
		return
	var p := Hand.me(self)
	if p == null or p.global_position.distance_to((car as Node3D).global_position) < 30.0 or randf() > CAMPS:
		return                    # one from the menu, or one that stands alone
	for i in 60:
		await get_tree().create_timer(1.0).timeout
		if not is_instance_valid(car) or not car.is_inside_tree() or (car as RigidBody3D).linear_velocity.length() > 2.0:
			return
		if p and is_instance_valid(p) and p.global_position.distance_to((car as Node3D).global_position) < 160.0 and camp(car as RigidBody3D):
			return

# On the awning's side. Half of them are set up, the others still lie there packed.
func camp(car: RigidBody3D, how := -1.0) -> bool:
	if car.global_basis.y.y < 0.9:
		return true
	var set_up := (randf() if how < 0.0 else how) < 0.5
	var way := (-car.global_basis.z * Vector3(1, 0, 1)).normalized()
	var side := (car.global_basis.x * Vector3(1, 0, 1)).normalized()
	var mid := car.to_global(Vector3(2.55, 0.0, 0.66))
	var spot := func(x: float, z: float) -> Variant:
		var at := mid + side * x + way * z
		var hit := Hand.ray(car, at + Vector3.UP * 1.0, at + Vector3.DOWN * 3.0, Layers.WORLD)
		return hit.position if not hit.is_empty() and (hit.normal as Vector3).y > 0.85 else null
	for q: Vector2 in [Vector2(-1.1, -1.7), Vector2(1.1, -1.7), Vector2(-1.1, 1.7), Vector2(1.1, 1.7)]:
		if spot.call(q.x, q.y) == null:
			return false
	var lawn: String = ["chair_green", "chair_blue", "chair_orange"].pick_random()
	var chairs: Array = ["chair_wood", "chair_wood"] if randf() < 0.3 else [lawn, lawn]
	var table: String = "table_wood" if chairs[0] == "chair_wood" else "table_camp"
	var rug := _put("carpet_" + str(Look.RUGS.keys().pick_random()), Transform3D(Basis(Vector3.UP, atan2(-way.x, -way.z)), (spot.call(-0.7, 0.0) as Vector3) + Vector3.UP * 0.12))
	if set_up and rug:
		rug.call("lay", spot.call(0.0, -1.7), way)
	var turn := atan2(-side.x, -side.z)
	var places := [[chairs[0], 0.48, -1.05, 0.25], [chairs[1], 0.48, 1.05, -0.2], [table, 0.5, 0.0, PI * 0.5]]
	for q: Array in places:
		var at: Vector3 = spot.call(q[1], q[2])
		var n := _put(q[0], Transform3D(Basis(Vector3.UP, turn + q[3]) * Basis(Vector3.RIGHT, 0.0 if set_up else PI * 0.5), at + Vector3.UP * (0.02 if set_up else 0.12)))
		if n and set_up:
			n.call("put", at, turn + q[3])
	return true

func _put(k: String, xf: Transform3D) -> Node3D:
	var path := DIR + k + ".tscn"
	if _online():
		return get_node(^"/root/Net").call("spawn", path, xf, 1, {}) as Node3D
	var n := (load(path) as PackedScene).instantiate() as Node3D
	var home := get_tree().current_scene
	var i := 1
	while home.has_node("%s%d" % [k, i]):
		i += 1
	n.name = "%s%d" % [k, i]
	# in its place before it's in the world, or for a moment it's in the middle of it and shoves away what's there
	n.transform = (home as Node3D).global_transform.affine_inverse() * xf if home is Node3D else xf
	home.add_child(n)
	n.reset_physics_interpolation()
	return n
