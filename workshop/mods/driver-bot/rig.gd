extends RefCounted
# Moves the robot: hands on the wheel, foot on the pedals, eyes on the road. Everything here is only for show, so every player's
# game does it for itself.

const UPPER := 0.247         # shoulder to elbow, elbow to hand, hip to knee, knee to foot: as he was built
const LOWER := 0.270
const THIGH := 0.325
const SHIN := 0.377
const TURN := 0.9            # how far a hand goes along with the wheel before it takes a new hold

var car: RigidBody3D
var root: Node3D             # holds all his parts
var part := {}
var rest := {}
var seated := Vector3.ZERO   # moves him onto the cushion
var _hand := {}
var _foot := {}
var _steer := 0.0
var _lean := 0.0
var _nod := 0.0
var _gas := 0.0
var _v := 0.0
var _t := 0.0
var _panel := Transform3D()  # where his panel is, if it isn't on his shoulder
var _moved := false
var _wheel: Node3D

static func of(place: Node, in_car: RigidBody3D) -> RefCounted:
	var head := place.find_child("Head", true, false) as Node3D
	if head == null or head.is_queued_for_deletion():
		return null
	var r: RefCounted = load("res://glovebox/mods/driver-bot/rig.gd").new()
	r.car = in_car
	r.root = head.get_parent()
	for n in (r.root as Node).get_children():
		if n is Node3D:
			# How he was built. He may have been moved about already, then his arms would go on wrong.
			if not n.has_meta(&"as_built"):
				n.set_meta(&"as_built", (n as Node3D).transform)
			r.part[str(n.name)] = n
			r.rest[str(n.name)] = n.get_meta(&"as_built")
	r._small_button()
	r._wheel = in_car.get_node_or_null(^"SteeringPivot/SteeringWheel") as Node3D
	r._sit(place)
	return r

# The little button between the dial and the one to turn around: whether he stops at buildings. Lit green when he does.
func _small_button() -> void:
	if not part.has("Turn") or not part.has("Dial"):
		return
	var b := root.get_node_or_null(^"Stops") as Node3D
	if b == null:
		b = Node3D.new()
		b.name = "Stops"
		var tilt := Basis(Vector3.BACK, deg_to_rad(-38.0))
		var mid := ((rest.Turn as Transform3D).origin + (rest.Dial as Transform3D).origin) * 0.5
		b.transform = Transform3D(tilt, mid + tilt * Vector3(0.037, 0.0, 0.0))
		for q: Array in [["Ring", 0.0125, 0.010, 0.0, Color(0.05, 0.05, 0.055)], ["Cap", 0.0092, 0.010, 0.004, Color(0.1, 0.55, 0.16)]]:
			var m := MeshInstance3D.new()
			m.name = q[0]
			var c := CylinderMesh.new()
			c.top_radius = float(q[1]) * 0.92
			c.bottom_radius = q[1]
			c.height = q[2]
			c.radial_segments = 12
			c.rings = 0
			m.mesh = c
			var mat := StandardMaterial3D.new()
			mat.albedo_color = q[4]
			mat.roughness = 0.45
			m.material_override = mat
			m.position.y = q[3]
			m.set_meta(&"tld_no_wear", true)
			b.add_child(m)
		b.set_meta(&"as_built", b.transform)
		root.add_child(b)
	part["Stops"] = b
	rest["Stops"] = b.get_meta(&"as_built")

func show_stops(on: bool) -> void:
	var cap := (part.Stops as Node3D).get_node_or_null(^"Cap") as MeshInstance3D if part.has("Stops") and is_instance_valid(part.Stops) else null
	var m := cap.material_override as StandardMaterial3D if cap else null
	if m and m.emission_enabled != on:
		m.emission_enabled = on
		m.emission = Color(0.1, 0.8, 0.2)
		m.emission_energy_multiplier = 1.4
		m.albedo_color = Color(0.1, 0.55, 0.16) if on else Color(0.17, 0.2, 0.17)
		cap.position.y = 0.0015 if on else 0.004          # pushed in when it's on

func fine() -> bool:
	return is_instance_valid(root) and not root.is_queued_for_deletion() and root.is_inside_tree()

# Finds the cushion under him and the backrest behind him in the car's own model.
func _sit(place: Node) -> void:
	var from: Vector3 = place.position
	var down := _hit(from + Vector3(0, 0.30, -0.08), Vector3.DOWN, 0.62, place)
	if down < INF:
		seated.y = clampf(0.30 - down - 0.012, -0.30, 0.22)
	var back := _hit(from + Vector3(0, seated.y + 0.36, -0.05), Vector3.BACK, 0.55, place)
	if back < INF:
		seated.z = clampf(back - 0.05 - 0.185, -0.12, 0.16)
	root.position = seated
	if car.get("vclass") == "bike" and rest.has("Panel"):
		_on_the_back(place)

# On a motorbike there's nobody next to him. His panel goes on the tail: behind you when you ride along, and if there's no room for
# you it faces whoever stands behind the bike.
func _on_the_back(place: Node) -> void:
	var seats: Array = car.get("seats")
	var last: Vector3 = (seats[-1] as Node3D).position
	var tail: float = (car.get("_body_box") as AABB).end.z
	var alone := seats.size() == 1
	var z := minf(last.z + (0.30 if alone else 0.33), tail - 0.02)
	var top := INF
	while top == INF and z > last.z + (0.12 if alone else 0.26):
		top = _hit(Vector3(0, last.y, z), Vector3.DOWN, 1.1, place)
		if top == INF:
			z -= 0.03
	var floor_y := last.y - (top if top < INF else 0.7)
	var y := floor_y if alone else maxf(floor_y, last.y - 0.60)       # with somebody on the seat in front of it: as high as the seat
	var to := Vector3.FORWARD if not alone else Vector3.BACK      # the side it's read from
	var b := Basis(to, Vector3.UP, to.cross(Vector3.UP)) * Basis(Vector3.BACK, deg_to_rad(-34.0))
	var built := Transform3D(Basis(Vector3.BACK, deg_to_rad(-38.0)), (rest.Panel as Transform3D).origin)
	_panel = root.transform.affine_inverse() * (place as Node3D).transform.affine_inverse() * Transform3D(b, Vector3(0, y + 0.095, z)) * built.affine_inverse()
	_moved = true
	var panel: Node3D = part.Panel
	if y - floor_y > 0.03 and not panel.has_node(^"Stem"):
		var stem := MeshInstance3D.new()
		stem.name = "Stem"
		var c := CylinderMesh.new()
		c.top_radius = 0.012
		c.bottom_radius = 0.012
		c.height = y + 0.05 - floor_y
		c.radial_segments = 8
		c.rings = 0
		stem.mesh = c
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color(0.1, 0.1, 0.1)
		stem.material_override = dark
		panel.add_child(stem)
		stem.transform = (_panel * (rest.Panel as Transform3D)).affine_inverse() * root.transform.affine_inverse() * (place as Node3D).transform.affine_inverse() * Transform3D(Basis(), Vector3(0, (y + 0.05 + floor_y) * 0.5, z))

func _hit(from: Vector3, dir: Vector3, far: float, but: Node) -> float:
	var best := INF
	var inv := car.global_transform.affine_inverse()
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or not m.is_visible_in_tree() or but.is_ancestor_of(m) or m.mesh.get_faces().is_empty():
			continue
		var to := (inv * m.global_transform).affine_inverse()
		var a := to * from
		var b := to * (from + dir * far)
		if not m.get_aabb().grow(0.001).intersects_segment(a, b):
			continue
		var tm := m.mesh.generate_triangle_mesh()
		if tm == null:
			continue
		var h := tm.intersect_segment(a, b)
		if not h.is_empty():
			best = minf(best, ((inv * m.global_transform) * (h.position as Vector3)).distance_to(from))
	return best

func _limb(a: String, b: String, end: String, at: Vector3, l1: float, l2: float, out: Vector3, turn: Basis) -> void:
	var top: Vector3 = (part[a] as Node3D).position
	var d := at - top
	var far := d.length()
	var stretch := maxf(far / ((l1 + l2) * 0.985), 1.0)
	l1 *= stretch
	l2 *= stretch
	far = maxf(far, absf(l1 - l2) + 0.02)
	d = d.normalized()
	var x := (l1 * l1 - l2 * l2 + far * far) / (2.0 * far)
	var side := (out - d * out.dot(d)).normalized()
	var joint := top + d * x + side * sqrt(maxf(l1 * l1 - x * x, 0.0))
	_aim(a, top, joint, b, stretch)
	_aim(b, joint, at, end, stretch)
	(part[end] as Node3D).transform = Transform3D(turn * (rest[end] as Transform3D).basis, at)

# Turns a piece so that its far end points at the next joint.
func _aim(n: String, from: Vector3, to: Vector3, next: String, stretch: float) -> void:
	var was: Vector3 = ((rest[next] as Transform3D).origin - (rest[n] as Transform3D).origin).normalized()
	var now := (to - from).normalized()
	var q := Quaternion(was, now) if was.dot(now) > -0.999 else Quaternion(Vector3.UP, PI)
	(part[n] as Node3D).transform = Transform3D(Basis(q) * Basis.from_scale(Vector3.ONE.lerp(Vector3.ONE * stretch, was.abs().dot(Vector3.ONE) * 0.5)), from)

func step(dt: float, brakes: bool, gas: bool) -> void:
	if not fine() or not part.has("Hand_L"):
		return
	_t += dt
	var v: float = car.call("forward_speed")
	var acc := clampf((v - _v) / maxf(dt, 0.001), -8.0, 8.0)
	_v = v
	var steer := float(car.get("steer"))
	_steer = lerpf(_steer, steer, 1.0 - exp(-dt * 7.0))
	_lean = lerpf(_lean, clampf(steer * v * 0.05, -0.10, 0.10), 1.0 - exp(-dt * 3.0))
	_nod = lerpf(_nod, clampf(acc * 0.018, -0.07, 0.07), 1.0 - exp(-dt * 5.0))
	_gas = move_toward(_gas, 1.0 if gas else 0.0, dt * 4.0)
	# His back leans a little into bends, his head looks where the car is going.
	var shake := sin(_t * 23.0) * minf(absf(v) * 0.00012, 0.003)
	var torso := Basis.from_euler(Vector3(_nod, 0.0, _lean))
	for n: String in ["Body", "Head", "ArmU_L", "ArmU_R", "Panel", "Button", "Dial", "Turn", "Stops"]:
		if part.has(n):
			var r: Transform3D = rest[n]
			var own := Transform3D((part[n].get_meta(&"turn", Basis()) as Basis) * r.basis, r.origin)
			(part[n] as Node3D).transform = _panel * own if _moved and n in ["Panel", "Button", "Dial", "Turn", "Stops"] else Transform3D(torso, Vector3(0, shake, 0)) * own
	var look := clampf(_steer * 1.5, -0.9, 0.9) + sin(_t * 0.37) * 0.10 * float(absf(_steer) < 0.05)
	var head: Node3D = part.Head
	head.basis = torso * Basis.from_euler(Vector3(-0.04 + _nod, look, -_lean * 0.6)) * (rest.Head as Transform3D).basis
	_hands(dt)
	_feet(dt, brakes)

func _hands(dt: float) -> void:
	var to := root.global_transform.affine_inverse()
	var got: Array = car.call("hand_targets", car.get("occupants")[0]) if not (car.get("occupants") as Array).is_empty() and is_instance_valid(car.get("occupants")[0]) else []
	if (got.size() < 2 or got[0][0] == null) and _wheel != null and "_hands" in car and (car.get("_hands") as Array).size() >= 2:
		got = [[_wheel, car.get("_hands")[0]], [_wheel, car.get("_hands")[1]]]
	for i in 2:
		var n := "L" if i == 0 else "R"
		var at: Vector3 = (rest["Hand_" + n] as Transform3D).origin
		var turn := Basis()
		if got.size() == 2 and got[i][0] is Node3D and is_instance_valid(got[i][0]):
			var on: Node3D = got[i][0]
			var p: Vector3 = to * (on.global_transform * (got[i][1] as Vector3))
			if is_same(on, _wheel):
				# Along with the wheel for a bit, then back to where it started.
				var hub := to * _wheel.global_position
				var axis := (to.basis * ((_wheel.get_parent() as Node3D).global_basis.y)).normalized()
				var a := _angle()
				p = hub + (p - hub).rotated(axis, wrapf(a, -TURN, TURN) - a)
				turn = Basis(axis, wrapf(a, -TURN, TURN) * 0.6)
			at = p + Vector3(0, 0.0, 0.012)
		var k := "h" + n
		_hand[k] = at if not _hand.has(k) or (_hand[k] as Vector3).distance_to(at) > 1.5 else (_hand[k] as Vector3).lerp(at, 1.0 - exp(-dt * 11.0))
		_limb("ArmU_" + n, "ArmL_" + n, "Hand_" + n, _hand[k], UPPER, LOWER, Vector3(-0.6 if i == 0 else 0.6, -1.0, 0.1), turn)

# How far the wheel has been turned.
func _angle() -> float:
	if _wheel == null:
		return 0.0
	if not _wheel.has_meta(&"bot_rest"):
		_wheel.set_meta(&"bot_rest", _wheel.basis.orthonormalized())
	var b := (_wheel.get_meta(&"bot_rest") as Basis).inverse() * _wheel.basis.orthonormalized()
	return atan2(-b.x.z, b.x.x)

func _feet(dt: float, brakes: bool) -> void:
	var to := root.global_transform.affine_inverse() * car.global_transform
	var gas := _pedal("gas", to)
	var brake := _pedal("brake", to)
	var pegs: Dictionary = car.get("_driver_at") if car.get("vclass") == "bike" else {}
	for n: String in ["L", "R"]:
		var at: Vector3 = (rest["Foot_" + n] as Transform3D).origin
		var tip := Basis()
		if pegs.has("foot_" + n.to_lower()):
			at = to * (pegs["foot_" + n.to_lower()] as Vector3) + Vector3(0, 0.07, 0.02)
		elif n == "R" and gas != Vector3.INF:
			at = (brake if brakes and brake != Vector3.INF else gas) + Vector3(0, -0.03, 0.13)
			tip = Basis(Vector3.RIGHT, 0.45 - (_gas * 0.22 if not brakes else 0.15))
		elif n == "L" and gas != Vector3.INF:
			at = Vector3(at.x, minf(gas.y - 0.06, at.y + 0.2), gas.z + 0.18)
			tip = Basis(Vector3.RIGHT, 0.25)
		at = at.limit_length(0.86)
		_foot[n] = at if not _foot.has(n) else (_foot[n] as Vector3).lerp(at, 1.0 - exp(-dt * 9.0))
		_limb("LegU_" + n, "LegL_" + n, "Foot_" + n, _foot[n], THIGH, SHIN, Vector3((0.12 if pegs.is_empty() else 0.55) * (1.0 if n == "R" else -1.0), 1.0, -0.6), tip)

func _pedal(kind: String, to: Transform3D) -> Vector3:
	var works: Variant = car.get("works")
	if not is_instance_valid(works):
		return Vector3.INF
	for p: Array in works.get("_pedals"):
		if str(p[4]) == kind and is_instance_valid(p[0]):
			var n := p[0] as Node3D
			var c := n.get_child(0) as Node3D if n.get_child_count() > 0 else null
			for k in n.find_children("*", "MeshInstance3D", true, false):
				return to * (car.global_transform.affine_inverse() * (k as MeshInstance3D).global_transform) * (k as MeshInstance3D).get_aabb().get_center()
			return to * (car.global_transform.affine_inverse() * (c if c else n).global_position)
	return Vector3.INF
