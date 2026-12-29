extends Node
# Codex's Hot Dog mod for the Unity beta, moved to the new version. It's only drawn on your own screen.

const COLORS := [Color(1.0, 0.56, 0.16), Color(0.84, 0.16, 0.05), Color(1.0, 0.84, 0.02)]   # bun, sausage, mustard

var glovebox: Node
var needs: Node
var food: Node3D
var cam: Camera3D
var before := Basis()
var angle := Vector2.ZERO
var speed := Vector2.ZERO

func _ready() -> void:
	get_tree().node_added.connect(func(n: Node) -> void:
		if "_peeing" in n and "pee" in n:
			needs = n)

func _process(dt: float) -> void:
	var on: bool = is_instance_valid(needs) and needs.get("_peeing") == true and not get_tree().paused
	var c := get_viewport().get_camera_3d() if on else null
	if c == null:
		if is_instance_valid(food):
			food.visible = false
		cam = null
		return
	if not is_instance_valid(food):
		_build()
	if cam != c or not food.visible:
		cam = c
		before = c.global_basis
		angle = Vector2.ZERO
		speed = Vector2(0.0, 150.0)
		food.visible = true
	var turned := (before.inverse() * c.global_basis).orthonormalized().get_euler()
	before = c.global_basis
	speed -= Vector2(rad_to_deg(turned.y), rad_to_deg(turned.x)).limit_length(25.0) * 12.0
	# A damped spring, in small steps so that a low frame rate can't blow it up.
	var left := minf(dt, 0.05)
	while left > 0.0:
		var h := minf(0.01, left)
		speed -= (angle * 135.0 + speed * 10.0) * h
		angle = (angle + speed * h).limit_length(35.0)
		left -= h
	var half := tan(deg_to_rad(c.fov) * 0.5) * 0.42
	var turn := Basis.from_euler(Vector3(deg_to_rad(40.0 - angle.y), deg_to_rad(15.0 - angle.x), deg_to_rad(12.0 + angle.x * 0.7)))
	food.global_transform = c.global_transform * Transform3D(turn.scaled(Vector3.ONE * half * 0.62), Vector3(half * 0.85 + angle.x * 0.0012, -half * 0.6 - angle.y * 0.0012, -0.42))

func _build() -> void:
	food = Node3D.new()
	food.name = "HotDog"
	food.visible = false
	food.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(food)
	for side: float in [-1.0, 1.0]:
		_link(Vector3(-0.32, 0.0, side * 0.104), Vector3(0.32, 0.0, side * 0.104), 0.215, 0)
	_link(Vector3(-0.41, 0.095, 0.0), Vector3(0.41, 0.095, 0.0), 0.18, 1)
	var last := Vector3.ZERO
	for i in 13:
		var at := Vector3(-0.36 + i * 0.06, 0.179, -0.038 if i % 2 == 0 else 0.038)
		if i > 0:
			_link(last, at, 0.03, 2)
		last = at

func _link(a: Vector3, b: Vector3, wide: float, color: int) -> void:
	var m := CapsuleMesh.new()
	m.radius = wide * 0.5
	m.height = (b - a).length() + wide
	m.radial_segments = 20
	m.rings = 6
	var mat := StandardMaterial3D.new()
	mat.albedo_color = COLORS[color]
	mat.roughness = 0.5
	m.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, (b - a).normalized())), (a + b) * 0.5)
	food.add_child(mi)
