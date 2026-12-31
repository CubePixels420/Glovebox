extends Node
# Cars get sandy. This keeps the settings, works out how much comes on, and lets the sponge take it off again. sand.gd sits on each car.

const Sand := preload("sand.gd")
const Look := preload("skin.gd")
const STEP := 0.2            # seconds between two looks at a car
const RUB := 4.0             # seconds of rubbing for one part of a car

var glovebox: Node
var on := true
var pace := 1.0
var _cars: Array[Node] = []
var _next := 0
var _t := 0.0
var _storm := 0.0
var _rain := 0.0
var _roofs := {}             # car: [whether it's under a roof, until when that counts]
var _find := 0.0
var _weather: Node
var _sponge: Node
var _sent := 0.0
var _by := 0.0

func _ready() -> void:
	var p := load((get_script() as Script).resource_path.get_base_dir().path_join("puddles.gd")) as GDScript if ResourceLoader.exists(PUDDLES) else null
	if p and p.can_instantiate():
		p.take_over_path(PUDDLES)
	Look.made(false, 0.0)                # the noise takes a moment, so it's made while the game starts
	process_physics_priority = 60        # after the game's sponge
	glovebox.add_switch("sandy", "Cars get sandy", "Driving in the sand leaves it on the car, most of all round the wheels. A sponge, the rain or anything wet takes it off.", true, func(yes: bool) -> void: on = yes)
	glovebox.add_choice("sandy_pace", "How fast cars get sandy", "At normal you see it after a few hundred metres in the sand. Heavy takes a few kilometres.", ["Slow", "Normal", "Fast"], 1, func(i: int) -> void: pace = [0.45, 1.0, 2.5][clampi(i, 0, 2)])

func car_added(car: Node) -> void:
	if car.has_node(^"GloveboxSand") or not car is Node3D or not car.get("wheels") is Array:
		return
	var s := Sand.new()
	s.name = "GloveboxSand"
	s.car = car
	s.mod = self
	car.add_child(s)
	_cars.append(s)

# ---------- anything wet ----------

const PER_PART := 0.45       # litres for one part of a car. A full bladder does all of it
const PUDDLES := "res://addons/tld_items/tld_puddles.gd"

func splash(at: Vector3, litres: float, kind: String) -> void:
	if not on or litres <= 0.0 or kind == "oil":
		return
	var best: Node = null
	var near := 0.75
	for s: Variant in _cars:
		if not is_instance_valid(s) or not is_instance_valid(s.get("car")) or float(s.call("most")) < 0.01:
			continue
		var car := s.get("car") as Node3D
		if not car.is_inside_tree() or not car.get("_body_box") is AABB:
			continue
		var b := car.get("_body_box") as AABB
		var l := car.global_transform.affine_inverse() * at
		var d := l.distance_to(l.clamp(b.position, b.end))
		if d < near:
			near = d
			best = s
	if best == null:
		return
	if litres > 3.0:
		clean(best.get("car"))
		return
	var left := litres / PER_PART
	while left > 0.0 and float(best.call("most")) > 0.01:
		best.call("rub", at, minf(left, 1.0))
		left -= 1.0

# For other mods: a car that's washed some other way.
func clean(car: Node) -> void:
	var s := car.get_node_or_null(^"GloveboxSand")
	if s == null:
		return
	s.call("clean")
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		_cleaned.rpc(str(get_tree().current_scene.get_path_to(car)))

@rpc("any_peer", "call_remote", "reliable")
func _cleaned(path: String) -> void:
	var s := get_tree().current_scene.get_node_or_null(NodePath(path + "/GloveboxSand")) if get_tree().current_scene else null
	if s:
		s.call("clean")

func _process(dt: float) -> void:
	_find -= dt
	if _find <= 0.0:
		_find = 1.0
		_sky()
	_t -= dt
	if _t > 0.0:
		return
	_t = STEP
	var cam := get_viewport().get_camera_3d()
	_cars = _cars.filter(func(s: Variant) -> bool: return is_instance_valid(s))
	for s: Node in _cars:
		var car: Node3D = s.get("car")
		if not is_instance_valid(car) or not car.is_inside_tree():
			continue
		if on and car.get("_remote") != true:
			var awake: bool = not (car as RigidBody3D).sleeping if car is RigidBody3D else true
			if awake or _storm > 0.05 or _rain > 0.02 and float(s.call("most")) > 0.0:
				s.call("drive", STEP, _storm, _rain)
		var away := car.global_position.distance_to(cam.global_position) if cam else INF
		s.call("show_it", away < Sand.FAR and car.is_visible_in_tree(), STEP, away)

func _sky() -> void:
	var w := get_node_or_null(^"/root/Glovebox/weather")
	var d: Variant = w.get("dust") if w else null
	_storm = float(d.get("level")) if is_instance_valid(d) and d.get("level") != null else 0.0
	if not is_instance_valid(_weather):
		_weather = null
		var sc := get_tree().current_scene
		for n in sc.get_children() if sc else []:
			if n.get_script() and str((n.get_script() as Script).resource_path).ends_with("tld_weather.gd"):
				_weather = n
			elif n.get_script() and str((n.get_script() as Script).resource_path).ends_with("tld_cleaning.gd"):
				_sponge = n
	_rain = 0.0
	if _weather:
		var r := _weather.get("_rain") as GPUParticles3D
		if r and r.emitting:
			_rain = clampf(r.amount_ratio, 0.2, 1.0)
	for c: Variant in _roofs.keys():
		if not is_instance_valid(c):
			_roofs.erase(c)

func under_roof(car: Node3D) -> bool:
	var now := Time.get_ticks_msec()
	var had: Array = _roofs.get(car, [])
	if had.is_empty() or now > int(had[1]):
		var q := PhysicsRayQueryParameters3D.create(car.global_position + Vector3.UP * 1.2, car.global_position + Vector3.UP * 12.0, Layers.WORLD)
		had = [not car.get_world_3d().direct_space_state.intersect_ray(q).is_empty(), now + 2500]
		_roofs[car] = had
	return had[0]

# ---------- the sponge ----------

func _physics_process(dt: float) -> void:
	if not is_instance_valid(_sponge) or not on:
		return
	var car: Variant = _sponge.get("_car")
	if not is_instance_valid(car) or str(_sponge.get("_tool_was")) != "sponge":
		return
	var s := (car as Node).get_node_or_null(^"GloveboxSand")
	if s == null or float(s.call("most")) < 0.01:
		return
	var aim: Array = _sponge.call("_aimed")
	if aim.size() < 3:
		return
	var what := str(s.call("part_at", aim[2]))
	if float(s.get(what)) < 0.01:
		return
	_sponge.set("_prompt", (_sponge.get("Controls") as GDScript).call("hint", "Hold {tld_hand} + mouse  Wash the sand off") + "  %d%%" % roundi(float(s.get(what)) * 100.0))
	var hands := _sponge.get_parent().get_node_or_null(^"Hands")
	if hands == null or not bool(hands.get("lmb")) or float(_sponge.get("_moving")) > 0.15:
		return
	_by += dt / RUB
	_sent -= dt
	if _sent <= 0.0:
		_sent = 0.15
		s.call("rub", aim[2], _by)
		_by = 0.0
