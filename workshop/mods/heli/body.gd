extends Node3D
# Stands in for the scene of a car's body. The game looks for things by name in there: doors, lamps, seats, the fuel cap.
# This builds the same tree with the helicopter's pieces in it. It has no wheels.

const Model := preload("model.gd")
const HIPS := [Vector3(-0.42, 1.02, -1.62), Vector3(0.42, 1.02, -1.62), Vector3(-0.55, 1.02, -0.62), Vector3(0.0, 1.02, -0.62), Vector3(0.55, 1.02, -0.62)]
const APART := ["Rotor", "TailRotor"]        # those turn, heli.gd takes them

const V8 := "res://assets/items/cars/full/car07_full/car07_full.tscn"
const ENGINE := Vector3(0, 2.345, 0.95)      # the middle of it
const COOLER := Vector3(-0.10, 2.22, -0.71)
const RADIO := Vector3(0.145, 1.17, -2.36)   # in the dash, where nobody has made a place for it

static var donor: PackedScene
var cap_at := Vector3.INF
# What another kind of helicopter has in other places. They're kept in the packed scene, and that only keeps exported ones.
@export var dir := Model.DIR         # where its pieces come from
@export var hips: Array = HIPS
@export var engine_at := ENGINE
@export var cooler_at := COOLER
@export var radio_at := RADIO
@export var com := Vector3(0, 1.25, -0.25)
@export var cap_out := 1.0           # the fuel cap is on the right, or -1 on the left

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
	for n: String in Model.names(dir):
		if n in APART or n == "FuelCap":
			continue
		var p := Model.piece(n, dir)
		if n == "Door_Trunk" or n == "Door_Hood":
			# The game's lids turn around their own Y. These are on the left side, with their hinges at the top.
			var what := n.trim_prefix("Door_")
			var turn := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
			var lid := _mk("Slots/%sSlot/%s" % [what, what], p.transform * turn)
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
	_mk("centerofmass", Transform3D(Basis(), com))
	_mk("Colliders/Seat/SitPos", Transform3D(Basis(), hips[0]))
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
		var at := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-16.0)), radio_at)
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

# The place for the engine behind the mast and the one for the radiator on the roof in front of it. They're the big V8's own, so the
# game knows how to take them out, fill them up and keep them. What's in there at first, heli.gd says.
func _places() -> void:
	var from := load(V8) as PackedScene
	if from == null:
		return
	var d := from.instantiate() as Node3D
	var room: AABB = (load("res://addons/tld_items/tld_engines.gd") as GDScript).call("spec", "car07engine1").box
	for q: Array in [["EngineSlot", engine_at - room.get_center()], ["CoolantSlot", cooler_at]]:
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

# The fuel cap, on the right side behind the doors, wherever the skin is there.
func _cap() -> void:
	var p := Model.piece("FuelCap", dir)
	if p == null:
		return
	cap_at = p.position
	var shut := Transform3D(Basis(), cap_at)
	_mk("CarStuff/TankCap", shut)
	var cap := _mk("CarStuff/TankCap/Cap", shut)
	_mk("CarStuff/TankCap/ClosedPos", shut)
	# Off, it hangs beside the hole.
	_mk("CarStuff/TankCap/OpenPos", Transform3D(Basis(Vector3.RIGHT, 0.5), cap_at + Vector3(0.035 * cap_out, -0.01, 0.17)))
	p.position = Vector3.ZERO
	cap.add_child(p)
	for m in p.get_children():       # side by side: the game moves every piece of a cap by itself
		if m is Node3D:
			p.remove_child(m)
			cap.add_child(m)
