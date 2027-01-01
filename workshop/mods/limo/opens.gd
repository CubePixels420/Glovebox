extends "res://glovebox/mods/rv/fit.gd"
# Everything in the back that opens or slides: the bar's doors and drawers, the curtains and the panel to the driver. It works the way it
# does in the RV.

const Limo := preload("model.gd")
const NAMES := { "BarDrawer": "drawer", "BarFridge": "fridge", "BarDoor": "cupboard", "Divider": "partition" }

var _shut: CollisionShape3D

func moves() -> Dictionary:
	return Limo.moves

func _title(n: String) -> String:
	for k: String in NAMES:
		if n.begins_with(k):
			return NAMES[k]
	return super(n)

func _ready() -> void:
	super()
	if not by_name.has("Divider"):
		return
	# It starts open, and shut nothing gets through.
	var i: int = by_name["Divider"]
	list[i].amount = 1.0
	list[i].shown = 1.0
	_shut = CollisionShape3D.new()
	_shut.name = "BodyShapeDivider"
	var b := BoxShape3D.new()
	b.size = Vector3(1.0, 0.36, 0.014)
	_shut.shape = b
	_shut.position = Vector3(0, 0.63, 0.2975)
	_shut.disabled = true
	car.add_child(_shut)
	_show(i)
	changed.connect(func(n: String, _a: float) -> void:
		if n == "Divider":
			_shut.disabled = amount(n) > 0.25)

func save_data() -> Dictionary:
	var d := super()
	d["divider"] = amount("Divider")
	return d

# Cars from before there was a panel have it open.
func load_data(d: Dictionary) -> void:
	super(d)
	if by_name.has("Divider"):
		var i: int = by_name["Divider"]
		list[i].amount = clampf(float(d.get("divider", 1.0)), 0.0, 1.0)
		list[i].shown = list[i].amount
		_show(i)

func reach() -> float:
	return 1.9

# Getting up is the car's own business here.
func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	var t := super(from, dir, most)
	if _leaving:
		_leaving = false
		return INF
	# From the front seats only the panel is in reach.
	var me: Node3D = car.call("_local_occupant")
	if _aimed >= 0 and me != null and int(car.call("seat_of", me)) in [0, 1] and list[_aimed].name != "Divider":
		_aimed = -1
		return INF
	return t
