extends Node3D
# Stands in for the scene of the game's own small trailer. The wheels, the ball at the back and the license plate are that trailer's.

const Model := preload("model.gd")
# where the wheels are along it, how far apart, the ball at the back, the plate
const PLAN := {
	"S": { axles = [0.45], wide = 0.755, ball = 1.80, plate = Vector3(0.0, 0.375, 1.69), all = ["S"], com = Vector3(0.0, 0.40, 0.28) },
	"L": { axles = [1.12, 1.83], wide = 1.075, ball = 3.70, plate = Vector3(0.0, 0.375, 3.59), all = ["L"], com = Vector3(0.0, 0.40, 1.28) },
	"C": { axles = [1.15], wide = 0.755, ball = 2.66, plate = Vector3(0.42, 0.62, 2.512), all = ["C", "CamperLamp", "CamperPorch"], com = Vector3(0.0, 0.55, 0.92) },
}

static var donor: PackedScene
static var what := "S"       # which one is being built just now

func _enter_tree() -> void:
	if get_child_count() == 0:
		_make()

func _make() -> void:
	var p: Dictionary = PLAN[what]
	var n := 0
	for z: float in p.axles:
		var d := donor.instantiate() as Node3D
		for s: Array in [["LeftWheelRot", "WheelL", -1.0], ["RightWheelRot", "WheelR", 1.0]]:
			var x := float(p.wide) * float(s[2])
			var w := _take(d, s[0], Vector3(x, 0.348, z))
			var c := Node3D.new()
			c.position = Vector3(x + 0.055 * float(s[2]), 0.509, z)
			if n > 0:
				w.name = str(s[0]) + str(n + 1)
			c.name = str(s[1]) + (str(n + 1) if n > 0 else "")
			add_child(c)
		if n == 0:
			_take(d, "VonoHorog", Vector3(0.0, 0.442, p.ball))
			_take(d, "RearLicensePlate", p.plate)
		d.free()
		n += 1
	var com := Node3D.new()
	com.name = "CenterOfMass"
	com.position = p.com
	add_child(com)
	for piece: String in p.all:
		for m in Model.pieces(piece):
			add_child(m)
	# Lamps. The game lights whatever has the right name.
	for s: String in ["L", "R"]:
		for l: String in ["brake light ", "tail light ", "index "]:
			for m in Model.pieces("%s_%s%s" % [what, l, s]):
				m.name = l + s
				add_child(m)
	if what == "C":
		Model.root()
		for w: String in Model.moves.keys() + ["LegL", "LegR"]:
			var m := Model.whole(w)
			if m:
				add_child(m)
		_hinge("CamperDoor", ["CamperDoor", "CamperDoorGlass"])
	else:
		_hinge("Gate", [what + "_Gate"])

func _take(d: Node, path: String, to: Vector3) -> Node3D:
	var n := d.get_node(NodePath(path)) as Node3D
	n.get_parent().remove_child(n)
	n.owner = null
	add_child(n)
	n.position = to
	return n

# Something that turns: its node is where the hinge is.
func _hinge(n: String, of: Array) -> void:
	var h := Node3D.new()
	h.name = n
	add_child(h)
	for p: String in of:
		for m in Model.pieces(p):
			if h.position == Vector3.ZERO:
				h.position = m.position
			h.add_child(m)
			m.position -= h.position
