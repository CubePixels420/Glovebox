extends Node3D
# Stands in for the scene of a car's body. The game looks for things by name in there: doors, lamps, seats, the fuel cap.
# This builds the same tree with the helicopter's pieces in it. It has no wheels.

const Model := preload("model.gd")
const HIPS := [Vector3(-0.42, 1.02, -1.62), Vector3(0.42, 1.02, -1.62), Vector3(-0.55, 1.02, -0.62), Vector3(0.0, 1.02, -0.62), Vector3(0.55, 1.02, -0.62)]
const APART := ["Rotor", "TailRotor"]        # those turn, heli.gd takes them

const V8 := "res://assets/items/cars/full/car07_full/car07_full.tscn"
const ENGINE := Vector3(0, 2.395, 1.06)      # the middle of it
const COOLER := Vector3(-0.10, 2.22, -0.71)
const RADIO := Vector3(0.145, 1.17, -2.36)   # in the dash, where nobody has made a place for it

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
		if n in APART:
			continue
		var p := Model.piece(n)
		if n == "Door_Trunk":
			# The game's lids turn around their own Y. This one is on the left side, with its hinge at the top.
			var turn := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
			var lid := _mk("Slots/TrunkSlot/Trunk", p.transform * turn)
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
	_mk("centerofmass", Transform3D(Basis(), Vector3(0, 1.25, -0.25)))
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
		var at := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-16.0)), RADIO)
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

# The fuel cap, on the right side behind the doors, wherever the skin is there.
func _cap() -> void:
	if cap_at == Vector3.INF:
		cap_at = Vector3(0.8, 1.25, 0.35)
		var best := -INF
		for n: String in ["Body", "Body/Body_low", "Body/Body_band"]:
			var skin := get_node_or_null(NodePath(n)) as MeshInstance3D
			if skin == null or skin.mesh == null:
				continue
			var f := _over(skin) * skin.transform * skin.mesh.get_faces()
			for i in range(0, f.size() - 2, 3):
				var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(3, 1.25, 0.35), Vector3.LEFT, f[i], f[i + 1], f[i + 2])
				if hit is Vector3 and (hit as Vector3).x > best:
					best = (hit as Vector3).x
		if best > 0.2:
			cap_at.x = best
	var shut := Transform3D(Basis(), cap_at)
	_mk("CarStuff/TankCap", shut)
	var cap := _mk("CarStuff/TankCap/Cap", shut)
	_mk("CarStuff/TankCap/ClosedPos", shut)
	_mk("CarStuff/TankCap/OpenPos", Transform3D(Basis(Vector3.BACK, -1.3), cap_at + Vector3(0.03, -0.10, 0)))
	var c := CylinderMesh.new()
	c.top_radius = 0.045
	c.bottom_radius = 0.052
	c.height = 0.035
	c.radial_segments = 12
	c.rings = 1
	var solid := ArrayMesh.new()        # the game throws plain cylinders out
	solid.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, c.get_mesh_arrays())
	var m := MeshInstance3D.new()
	m.name = "FuelCap"
	m.mesh = solid
	var mat := StandardMaterial3D.new()
	mat.resource_name = "p_chrome"
	mat.albedo_color = Color(0.6, 0.6, 0.6)
	mat.metallic = 0.7
	mat.roughness = 0.4
	solid.surface_set_material(0, mat)
	m.set_meta(&"tld_cond", ["heli/FuelCap", "metals", false, []])
	m.basis = Basis(Vector3.BACK, -PI * 0.5)
	cap.add_child(m)
