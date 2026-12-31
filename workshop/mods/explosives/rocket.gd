extends "item.gd"
# A rocket that isn't in the launcher. Look at it with the launcher in your hands and press R, or have it in your inventory.

const Fx := preload("fx.gd")
var fuse := -1.0         # lying in a fire is bad for it

func _init() -> void:
	name = "Rocket"
	mass = 2.2
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.72, 0.80)
	c.depth = 0.62
	c.use_rotation = true
	c.rotation_degrees = Vector3(18, 34, 0)
	add_child(c)
	var a := CylinderShape3D.new()
	a.radius = 0.042
	a.height = 0.20
	shape(a, Vector3(0, 0, -0.10), Vector3(PI * 0.5, 0, 0))
	var b := CylinderShape3D.new()
	b.radius = 0.022
	b.height = 0.27
	shape(b, Vector3(0, 0, 0.135), Vector3(PI * 0.5, 0, 0))

func _ready() -> void:
	looks("rocket")
	add_to_group(&"glovebox_rockets")

func is_rocket() -> bool:
	return true

func get_interact_text() -> String:
	return "Pick up: rocket"

func lit(secs: float) -> void:
	if fuse < 0.0 or secs < fuse:
		fuse = secs

func _physics_process(dt: float) -> void:
	if fuse < 0.0 or mod() == null:
		return
	fuse -= dt
	if fuse <= 0.0 and mod().call("mine", self):
		fuse = -1.0
		set_physics_process(false)
		mod().call("blast", 1, global_position + Vector3.UP * 0.05, self)
