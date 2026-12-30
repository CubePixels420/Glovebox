extends Node3D
# Stands in for the scene of a car's body. The game looks for things by name in there: wheels, slots, pedals, lamps, seats.
# This builds the same tree with the RV's own pieces in it, and takes the parts that swap between cars from the V8 car.

const Model := preload("model.gd")
const UP := 0.55              # how far the ground is below the middle of the car
const PARTS := "res://assets/items/pickupable/parts/"

const VAN := "res://assets/items/cars/full/bus02_full/bus02_full.tscn"   # its mirrors are the size an RV needs

static var donor: PackedScene
static var _mirrors := {}

var used := {}

# From the drawing (x right, y forward, z up from the ground) to the game.
static func at(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, z - UP, -y)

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
		push_warning("[RV] No piece " + piece_)
		return null
	used[piece_] = true
	m.name = as_name if as_name != "" else piece_
	var home := Transform3D(m.transform.basis, m.transform.origin - Vector3(0, UP, 0))
	into.add_child(m)
	m.transform = (_over(m)).affine_inverse() * home
	return m

# A piece of the V8 car, at the same path.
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
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-8.0))
	_borrow(d, "Slots/EngineSlot", at(0.05, 2.46, 0.66))
	_borrow(d, "Slots/CoolantSlot", at(-0.1, 3.0, 0.83))
	_borrow(d, "Slots/RadioSlot", at(0.0, 2.249, 1.259) + tilt * Vector3(0.0, 0.0, -0.035), tilt)
	var smoke := _borrow(d, "CarStuff/particles/Smoke", at(-0.72, -3.76, 0.36), Basis(Vector3.UP, PI))
	smoke.name = "Smoke"
	# The mirror over the windscreen and the sun visors.
	_borrow(d, "Slots/FrontMirrorCraft", at(0.0, 1.905, 1.965), Basis(Vector3.UP, PI))
	for s: String in ["Left", "Right"]:
		_borrow(d, "Slots/Napellenzo%sSlot" % s, at(-0.665 if s == "Left" else 0.665, 1.905, 1.957), Basis(Vector3.UP, PI))
	d.free()
	_mk("centerofmass", at(0.0, 0.15, 0.72))
	_mk("Seats/FrontSeat/Seat/SitPos", at(-0.5, 1.60, 1.20))
	_mk("Seats/FrontSeat (1)/Seat/SitPos", at(0.5, 1.60, 1.20))
	_mk("RLPos", at(-0.33, 2.2, 0.76))
	_mk("LLPos", at(-0.62, 2.2, 0.76))

	# Wheels.
	for w: Array in [["RR", 0.9, -1.75], ["FR", 0.86, 2.38], ["RL", -0.9, -1.75], ["FL", -0.86, 2.38]]:
		_mk("CarStuff/" + str(w[0]), at(w[1], w[2], 0.5))
		var r := _mk("CarStuff/T%sROT" % w[0], at(w[1], w[2], 0.36))
		put("Tyre_" + str(w[0]), r, "Tyre")
		put("Rim_" + str(w[0]), r, "Rim")

	# Lids and doors. The name of the slot is what the game goes by.
	for s: String in ["L", "R"]:
		var k := -1.0 if s == "L" else 1.0
		var slot := _mk("Slots/F%sDoorSlot/F%sDoor" % [s, s], at(k * 0.98, 2.363, 0.52))
		slot.scene_file_path = PARTS + "rv/rv_f%sdoor.tscn" % s.to_lower()
		for q: String in ["Door", "Window", "VentWindow", "WindowCrank_"]:
			put(q + s, slot)
	_door_mirrors()
	var hood := _mk("Slots/HoodSlot/Hood", at(0, 2.608, 1.396))
	hood.scene_file_path = PARTS + "rv/rv_hood.tscn"
	put("Hood", hood)
	var hd := _mk("Slots/HouseDoorSlot/HouseEntry", at(1.174, 0.034, 1.63))
	hd.scene_file_path = PARTS + "rv/rv_housedoor.tscn"
	put("HouseDoor", hd)
	for h: Array in [["L1", -1.166, -0.1], ["L2", -1.166, -2.83], ["R1", 1.166, -2.83]]:
		var hn := _mk("Slots/Hatch%sSlot/Hatch%s" % [h[0], h[0]], at(h[1], h[2], 0.978))
		hn.scene_file_path = PARTS + "rv/rv_hatch%s.tscn" % str(h[0]).to_lower()
		put("HATCH_" + str(h[0]), hn)

	# Parts that come off.
	for b: Array in [["Front", 3.25], ["Rear", -3.6]]:
		var bn := _mk("Slots/%sBumperSlot/RvBumper" % b[0], at(0, b[1], 0.54), Basis() if b[0] == "Front" else Basis(Vector3.UP, PI))
		bn.scene_file_path = PARTS + "rv/rv_%s_bumper.tscn" % str(b[0]).to_lower()
		put("Bumper" + str(b[0]), bn)
	for s: String in ["L", "R"]:
		var k := -1.0 if s == "L" else 1.0
		var ln := _mk("Slots/%sHeadLightSlot/HeadLight" % ("Left" if s == "L" else "Right"), at(k * 0.682, 3.102, 0.95))
		ln.scene_file_path = PARTS + "head_light.tscn"
		put("Headlamp" + s, ln, "Lamp2")
		put("HeadGlass" + s, ln, "Lamp1")

	# Controls.
	var column := Basis(Vector3.RIGHT, deg_to_rad(55.0))     # the wheel's axis points at the driver
	var sw := _mk("SteeringWheelRot/SteeringWheel", at(-0.5, 2.12, 1.36), column)
	put("SteeringWheel", sw, "steering wheel")
	_mk("SteeringWheelRot/SteeringWheel/LH", at(-0.69, 2.14, 1.40))
	_mk("SteeringWheelRot/SteeringWheel/RH", at(-0.31, 2.14, 1.40))
	_mk("SteeringWheelRot/SteeringWheel/InteractHorn", at(-0.5, 2.10, 1.34))
	put("Pedal_Gas", _mk("GasRot/Gas", at(-0.345, 2.185, 0.775)), "gas")
	_mk("GasRot/Gas/GasPos", at(-0.345, 2.24, 0.86))
	put("Pedal_Brake", _mk("BrakeRot/Brake", at(-0.472, 2.4, 1.11)), "brake")
	_mk("BrakeRot/Brake/BrakePos", at(-0.472, 2.23, 0.93))
	put("Handbrake", _mk("HandBrakeRot/HandBrake", at(-0.125, 2.01, 1.014)), "handbrake")
	_mk("HandBrakeRot/HandBrake/HandBrakeHandPos", at(-0.125, 1.75, 1.0))
	_mk("CarStuff/InteractIgnition", at(-0.40, 2.21, 1.278))
	_mk("CarStuff/InteractLight", at(-0.735, 2.23, 1.232))

	# Lamps. The game lights whatever has the right name.
	for s: String in ["L", "R"]:
		var k := -1.0 if s == "L" else 1.0
		put("LensTail" + s, self, "tail light " + s)
		put("LensBrake" + s, self, "brake light " + s)
		_mk("FLamp" + s, at(k * 0.95, -3.56, 0.94))
		_mk("RLamp" + s, at(k * 0.95, -3.56, 0.77))
	# The fuel cap.
	var tc := _mk("CarStuff/TankCap", at(-0.932, 1.225, 0.72))
	put("FuelCap", _mk("CarStuff/TankCap/Cap", at(-0.932, 1.225, 0.72)), "cap")
	_mk("CarStuff/TankCap/ClosedPos", at(-0.932, 1.225, 0.72))
	_mk("CarStuff/TankCap/OpenPos", at(-0.99, 1.33, 0.62), Basis(Vector3.BACK, 1.2))
	tc.name = "TankCap"

	_mk("VonoHorog/VonoHorogTarget", at(0, -3.83, 0.60))

	# Everything else, each at its own place. fit.gd and dash.gd find what moves or lights up by name.
	var rest := _mk("Fit")
	for m: Node in Model.root().get_children():
		if m is MeshInstance3D and not used.has(str(m.name)):
			put(str(m.name), rest)

# Whole mirrors from the van: glass, housing and arm, bolted to the front of the doors.
func _door_mirrors() -> void:
	if _mirrors.is_empty():
		var d := (load(VAN) as PackedScene).instantiate() as Node3D
		for s: String in ["l", "r"]:
			var from: Vector3 = (d.get_node("f%s mirror bot" % s) as Node3D).position
			for part: String in [" cam", "", " bot"]:
				var m := d.get_node("f%s mirror%s" % [s, part]) as MeshInstance3D
				_mirrors[s + part] = [m.mesh, range(m.get_surface_override_material_count()).map(func(i: int) -> Material: return m.get_surface_override_material(i)), m.position - from]
		d.free()
	var turn := Basis(Vector3.UP, PI).scaled(Vector3.ONE * 1.25)
	for s: String in ["L", "R"]:
		var foot := at((-1.0 if s == "L" else 1.0) * 0.985, 2.17, 1.06)
		var into := _mk("Slots/F%sDoorSlot/F%sDoor/Mirror" % [s, s], foot)
		for part: String in [" cam", "", " bot"]:
			var e: Array = _mirrors[s.to_lower() + part]
			var m := MeshInstance3D.new()
			m.mesh = e[0]
			for i in (e[1] as Array).size():
				m.set_surface_override_material(i, e[1][i])
			m.name = ("left" if s == "L" else "right") + " mirror" + (" holder" if part == " bot" else part)
			into.add_child(m)
			m.transform = _over(m).affine_inverse() * Transform3D(turn, foot + turn * (e[2] as Vector3))
