extends Node3D
# Stands in for the scene of a car's body. The game looks for things by name in there: wheels, slots, pedals, lamps, seats.
# This builds the same tree with the Peel's own pieces in it. The engine is the game's moped engine, the radio its radio.

const Model := preload("model.gd")
const PARTS := "res://assets/items/pickupable/parts/"
const S := 0.78             # the drawing is bigger than the real car: 1.4 m long, 1 m wide, 1.2 m high
const UP := 0.081            # the game's small cars have their middle this much lower, and people without Glovebox see one of those
const V8 := "res://assets/items/cars/full/car07_full/car07_full.tscn"

static var donor: PackedScene

var used := {}

# From the drawing (x right, y forward, z up) to the game.
static func at(x: float, y: float, z: float) -> Vector3:
	return Vector3(x * S, z * S + UP, -y * S)

# The same in real metres, for the people and the game's own parts.
static func real(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, z + UP, -y)

func _enter_tree() -> void:
	if get_child_count() == 0:
		_make()

func _mk(path: String, where := Vector3.ZERO, turn := Basis()) -> Node3D:
	var n: Node3D = self
	for s in path.split("/"):
		var c := n.get_node_or_null(NodePath(s)) as Node3D
		if c == null:
			c = Node3D.new()
			c.name = s
			n.add_child(c)
		n = c
	n.transform = _over(n).affine_inverse() * Transform3D(turn, where)
	return n

# Where the parent of this node is.
func _over(n: Node) -> Transform3D:
	var t := Transform3D()
	var p := n.get_parent()
	while p != null and p != self:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t

func put(piece_: String, into: Node3D, as_name := "") -> MeshInstance3D:
	var m := Model.piece(piece_)
	if m == null:
		push_warning("[Peel] No piece " + piece_)
		return null
	used[piece_] = true
	m.name = as_name if as_name != "" else piece_
	var home := Transform3D(m.transform.basis, m.transform.origin + Vector3(0, UP, 0))
	into.add_child(m)
	m.transform = _over(m).affine_inverse() * home
	return m

# A piece of one of the game's cars, at the same path.
func _borrow(from: Node, path: String, where: Vector3, turn := Basis()) -> Node3D:
	var n := from.get_node(NodePath(path)) as Node3D
	n.get_parent().remove_child(n)
	n.owner = null
	var into: Node3D = self
	if path.contains("/"):
		into = _mk(path.get_base_dir())
	into.add_child(n)
	n.transform = _over(n).affine_inverse() * Transform3D(turn, where)
	return n

func _make() -> void:
	var d := donor.instantiate() as Node3D
	_borrow(d, "Slots/EngineSlot", real(0.129, 0.084, -0.236))
	d.free()
	d = (load(V8) as PackedScene).instantiate() as Node3D
	_borrow(d, "Slots/FrontMirrorCraft", real(0.0, 0.225, 0.487), Basis(Vector3.UP, PI))
	_borrow(d, "Slots/RadioSlot", real(-0.165, 0.424, -0.058))
	# The tow ball, at the height the trailers want it. It works, but you don't see it.
	var ball := _borrow(d, "VonoHorog", real(0.0, -0.655, -0.165))
	for m: Node in [ball] + ball.find_children("*", "GeometryInstance3D", true, false):
		if m is GeometryInstance3D:
			(m as GeometryInstance3D).layers = 0
			(m as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_borrow(d, "CarStuff/particles/Smoke", at(0.275, -0.80, -0.588), Basis(Vector3.UP, PI)).name = "Smoke"
	d.free()
	_mk("centerofmass", at(0.0, 0.18, -0.52))
	_mk("Colliders/Seat/SitPos", real(-0.06, -0.12, -0.335))
	_mk("GasPos", at(0.112, 0.50, -0.27))
	_mk("BrakePos", at(-0.112, 0.50, -0.27))
	_mk("LLPos", at(-0.20, 0.50, -0.40))
	_mk("RLPos", at(0.112, 0.46, -0.41))

	# Two wheels in front, one behind.
	for w: Array in [["FR", 0.5, 0.807], ["FL", -0.5, 0.807], ["RR", 0.0, -0.479]]:
		_mk("CarStuff/" + str(w[0]), at(w[1], w[2], -0.606))
		var r := _mk("CarStuff/T%sROT" % w[0], at(w[1], w[2], -0.606))
		put("Tyre_" + str(w[0]), r, "Tyre")
		put("Rim_" + str(w[0]), r, "Rim")

	# The only door. Its hinges are at the back.
	var door := _mk("Slots/FLDoorSlot/FLDoor", at(-0.625, -0.375, 0.0))
	door.scene_file_path = PARTS + "peel/peel_fldoor.tscn"
	for q: String in ["Door", "DoorLining", "DoorChrome", "DoorWindow"]:
		put(q, door)
	var ml := _mk("Slots/FLDoorSlot/FLDoor/Mirror", at(-0.548, 0.36, 0.184))
	put("MirrorHeadL", ml, "left mirror")
	put("MirrorGlassL", ml, "left mirror cam")
	var mr := _mk("MirrorR", at(0.548, 0.36, 0.184))
	put("MirrorHeadR", mr, "right mirror")
	put("MirrorGlassR", mr, "right mirror cam")
	put("MirrorArmR", mr, "right mirror holder")

	var lamp := _mk("Slots/HeadLightSlot/HeadLight", at(0.0, 1.03, -0.115))
	lamp.scene_file_path = PARTS + "head_light.tscn"
	put("HeadRing", lamp, "Lamp2")
	put("Headlight", lamp, "Lamp1")

	# Controls.
	put("SteeringWheel", _mk("SteeringWheelRot/SteeringWheel", at(0.0, 0.29, 0.14)), "steering wheel")
	put("Pedal_3", _mk("Model/GasPedal", at(0.11, 0.61, -0.335)), "gas")
	put("Pedal_1", _mk("Model/BrakePedal", at(-0.108, 0.61, -0.345)), "brake")
	put("Handbrake", _mk("HandBrakeRot/HandBrake", at(-0.385, -0.10, -0.446)), "handbrake")
	_mk("HandBrakeRot/HandBrake/HandBrakeHandPos", at(-0.385, 0.085, -0.355))
	put("GearStick", _mk("Transmission", at(-0.385, 0.264, -0.452)), "stick")
	_mk("Ignition", at(0.17, 0.44, 0.0))
	_mk("LightSwitch", at(0.259, 0.435, 0.0))
	_mk("Horn", at(0.0, 0.29, 0.155))

	# Lamps. The game lights whatever has the right name.
	for s: String in ["L", "R"]:
		var k := -1.0 if s == "L" else 1.0
		put("Tail" + s, self, "tail light " + s)
		put("Brake" + s, self, "brake light " + s)
		_mk("FLamp" + s, at(k * 0.449, -0.70, -0.065))
		_mk("RLamp" + s, at(k * 0.449, -0.70, -0.065))

	# The fuel cap.
	_mk("CarStuff/TankCap", at(0.665, -0.33, -0.22))
	put("FuelCap", _mk("CarStuff/TankCap/Cap", at(0.665, -0.33, -0.22)), "cap")
	_mk("CarStuff/TankCap/ClosedPos", at(0.665, -0.33, -0.22))
	_mk("CarStuff/TankCap/OpenPos", at(0.70, -0.40, -0.29), Basis(Vector3.BACK, -1.2))

	var needle := _mk("Needle", at(0.0, 0.5225, 0.112), Basis(Vector3.RIGHT, 0.0997))
	var n := Model.piece("Needle")
	used["Needle"] = true
	needle.add_child(n)
	for m: Node in Model.root().get_children():
		if m is MeshInstance3D and not used.has(str(m.name)):
			put(str(m.name), self)
