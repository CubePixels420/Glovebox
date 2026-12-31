extends Node3D
# Stands in for the scene of a car's body. The game looks for things by name in there: doors, lamps, seats, the fuel cap.
# This builds the same tree with the plane's pieces in it, and with three wheels.

const Model := preload("model.gd")
const HIPS := [Vector3(-0.30, 1.02, -0.22), Vector3(0.30, 1.02, -0.22)]
const APART := ["Prop"]                      # that turns, plane.gd takes it

const V8 := "res://assets/items/cars/full/car07_full/car07_full.tscn"
const ENGINE := Vector3(0, 1.20, -1.88)      # the middle of it, under the cowling
const COOLER := Vector3(-0.095, 1.125, -2.44)      # in the nose, behind the two openings
const RADIO := Vector3(0.075, 1.27, -1.01)
# name of the wheel, where its middle is
const WHEELS := [["FR", Vector3(1.225, 0.31, -0.80)], ["FL", Vector3(-1.225, 0.31, -0.80)], ["RR", Vector3(0, 0.94, 4.70)]]

static var donor: PackedScene
static var cap_at := Vector3.INF

func _enter_tree() -> void:
	if get_child_count() == 0:
		_make()

func _mk(path: String, where := Transform3D()) -> Node3D:
	var n: Node3D = self
	for s in path.split("/"):
		var c := n.get_node_or_null(NodePath(s)) as Node3D
		if c == null:
			c = Node3D.new()
			c.name = s
			n.add_child(c)
		n = c
	n.transform = _over(n).affine_inverse() * where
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

func _make() -> void:
	for n: String in Model.names():
		if n in APART or n == "FuelCap" or n.begins_with("Tyre_") or n.begins_with("Rim_"):
			continue
		var p := Model.piece(n)
		if n == "Door_Hood":
			# The game's lids turn around their own Y. This one is on the left side, with its hinges at the top.
			var turn := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
			var lid := _mk("Slots/HoodSlot/Hood", p.transform * turn)
			for c in p.get_children():
				p.remove_child(c)
				lid.add_child(c)
				if c is Node3D:
					(c as Node3D).transform = turn.affine_inverse() * (c as Node3D).transform
			p.free()
		elif n.begins_with("Door_"):
			var side := n.trim_prefix("Door_")
			var door := _mk("Slots/%sDoorSlot/%sDoor" % [side, side], p.transform)
			for c in p.get_children():
				p.remove_child(c)
				door.add_child(c)
			p.free()
		else:
			add_child(p)
	for w: Array in WHEELS:
		_mk("CarStuff/" + str(w[0]), Transform3D(Basis(), w[1]))
		var r := _mk("CarStuff/T%sROT" % w[0], Transform3D(Basis(), w[1]))
		for q: String in ["Tyre", "Rim"]:
			var p := Model.piece("%s_%s" % [q, w[0]])
			if p == null:
				continue
			for m: Node in [p] + p.get_children():       # side by side, the game takes away what hangs on a wheel's pieces
				if m.get_parent():
					m.get_parent().remove_child(m)
				r.add_child(m)
				(m as Node3D).transform = Transform3D(Basis(), -(w[1] as Vector3))
	_mk("centerofmass", Transform3D(Basis(), Vector3(0, 1.15, -0.28)))
	_mk("Colliders/Seat/SitPos", Transform3D(Basis(), HIPS[0]))
	_radio()
	_places()
	_cap()

# One of the game's own places for a radio, in the middle of the dash. Every radio that fits a car fits in here.
func _radio() -> void:
	var from := load(V8) as PackedScene
	if from == null:
		return
	var d := from.instantiate() as Node3D
	var n := d.get_node_or_null(^"Slots/RadioSlot") as Node3D
	if n:
		var at := Transform3D(Basis(), RADIO)
		var p := find_child("RadioPlace", true, false) as Node3D
		if p:
			at = _over(p) * p.transform
			at.basis = at.basis.orthonormalized()
		_mk("Slots")
		n.get_parent().remove_child(n)
		n.owner = null
		get_node(^"Slots").add_child(n)
		n.transform = _over(n).affine_inverse() * at.translated_local(Vector3(0, 0, -0.035))
	d.free()

# The place for the engine under the cowling and the one for the radiator in the nose. They're the big V8's own, so the
# game knows how to take them out, fill them up and keep them. 
func _places() -> void:
	var from := load(V8) as PackedScene
	if from == null:
		return
	var d := from.instantiate() as Node3D
	var room: AABB = (load("res://addons/tld_items/tld_engines.gd") as GDScript).call("spec", "car07engine1").box
	for q: Array in [["EngineSlot", ENGINE - room.get_center()], ["CoolantSlot", COOLER]]:
		var n := d.get_node_or_null(NodePath("Slots/" + str(q[0]))) as Node3D
		if n == null:
			continue
		var m := n.get_node_or_null(^"Muffler")
		if m:
			n.remove_child(m)
			m.free()
		_mk("Slots")
		n.get_parent().remove_child(n)
		n.owner = null
		get_node(^"Slots").add_child(n)
		n.transform = _over(n).affine_inverse() * Transform3D(Basis(), q[1])
	d.free()

# The fuel cap, on the left side behind the door.
func _cap() -> void:
	var p := Model.piece("FuelCap")
	if p == null:
		return
	cap_at = p.position
	var shut := Transform3D(Basis(), cap_at)
	_mk("CarStuff/TankCap", shut)
	var cap := _mk("CarStuff/TankCap/Cap", shut)
	_mk("CarStuff/TankCap/ClosedPos", shut)
	# Off, it hangs beside the hole.
	_mk("CarStuff/TankCap/OpenPos", Transform3D(Basis(Vector3.RIGHT, 0.5), cap_at + Vector3(-0.035, -0.01, 0.15)))
	p.position = Vector3.ZERO
	cap.add_child(p)
	for m in p.get_children():       # side by side: the game moves every piece of a cap by itself
		if m is Node3D:
			p.remove_child(m)
			cap.add_child(m)
