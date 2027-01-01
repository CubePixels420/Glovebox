extends Node3D
# Stands in for the scene of a car's body. The game looks for things by name in there: wheels, slots, pedals, lamps, seats. This builds
# the same tree with the SUV's own pieces in it. The engine, the radio, the mirror and the visors are the V8 car's, so are the exhaust and
# the number plates. The gauges and the wheels are the RV's. The lamps are the game's too, see car.gd.

const Model := preload("model.gd")
const RV := preload("res://glovebox/mods/rv/model.gd")
const UP := 0.60              # how far the ground is below the middle of the car
const PARTS := "res://assets/items/pickupable/parts/"
const CLOSER := Vector3(0, 0.085, 0.105)      # the steering wheel, out of the dash and up to the hands
const MOVED := Vector3(0.06, -0.15, 1.40)      # from the RV's cab to this one, for the driver's side

static var donor: PackedScene

var used := {}

# From the drawing (x right, y up from the ground, z to the back) to the game.
static func at(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y - UP, z)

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

func put(piece_: String, into: Node3D, as_name := "") -> void:
	used[piece_] = true
	var i := 0
	for m in Model.pieces(piece_):
		if as_name != "":
			m.name = as_name if i == 0 else "%s_%d" % [as_name, i]
		var home := Transform3D(m.transform.basis, m.transform.origin - Vector3(0, UP, 0))
		into.add_child(m)
		m.transform = _over(m).affine_inverse() * home
		i += 1

# One of the RV's pieces, moved over to here.
func _rv(piece_: String, into: Node3D, by: Vector3, as_name := "", big := 1.0) -> MeshInstance3D:
	var m := RV.piece(piece_)
	if m == null:
		return null
	if as_name != "":
		m.name = as_name
	var home := Transform3D(m.transform.basis.scaled(Vector3.ONE * big), m.transform.origin + by - Vector3(0, UP, 0))
	into.add_child(m)
	m.transform = _over(m).affine_inverse() * home
	return m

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
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-9.0))
	_borrow(d, "Slots/EngineSlot", at(0.0, 0.74, -1.62))
	_borrow(d, "Slots/CoolantSlot", at(-0.1, 0.86, -2.17))
	_borrow(d, "Slots/RadioSlot", at(0.0, 1.085, -0.755), tilt)
	(get_node(^"Slots/EngineSlot/Muffler") as Node3D).transform = Transform3D(Basis.from_scale(Vector3(1, 1, 0.965)), Vector3.ZERO) * (get_node(^"Slots/EngineSlot/Muffler") as Node3D).transform
	_borrow(d, "CarStuff/particles/Smoke", at(-0.392, 0.312, 2.74), Basis(Vector3.UP, PI)).name = "Smoke"
	_borrow(d, "Slots/FrontMirrorCraft", at(0.0, 1.80, -0.47), Basis(Vector3.UP, PI))
	for s: String in ["Left", "Right"]:
		_borrow(d, "Slots/Napellenzo%sSlot" % s, at(-0.60 if s == "Left" else 0.60, 1.845, -0.41), Basis(Vector3.UP, PI))
	var plates: Array[Node3D] = []
	for s: String in ["Front", "Rear"]:
		var pl := d.get_node(NodePath("Slots/%sLicensePlate/plate" % s)) as Node3D
		pl.get_parent().remove_child(pl)
		pl.owner = null
		plates.append(pl)
	d.free()
	_mk("centerofmass", at(0.0, 0.70, -0.10))
	_mk("Seats/FrontSeat/Seat/SitPos", at(-0.44, 1.05, -0.20))
	_mk("Seats/FrontSeat (1)/Seat/SitPos", at(0.44, 1.05, -0.20))
	_mk("RLPos", at(-0.27, 0.66, -0.80))
	_mk("LLPos", at(-0.56, 0.66, -0.80))

	for w: Array in [["RR", 0.83, 1.66], ["FR", 0.83, -1.66], ["RL", -0.83, 1.66], ["FL", -0.83, -1.66]]:
		_mk("CarStuff/" + str(w[0]), at(w[1], 0.52, w[2]))
		var r := _mk("CarStuff/T%sROT" % w[0], at(w[1], 0.405, w[2]))
		for q: String in ["Tyre", "Rim"]:
			var m := _rv("%s_%s" % [q, w[0]], r, Vector3.ZERO, q, 1.125)
			var side := RV.root().get_node(NodePath("Tyre_" + str(w[0]))) as MeshInstance3D
			m.transform.origin = (m.transform.basis * Vector3.ZERO) + Vector3((RV.root().get_node(NodePath("%s_%s" % [q, w[0]])) as Node3D).position.x - side.position.x, 0, 0) * 1.125

	for e: Array in [["FR", 0.955, -0.93], ["FL", -0.955, -0.93], ["RR", 0.955, 0.21], ["RL", -0.955, 0.21]]:
		var s: String = e[0]
		var slot := _mk("Slots/%sDoorSlot/%sDoor" % [s, s], at(e[1], 0.98, e[2]))
		slot.scene_file_path = PARTS + "suv/suv_%sdoor.tscn" % s.to_lower()
		for q: String in ["Door_%s", "Door_%s_Trim", "Door_%s_In", "Door_%s_Glass", "WinderPlate_%s", "WinderArm_%s", "WinderKnob_%s"]:
			put(q % s, slot)
		slot.set_meta(&"glovebox_sill", 1.262 - UP)
		var k := signf(e[1])
		_mk("Slots/%sDoorSlot/%sDoor/Handle" % [s, s], at(k * 0.898, 0.875, (-0.385 if s[0] == "F" else 0.6625) - 0.02))
		if s[0] == "F":
			var side := "right" if k > 0.0 else "left"
			var mir := _mk("Slots/%sDoorSlot/%sDoor/Mirror" % [s, s], at(k * 1.10, 1.335, -0.735))
			for q: String in [" mirror cam", " mirror", " mirror holder"]:
				put(side + q, mir, side + q)
	var hood := _mk("Slots/HoodSlot/Hood", at(0, 1.22, -1.05))
	hood.scene_file_path = PARTS + "suv/suv_hood.tscn"
	put("Hood", hood)
	var gate := _mk("Slots/TrunkSlot/Trunk", at(0, 1.862, 2.468))
	gate.scene_file_path = PARTS + "suv/suv_gate.tscn"
	gate.set_meta(&"tld_title", "Tailgate")
	for q: String in ["Gate", "GateTrim", "GateGlass", "GateIn"]:
		put(q, gate)
	_plate(plates[1], gate, Transform3D(Basis(Vector3.RIGHT, -0.1046), at(0, 1.013, 2.582)))
	for b: Array in [["Front", -2.50, 0.62], ["Rear", 2.70, 0.60]]:
		var bn := _mk("Slots/%sBumperSlot/SuvBumper" % b[0], at(0, b[2], b[1]))
		bn.scene_file_path = PARTS + "suv/suv_%s_bumper.tscn" % str(b[0]).to_lower()
		put("Bumper" + str(b[0]), bn)
		if b[0] == "Front":
			_plate(plates[0], bn, Transform3D(Basis(Vector3.UP, PI), at(0, 0.620, -2.588)))
	for s: String in ["L", "R"]:
		_mk("HeadLight" + s, at((-1.0 if s == "L" else 1.0) * 0.724, 0.93, -2.38))      # where the beams start

	# Controls.
	var column := Basis(Vector3.RIGHT, deg_to_rad(55.0))     # the wheel's axis points at the driver
	var sw := _mk("SteeringWheelRot/SteeringWheel", at(-0.44, 1.21, -0.72) + CLOSER, column)
	_rv("SteeringWheel", sw, MOVED + CLOSER, "steering wheel")
	# What it sits on, from behind its middle into the dash. This part doesn't turn.
	var tube := CylinderMesh.new()
	tube.top_radius = 0.032
	tube.bottom_radius = 0.046
	tube.height = 0.24
	tube.material = Model.material("p_trim")
	var post := MeshInstance3D.new()
	post.name = "Column"
	post.mesh = tube
	_mk("Fit").add_child(post)
	post.transform = Transform3D(column, at(-0.44, 1.21, -0.72) + CLOSER - column.y * 0.155)
	_mk("SteeringWheelRot/SteeringWheel/LH", at(-0.63, 1.25, -0.74) + CLOSER)
	_mk("SteeringWheelRot/SteeringWheel/RH", at(-0.25, 1.25, -0.74) + CLOSER)
	_mk("SteeringWheelRot/SteeringWheel/InteractHorn", at(-0.44, 1.19, -0.70) + CLOSER)
	_rv("Pedal_Gas", _mk("GasRot/Gas", at(-0.285, 0.625, -0.785)), MOVED, "gas")
	_mk("GasRot/Gas/GasPos", at(-0.285, 0.71, -0.84))
	_rv("Pedal_Brake", _mk("BrakeRot/Brake", at(-0.412, 0.96, -1.0)), MOVED, "brake")
	_mk("BrakeRot/Brake/BrakePos", at(-0.412, 0.78, -0.83))
	_rv("Handbrake", _mk("HandBrakeRot/HandBrake", at(-0.065, 0.864, -0.61)), Vector3(0.06, -0.12, 1.40), "handbrake")
	_mk("HandBrakeRot/HandBrake/HandBrakeHandPos", at(-0.065, 0.92, -0.36))
	_mk("CarStuff/InteractIgnition", at(-0.34, 1.128, -0.81))
	_mk("CarStuff/InteractLight", at(-0.68, 1.16, -0.83))

	for s: String in ["L", "R"]:
		var k := -1.0 if s == "L" else 1.0
		_mk("FLamp" + s, at(k * 0.88, 1.08, 2.62))
		_mk("RLamp" + s, at(k * 0.88, 0.79, 2.64))
	_mk("CarStuff/TankCap", at(-0.972, 1.02, 1.42))
	put("TankCap", _mk("CarStuff/TankCap/Cap", at(-0.972, 1.02, 1.42)), "cap")
	_mk("CarStuff/TankCap/ClosedPos", at(-0.972, 1.02, 1.42))
	_mk("CarStuff/TankCap/OpenPos", at(-1.02, 1.02, 1.36), Basis(Vector3.UP, 1.2))
	_mk("VonoHorog/VonoHorogTarget", at(0, 0.50, 2.84))
	var ball := MeshInstance3D.new()
	ball.name = "HitchBall"
	add_child(ball)
	ball.mesh = _ball()
	ball.position = at(0, 0.0, 2.84)
	ball.set_meta(&"tld_no_wear", true)

	# The RV's things: gauges and the gear lever.
	var rest := _mk("Fit")
	for n: String in ["GaugeCluster", "GearLever", "Needle_Speed", "Needle_Rpm", "Needle_Fuel", "Needle_Temp", "Needle_Oil"]:
		_rv(n, rest, MOVED)
	for m: Node in Model.root().get_children():
		if not used.has(str(m.name)):
			put(str(m.name), rest)

# A number plate, on what it's screwed to.
func _plate(p: Node3D, onto: Node3D, where: Transform3D) -> void:
	p.name = "LicensePlate"
	onto.add_child(p)
	p.transform = _over(p).affine_inverse() * where

static var _ball_mesh: ArrayMesh

static func _ball() -> ArrayMesh:
	if _ball_mesh == null:
		var s := SphereMesh.new()
		s.radius = 0.028
		s.height = 0.056
		var c := CylinderMesh.new()
		c.top_radius = 0.012
		c.bottom_radius = 0.018
		c.height = 0.06
		var st := SurfaceTool.new()
		st.append_from(s, 0, Transform3D(Basis(), Vector3(0, 0.525, 0)))
		st.append_from(c, 0, Transform3D(Basis(), Vector3(0, 0.48, 0)))
		_ball_mesh = st.commit()
		_ball_mesh.surface_set_material(0, Model.material("p_chrome"))
	return _ball_mesh
