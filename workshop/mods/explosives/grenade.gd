extends "item.gd"
# Pull the pin, throw, four seconds. The one who has it in his game counts them.

const FUSE := 4.0
const SPEED := Vector2(5.5, 19.0)      # metres a second, for a tap and for a full swing
const FULL := 0.9                      # seconds for a full swing
const Fx := preload("fx.gd")

var fuse := -1.0
var _out := false                      # the pin
var _down := false
var _swing := 0.0
var _loud := 0.0
var _through := []                     # the car it's thrown out of
var _through_t := 0.0

func _init() -> void:
	name = "Grenade"
	mass = 0.45
	angular_damp = 1.6
	process_priority = 1000
	var c := Carryable.new()
	c.name = "Carryable"
	c.mode = Carryable.Mode.FIXED
	c.screen_point = Vector2(0.70, 0.76)
	c.depth = 0.46
	c.use_rotation = true
	c.rotation_degrees = Vector3(-14, 28, -8)
	add_child(c)
	var p := PhysicsMaterial.new()
	p.bounce = 0.32
	p.friction = 0.75
	physics_material_override = p
	var a := CapsuleShape3D.new()
	a.radius = 0.0315
	a.height = 0.080
	shape(a)
	var b := CylinderShape3D.new()
	b.radius = 0.014
	b.height = 0.036
	shape(b, Vector3(0.002, 0.052, 0))
	contact_monitor = true
	max_contacts_reported = 2

func _ready() -> void:
	looks("grenade", 45.0)
	_show()
	body_entered.connect(_knock)

func get_interact_text() -> String:
	return "Pick up: hand grenade"

func _show() -> void:
	var m := get_node_or_null(^"Model")
	for n: String in ["Pin", "Spoon"]:
		var v := m.find_child(n, true, false) as Node3D if m else null
		if v:
			v.visible = not _out if n == "Pin" else fuse < 0.0

func pin(out: bool) -> void:
	if fuse < 0.0 and out != _out:
		_out = out
		_show()
		Fx.play(self, "load.ogg", global_position, 5.0, -8.0, 1.5)

func lit(secs: float) -> void:
	if fuse >= 0.0 and secs > fuse:
		return
	if fuse < 0.0:
		Fx.play(self, "ping.ogg", global_position, 8.0, -2.0, randf_range(0.95, 1.05))
	fuse = secs
	_out = true
	_show()

func _input(event: InputEvent) -> void:
	if not is_inside_tree() or fuse >= 0.0 or not Core.mouse_should_be_captured() or mod() == null or holder() == null:
		return
	if event.is_action(&"tld_hand"):
		get_viewport().set_input_as_handled()
		if event.is_pressed() and not event.is_echo() and not _down:
			_down = true
			_swing = 0.0
			mod().call("pin", self, true)
		elif not event.is_pressed() and _down:
			_throw(holder())
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT and _down:
		get_viewport().set_input_as_handled()
		if event.is_pressed():
			_down = false
			mod().call("pin", self, false)

func _throw(who: Node3D) -> void:
	_down = false
	var k := clampf(_swing / FULL, 0.0, 1.0)
	var it := who.get_node(^"Interactor")
	var ray: Array = who.call("aim_ray")
	var dir := (ray[1] as Vector3).normalized()
	var v: Vector3 = it.call("_frame_velocity", global_position, true) if it.has_method("_frame_velocity") else Vector3.ZERO
	var car := car_of(who)
	it.call("drop")
	if car:
		_through = bodies(car)
		_through_t = 1.2
		for b: PhysicsBody3D in _through:
			add_collision_exception_with(b)
	var eye: Vector3 = ray[0]
	var from := eye + dir * 0.45
	var wall := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, from, Layers.WORLD))
	if not wall.is_empty():
		from = (wall.position as Vector3) - dir * 0.08
	global_position = from
	linear_velocity = v + dir * lerpf(SPEED.x, SPEED.y, k) + Vector3.UP * lerpf(0.7, 1.7, k)
	angular_velocity = who.global_basis * Vector3(randf_range(-14, -8), randf_range(-3, 3), randf_range(-4, 4))
	sleeping = false
	reset_physics_interpolation()
	mod().call("light", self, FUSE)

func _process(dt: float) -> void:
	var c := get_node_or_null(^"Carryable") as Carryable
	var who := holder()
	if who:
		hint("grenade", "Hold the left button to pull the pin, let go to throw")
	if _down:
		_swing += dt
		if who == null:
			# Out of your hands with the pin out: it's live, wherever it lies now.
			_down = false
			if mod():
				mod().call("light", self, FUSE)
	if c:
		var k := smoothstep(0.0, 1.0, clampf(_swing / FULL, 0.0, 1.0)) if _down else 0.0
		c.depth = lerpf(0.46, 0.34, k)
		c.screen_point = Vector2(0.70, 0.76).lerp(Vector2(0.86, 0.60), k)
	if who and who.has_method("carry_basis"):
		var b: Basis = who.call("carry_basis")
		var up := b.y
		var fwd := -b.z
		var at := global_position
		hands_on(who, { r = [at + b.x * 0.036 - fwd * 0.052 - up * 0.040, (fwd * 0.80 + up * 0.55).normalized(), (-b.x * 0.92 + up * 0.25 - fwd * 0.1).normalized(), [0.85, 1.05, 0.8], [1.0, 1.15, 0.85], 0.35] })

func _physics_process(dt: float) -> void:
	_loud -= dt
	if _through_t > 0.0:
		_through_t -= dt
		if _through_t <= 0.0:
			for b: Variant in _through:
				if is_instance_valid(b):
					remove_collision_exception_with(b)
			_through = []
	if fuse < 0.0 or mod() == null:
		return
	fuse -= dt
	# If the one who should do it is gone, the host does.
	if fuse <= 0.0 and (mod().call("mine", self) or fuse < -1.0 and mod().call("host")):
		fuse = INF
		set_physics_process(false)
		mod().call("blast", 0, global_position + Vector3.UP * 0.05, self)

func _knock(_b: Node) -> void:
	var v := linear_velocity.length()
	if v > 1.2 and _loud <= 0.0:
		_loud = 0.09
		Fx.play(self, "load.ogg", global_position, 5.0, lerpf(-16.0, -4.0, clampf(v / 10.0, 0.0, 1.0)), randf_range(1.7, 2.1))
