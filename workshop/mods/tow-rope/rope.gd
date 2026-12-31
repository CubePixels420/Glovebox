extends RigidBody3D
# Hold it, look at the front of a car and click. Then the hitch of another car, and click again. Pick the rope up to take it off.

const Line := preload("line.gd")
const DIR := "res://glovebox/mods/tow-rope/"
const REACH := 3.2
const CLICK := "res://assets/shared/sounds/radiobutton.ogg"

# What you look at while it hangs between two cars: all of the rope and both hooks. F takes it off.
class Grip extends Node3D:
	var rope: RigidBody3D
	var vehicle: Node:
		get: return self
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
		return rope.call("line_at", from, dir, most)
	func can_interact(_by: Node) -> bool:
		return true
	func get_interact_text() -> String:
		return "Take the tow rope off"
	func get_take_off_text(_by: Node = null) -> String:
		return "Take the tow rope off"
	func take_off_press(by: Node) -> void:
		rope.call("take_off", by)
	func use_press(by: Node) -> void:
		rope.call("take_off", by)

static var _model: Node3D
static var _tried := false

var line: Node
var _shape: CollisionShape3D
var _coil_shape: Shape3D
var _long_shape: BoxShape3D
var _coil: Node3D
var _out := false            # it hangs between two cars
var _look := 0.0
var _aim := {}
var _sign: Label3D
var _snd: AudioStreamPlayer3D

static func model() -> Node3D:
	if not _tried:
		_tried = true
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "rope.glb"), "", st) == OK:
			_model = doc.generate_scene(st) as Node3D
	return _model

func _init() -> void:
	name = "TowRope"
	mass = 2.0
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.72, 0.80)
	c.depth = 0.62
	c.use_rotation = true
	c.rotation_degrees = Vector3(38, 20, 0)
	add_child(c)
	_shape = CollisionShape3D.new()
	var s := CylinderShape3D.new()
	s.radius = 0.14
	s.height = 0.075
	_coil_shape = s
	_shape.shape = s
	_shape.position = Vector3(0, 0.035, 0)
	add_child(_shape)
	line = Line.new()
	line.name = "TowLine"
	add_child(line)

func _ready() -> void:
	_solid()
	if not has_node(^"Grip"):
		var g := Grip.new()
		g.name = "Grip"
		g.rope = self
		add_child(g)
	continuous_cd = true
	if has_node(^"Model") or not model():
		return
	var src := _model.find_child("Coil", true, false) as MeshInstance3D
	if src:
		var m := MeshInstance3D.new()
		m.name = "Model"
		m.mesh = src.mesh
		m.visibility_range_end = 45.0
		m.set_meta(&"tld_no_wear", true)
		add_child(m)
		_coil = m

func _solid() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES

func net_spawned(_d: Dictionary) -> void:
	pass

func line_at(from: Vector3, dir: Vector3, most: float) -> float:
	if not _out or has_meta(&"carried_by"):
		return INF
	var pts: PackedVector3Array = line.call("curve")
	if pts.size() < 2:
		return INF
	var to := from + dir * minf(most, REACH)
	var best := INF
	for i in pts.size() - 1:
		var c := Geometry3D.get_closest_points_between_segments(from, to, pts[i], pts[i + 1])
		if c[0].distance_to(c[1]) < 0.11:
			best = minf(best, from.distance_to(c[0]))
	# The hooks sit right on the car, so they come before it.
	for p: Vector3 in [pts[0], pts[pts.size() - 1]]:
		var q := Geometry3D.get_closest_point_to_segment(p, from, to)
		if q.distance_to(p) < 0.2:
			best = minf(best, maxf(from.distance_to(q) - 0.35, 0.05))
	return best

func take_off(by: Node) -> void:
	var it := by.get_node_or_null(^"Interactor")
	if it == null or not _out:
		return
	line.let_go()
	_stretch(false)
	_sound()
	if it.get("held") == null and by.has_method("aim_ray"):
		var ray: Array = by.call("aim_ray")
		global_transform = Transform3D(Basis(), (ray[0] as Vector3) + (ray[1] as Vector3).normalized() * 0.7)
		reset_physics_interpolation()
		it.call("pick_up", self)

func get_interact_text() -> String:
	return "Take the tow rope off" if _out else "Pick up: tow rope"

func holder() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			var it := p.get_node_or_null(^"Interactor")
			if it and is_same(it.get("held"), self):
				return p as Node3D
	return null

func _input(event: InputEvent) -> void:
	var b := event as InputEventMouseButton
	if b == null or not b.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] or not is_inside_tree() or not Core.mouse_should_be_captured() or holder() == null:
		return
	if b.button_index == MOUSE_BUTTON_RIGHT and not line.held(0):
		return
	get_viewport().set_input_as_handled()
	if b.pressed:
		press(b.button_index == MOUSE_BUTTON_LEFT)

func press(left: bool) -> void:
	if not left:
		line.let_go()
		_sound()
		return
	_aim = _find(holder())
	if _aim.is_empty():
		return
	if _aim.has("no"):
		get_node(^"/root/Core").call("toast", _aim.no)
		return
	var second: bool = line.held(0)
	line.hook(1 if second else 0, _aim.car, _aim.place)
	_sound()
	if second:
		var it := holder().get_node(^"Interactor")
		it.call("drop")
		_stretch(true)

func _sound() -> void:
	if _snd == null:
		_snd = AudioStreamPlayer3D.new()
		if ResourceLoader.exists(CLICK):
			_snd.stream = load(CLICK)
		_snd.pitch_scale = 0.6
		_snd.unit_size = 4.0
		add_child(_snd)
	_snd.play()

# The car you look at, and which end of it.
func _find(who: Node3D) -> Dictionary:
	if who == null:
		return {}
	var ray: Array = who.call("aim_ray")
	var q := PhysicsRayQueryParameters3D.create(ray[0], (ray[0] as Vector3) + (ray[1] as Vector3).normalized() * REACH, Layers.WORLD | Layers.VEHICLES, [get_rid(), (who as CollisionObject3D).get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var n := hit.get("collider") as Node
	while n and not n.is_in_group(&"vehicle"):
		n = n.get_parent()
	var car := n as Node3D
	var front := false
	# Hitches hang low, so close to one is good enough.
	var near := 0.3
	var dir := (ray[1] as Vector3).normalized()
	var most: float = (hit.position as Vector3).distance_to(ray[0]) + 0.4 if not hit.is_empty() else REACH
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		if not c is Node3D or (c as Node3D).global_position.distance_squared_to(ray[0]) > 100.0:
			continue
		for f: bool in [true, false]:
			var to: Vector3 = (c as Node3D).to_global(Line.place_on(c, f)) - ray[0]
			var along := to.dot(dir)
			var off := (to - dir * along).length()
			if along > 0.2 and along < most and off < near:
				near = off
				car = c
				front = f
	if car == null:
		return {}
	if near >= 0.3:
		var box: AABB = car.get("_body_box") if car.get("_body_box") is AABB else AABB()
		front = car.to_local(hit.position).z < box.get_center().z
	var place: Vector3 = Line.place_on(car, front)
	var out := { car = car, place = place, at = car.to_global(place), front = front }
	if line.held(0):
		if is_same(line.cars[0], car):
			out.no = "The other end goes on another car."
		elif (line.at(0) as Vector3).distance_to(out.at) > Line.LONG + 0.4:
			out.no = "That's too far. The rope is %d metres long." % roundi(Line.LONG)
	return out

func _process(dt: float) -> void:
	_look -= dt
	if _look > 0.0:
		return
	_look = 0.1
	var who := holder()
	if _out and who:
		# Picked up: off it comes.
		_stretch(false)
		line.let_go()
		_sound()
	elif not _out and who and line.held(0) and not line.held(1) and (line.at(0) as Vector3).distance_to(who.global_position) > Line.LONG + 1.5:
		line.let_go()
		get_node(^"/root/Core").call("toast", "The rope isn't that long. It came off the car.")
	elif not _out and who == null and line.held(0) and not line.held(1) and not has_meta(&"carried_by") and line.call("_keeper"):
		line.let_go()        # put down halfway
	if _out != line.both() and not has_meta(&"carried_by"):
		_stretch(line.both())
	_aim = _find(who)
	_point()

# While it hangs between two cars it's a long thin thing that you can only look at.
func _stretch(yes: bool) -> void:
	_out = yes
	if _coil:
		_coil.visible = not yes
	if yes:
		if _long_shape == null:
			_long_shape = BoxShape3D.new()
			_long_shape.size = Vector3(Line.LONG * 0.8, 0.14, 0.14)
		_shape.shape = _long_shape
		_shape.position = Vector3.ZERO
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
		set_meta(&"carry_frozen", true)
		set_meta(&"carry_layers", [Layers.PROPS | Layers.INTERACT, Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES])
		collision_layer = Layers.INTERACT
		collision_mask = 0
		return
	_shape.shape = _coil_shape
	_shape.position = Vector3(0, 0.035, 0)
	remove_meta(&"carry_frozen")
	remove_meta(&"carry_layers")
	if not has_meta(&"carried_by"):
		_solid()
		freeze = false
		sleeping = false

func _physics_process(_dt: float) -> void:
	if not _out or not line.both() or has_meta(&"carried_by"):
		return
	var a: Vector3 = line.at(0)
	var b: Vector3 = line.at(1)
	var x := b - a
	if x.length() < 0.3:
		return
	_long_shape.size.x = maxf(x.length() - 0.5, 0.3)
	x = x.normalized()
	var z := x.cross(Vector3.UP).normalized() if absf(x.y) < 0.98 else Vector3.BACK
	global_transform = Transform3D(Basis(x, z.cross(x), z), (a + b) * 0.5 + Vector3.DOWN * float(line.call("sag")))

func _point() -> void:
	if _aim.is_empty():
		if _sign:
			_sign.visible = false
		return
	if _sign == null:
		_sign = Label3D.new()
		_sign.top_level = true
		_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sign.no_depth_test = true
		_sign.fixed_size = true
		_sign.pixel_size = 0.0011
		_sign.font_size = 30
		_sign.outline_size = 8
		add_child(_sign)
	_sign.visible = true
	_sign.text = str(_aim.get("no", "Left click: hook it on the " + ("front" if _aim.front else "hitch")))
	_sign.modulate = Color(1.0, 0.6, 0.45) if _aim.has("no") else Color(1.0, 0.85, 0.45)
	_sign.global_position = _aim.at
