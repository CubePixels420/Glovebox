extends Node
# A short ladder under the back door of the big truck-like bus. Its floor is higher than anyone can jump.
# It climbs like every other ladder in the game, while the door is open.

const TREADS := 3
const DEEP := 0.09
const GROUND := -0.84      # how low the ground is under a standing one
const FLOOR := 0.62

static func add(car: Node3D) -> void:
	if str(car.get("kind")) != "bus02_full" or not is_instance_valid(car.get("ghost")):
		return
	var door: Node3D = null
	for o: Node3D in car.get("openings"):
		if o.get("mounted") == true and str(o.name) in ["BoxRear", "BoxTailgate"]:
			door = o
	if door == null:
		return      # a tank or a camper has nothing to get into there
	var wide := 0.62 if str(door.name) == "BoxRear" else 0.9
	var x := -0.35 if str(door.name) == "BoxRear" else 0.0
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.2, 0.2, 0.21)
	steel.metallic = 0.5
	steel.roughness = 0.55
	var look := Node3D.new()
	look.name = "GloveboxSteps"
	car.add_child(look)
	for i in TREADS:
		var y := lerpf(GROUND, FLOOR, float(i + 1) / (TREADS + 1))
		var z := 3.12 + DEEP * (TREADS - i - 0.5)
		_plate(look, steel, Vector3(wide, 0.03, DEEP), Vector3(x, y - 0.015, z))
		_plate(look, steel, Vector3(wide, 0.05, 0.015), Vector3(x, y - 0.04, z + DEEP * 0.5))
	var low := Vector3(0, lerpf(GROUND, FLOOR, 1.0 / (TREADS + 1)) - 0.05, 3.12 + DEEP * TREADS)
	var high := Vector3(0, FLOOR - 0.16, 3.0)
	for s: float in [-1.0, 1.0]:
		var rail := _plate(look, steel, Vector3(0.02, 0.07, low.distance_to(high)), (low + high) * 0.5 + Vector3(x + s * wide * 0.5, 0, 0))
		rail.basis = Basis.looking_at((high - low).normalized())
	var climb := Ladder.new()
	climb.name = "GloveboxClimb"
	var c := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(wide, FLOOR + 0.08 - GROUND, 0.75)
	c.shape = b
	climb.add_child(c)
	climb.position = Vector3(x, (FLOOR + 0.08 + GROUND) * 0.5, 3.3)
	if str(door.name) == "BoxRear":
		climb.duck_from = FLOOR - 0.55 - climb.position.y     # that doorway is lower than a person
		climb.top_hop = 1.4
		climb.top_push = 3.0
	car.add_child(climb)
	var look_after := Timer.new()
	look_after.wait_time = 0.25
	look_after.autostart = true
	look_after.timeout.connect(func() -> void: c.disabled = float(door.get("amount")) < 0.4)
	climb.add_child(look_after)

static func _plate(to: Node3D, m: Material, size: Vector3, at: Vector3) -> MeshInstance3D:
	var p := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	p.mesh = b
	p.material_override = m
	p.position = at
	to.add_child(p)
	return p
