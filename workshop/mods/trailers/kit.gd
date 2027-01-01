extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# A place on a trailer for something you can change: what's around the bed, and what's on the drawbar. To the game it's a part like any
# other: it comes off, it's saved and everyone sees it. The same part fits the small trailer and the long one.

const SELF := "res://glovebox/mods/trailers/kit.gd"
const Model := preload("model.gd")
const SIDES := "glovebox_trailer_sides"
const NOSE := "glovebox_trailer_nose"
const KINDS := {
	"Boards": [SIDES, "Trailer boards", 24.0], "Stakes": [SIDES, "Trailer rack", 32.0], "Box": [SIDES, "Trailer box", 70.0], "Tarp": [SIDES, "Trailer canvas top", 28.0],
	"Tools": [NOSE, "Trailer tool box", 14.0], "Spare": [NOSE, "Trailer spare wheel holder", 12.0], "Cans": [NOSE, "Trailer can rack", 14.0],
}
# Half the bed's width, its front, its back, and how high the box and the canvas are.
const BED := { "S": [0.64, -0.85, 1.65, 1.25, 1.25], "L": [0.93, -0.85, 3.55, 1.70, 1.60] }
const DECK := 0.50

var _door: CollisionShape3D

static func data(kind: String) -> Dictionary:
	var k: Array = KINDS[kind]
	return { type = k[0], title = k[1], mass = k[2], source = src(kind), boxes = [[Vector3(1.1, 0.16, 0.33) if k[0] == SIDES else Vector3(0.7, 0.5, 0.34), Transform3D(Basis(), Vector3(0, 0.08 if k[0] == SIDES else 0.0, 0))]] }

static func src(kind: String) -> String:
	return "maker:%s|make:%s" % [SELF, kind]

static func put_on(car: Node, nose: bool) -> VehicleMount:
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = "TrailerNose" if nose else "TrailerSides"
	m.part_type = NOSE if nose else SIDES
	m.title = "Front of the trailer" if nose else "Sides of the trailer"
	m.part_mass = 25.0
	m.vehicle = car
	m.position = Vector3(0, 0.60, -1.10) if nose else Vector3(0, DECK, 0)
	m.base = m.transform
	car.add_child(m)
	m.set_mounted(false)
	return m

func kind() -> String:
	return look_src.get_slice("|make:", 1) if mounted and look_src.contains("|make:") else ""

func fits(type: String, _is_engine := false) -> bool:
	return type == part_type

func set_look(s: String) -> void:
	super(s)
	_walls(s.get_slice("|make:", 1) if s.contains("|make:") else "")

func door() -> CollisionShape3D:
	return _door if is_instance_valid(_door) else null

# What you bump into, for what's on it now.
func _walls(k: String) -> void:
	for s: Array in _shapes:
		if is_instance_valid(s[0]):
			(s[0] as Node).get_parent().remove_child(s[0])
			(s[0] as Node).queue_free()
	_shapes.clear()
	_boxes.clear()
	_door = null
	var o := position
	if part_type == NOSE:
		if k == "Tools":           # hollow, so things stay in it
			for b: Array in [[Vector3(0.84, 0.02, 0.34), Vector3(0, 0.48, -1.10)], [Vector3(0.84, 0.27, 0.02), Vector3(0, 0.605, -1.27)], [Vector3(0.84, 0.27, 0.02), Vector3(0, 0.605, -0.93)],
					[Vector3(0.02, 0.27, 0.34), Vector3(-0.41, 0.605, -1.10)], [Vector3(0.02, 0.27, 0.34), Vector3(0.41, 0.605, -1.10)], [Vector3(0.86, 0.03, 0.36), Vector3(0, 0.75, -1.10)]]:
				add_box(b[0], (b[1] as Vector3) - o)
			_door = (_shapes[-1] as Array)[0]
		elif k == "Spare":
			add_box(Vector3(0.3, 0.05, 0.26), Vector3(0, 0.475, -1.06) - o)
			add_box(Vector3(0.10, 0.42, 0.06), Vector3(0, 0.67, -1.06) - o)
		elif k == "Cans":
			add_box(Vector3(0.64, 0.03, 0.32), Vector3(0, 0.455, -1.06) - o)      # open at the top: a can stands in each place
			for z: float in [-1.217, -0.903]:
				add_box(Vector3(0.64, 0.33, 0.012), Vector3(0, 0.635, z) - o)
			for x: float in [-0.317, -0.105, 0.105, 0.317]:
				add_box(Vector3(0.012, 0.33, 0.32), Vector3(x, 0.635, -1.06) - o)
	elif k != "":
		var bed: Array = BED.get(vehicle.get("what") if vehicle else "S", BED["S"])
		var w: float = bed[0]
		var z0: float = bed[1]
		var z1: float = bed[2]
		var h: float = { "Boards": 0.40, "Stakes": 1.0, "Box": bed[3], "Tarp": bed[4] }.get(k, 0.4)
		for s: float in [-1.0, 1.0]:
			add_box(Vector3(0.04, h, z1 - z0), Vector3(s * (w - 0.015), DECK + h * 0.5, (z0 + z1) * 0.5) - o)
		add_box(Vector3(w * 2.0, h, 0.04), Vector3(0, DECK + h * 0.5, z0 + 0.02) - o)
		if k in ["Box", "Tarp"]:
			add_box(Vector3(w * 2.0, 0.05, z1 - z0), Vector3(0, DECK + h + 0.015, (z0 + z1) * 0.5) - o)
		if k == "Box":
			add_box(Vector3(w * 2.0, h, 0.04), Vector3(0, DECK + h * 0.5, z1 - 0.03) - o)
			_door = (_shapes[-1] as Array)[0]
	update_shapes()

static func make(into: Node3D, k: String) -> void:
	# In your hands it's a bundle, on a trailer it has that trailer's size.
	var on: Node = into
	var car: Node = null
	for i in 4:
		on = on.get_parent() if on else null
		if on and on.has_method("kind") and on.has_method("door"):
			car = on.get("vehicle")
			break
	var nose: bool = str((KINDS.get(k, [SIDES]) as Array)[0]) == NOSE
	var list: Array = []
	var o := Vector3.ZERO
	if nose:
		list = ["N_" + k] + (["N_ToolsLid"] if k == "Tools" else [])
		o = Vector3(0, 0.60, -1.10)
	elif car:
		list = ["%s_%s" % [car.get("what"), k]] + (["%s_BoxDoor" % car.get("what")] if k == "Box" else [])
		o = Vector3(0, DECK, 0)
	else:
		list = ["K_" + k]
	var like := Model.metals(car)
	for n: String in list:
		for m in Model.pieces(n):
			Model.wear(m, like)
			into.add_child(m)
			m.position -= o
