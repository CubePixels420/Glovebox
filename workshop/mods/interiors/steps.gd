extends Node
# Lets you into the back of the big truck-like bus. Its floor is higher than anyone can jump, so while the door is open you climb
# up when you walk or jump at it. Nothing of this can be seen.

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
