extends Node3D
# How an officer looks, in everybody's game: dark blue uniform, a cap with a badge, and the revolver he holds when he's on foot.

const GUN := "res://assets/items/pickupable/firearm/revolver/revolver.tscn"
const NAVY := Color(0.10, 0.135, 0.30)

var man: Node3D
var _done := false
var _t := 0.0
var _gun: Node3D
var _hands := []

func _process(dt: float) -> void:
	if not _done:
		_t -= dt
		if _t <= 0.0:
			_t = 0.2
			_dress()
		return
	if _gun == null:
		return
	var walks: bool = man.visible and not man.has_meta(&"glovebox_cuffs") and not (man.get("mode") == CharacterController.Mode.SEATED) and not (man.has_method("is_dead") and man.call("is_dead"))
	_gun.visible = walks
	if not walks:
		if not _hands.is_empty():
			_hands = []
			man.remove_meta(&"hold_hands")
		return
	# Straight ahead at the height of his eyes, tilted the way he looks.
	var tilt := Basis(Vector3.RIGHT, float(man.get("pitch")))
	var eye := Vector3(0, float(man.get("height")) - 0.22, 0)
	_gun.transform = Transform3D(tilt, eye + tilt * Vector3(0.05, 0.0, -0.52))
	var grip := _gun.transform * Vector3(0.0, -0.07, 0.10)
	if _hands.is_empty():
		_hands = [[man, grip], [man, grip]]
		man.set_meta(&"hold_hands", _hands)
	_hands[0][1] = grip + Vector3(-0.035, -0.01, 0.0)
	_hands[1][1] = grip + Vector3(0.02, 0.0, 0.0)

func _dress() -> void:
	var h := man.get_node_or_null(^"HumanModel")
	var sk := h.get("skel") as Skeleton3D if h else null
	if sk == null:
		return
	_done = true
	for m: MeshInstance3D in h.find_children("*", "MeshInstance3D", true, false):
		for i in (m.mesh.get_surface_count() if m.mesh else 0):
			var was := m.mesh.surface_get_material(i) as BaseMaterial3D
			if was and was.resource_name == "munkas_worksuit":
				var c := was.duplicate() as BaseMaterial3D
				c.albedo_color = NAVY
				c.roughness = 0.85
				m.set_surface_override_material(i, c)
	_cap(sk)
	_badge(sk)
	if ResourceLoader.exists(GUN):
		_gun = (load(GUN) as PackedScene).instantiate() as Node3D
		for c: Node in _gun.find_children("*", "CollisionObject3D", true, false) + _gun.find_children("*", "CollisionShape3D", true, false):
			if is_instance_valid(c) and c is CollisionShape3D:
				c.set("disabled", true)
		_gun.name = "Gun"
		_gun.visible = false
		add_child(_gun)

func _mat(c: Color, rough: float, shine := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = shine
	return m

func _add(to: Node3D, mesh: Mesh, at: Transform3D, m: Material) -> void:
	var i := MeshInstance3D.new()
	i.mesh = mesh
	i.material_override = m
	i.transform = at
	i.set_meta(&"tld_no_wear", true)
	to.add_child(i)

func _round(r0: float, r1: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.bottom_radius = r0
	c.top_radius = r1
	c.height = h
	c.radial_segments = 20
	c.rings = 1
	return c

func _on_bone(sk: Skeleton3D, bone: String, at: Vector3) -> Node3D:
	var b := sk.find_bone(bone)
	if b < 0:
		return null
	var a := BoneAttachment3D.new()
	a.name = "Police_" + bone
	sk.add_child(a)
	a.bone_name = bone
	# Upright and facing ahead when he stands straight.
	var rest := sk.get_bone_global_rest(b)
	var n := Node3D.new()
	a.add_child(n)
	var up := (man.global_basis.inverse() * sk.global_basis).orthonormalized()
	n.transform = Transform3D((up * rest.basis.orthonormalized()).inverse(), (rest.basis.orthonormalized().inverse() * (up.inverse() * at)) / sk.global_basis.get_scale().x)
	n.scale = Vector3.ONE / sk.global_basis.get_scale().x
	return n

func _cap(sk: Skeleton3D) -> void:
	var n := _on_bone(sk, "head", Vector3(0, 0.155, -0.015))
	if n == null:
		return
	var navy := _mat(Color(0.012, 0.018, 0.05), 0.8)
	var black := _mat(Color(0.008, 0.008, 0.009), 0.25)
	var gold := _mat(Color(0.75, 0.55, 0.15), 0.3, 0.9)
	_add(n, _round(0.103, 0.106, 0.045), Transform3D(Basis(), Vector3(0, 0, 0)), black)
	_add(n, _round(0.106, 0.142, 0.040), Transform3D(Basis(Vector3.RIGHT, 0.05), Vector3(0, 0.042, -0.004)), navy)
	_add(n, _round(0.142, 0.125, 0.016), Transform3D(Basis(Vector3.RIGHT, 0.05), Vector3(0, 0.069, -0.004)), navy)
	var peak := _round(0.105, 0.108, 0.006)
	_add(n, peak, Transform3D(Basis(Vector3.RIGHT, -0.32).scaled_local(Vector3(0.86, 1, 0.72)), Vector3(0, -0.026, -0.072)), black)
	_add(n, _round(0.021, 0.021, 0.006), Transform3D(Basis(Vector3.RIGHT, PI * 0.5 + 0.2), Vector3(0, 0.040, -0.128)), gold)

func _badge(sk: Skeleton3D) -> void:
	for b: String in ["spine_03", "spine_02", "chest"]:
		if sk.find_bone(b) >= 0:
			var n := _on_bone(sk, b, Vector3(-0.085, 0.09, -0.135))
			_add(n, _round(0.022, 0.022, 0.008), Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO), _mat(Color(0.75, 0.55, 0.15), 0.3, 0.9))
			return
