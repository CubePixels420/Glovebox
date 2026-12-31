extends RefCounted
# A car that shakes with the bass: the whole body on its wheels, the trunk lid most of all, the doors, the hood and the mirrors.
# Only what you see moves: nothing falls off, nothing gets pushed and nobody steers differently.

const BODY := 0.0055         # metres, at 1
const LID := 0.013
const DOOR := 0.0045
const VISOR := 0.0004         # right in front of your eyes, so hardly at all
const MOST := 300            # pieces of one car

var car: Node3D
var lid: Node3D
var _parts: Array = []       # [what, how it was, how we left it, its opening or null, how far that rattles on its own, where in its swing]
var _quiet := true
var _born := Time.get_ticks_msec()

func _init(c: Node3D, l: Node3D) -> void:
	car = c
	lid = l
	_find(car, null)

func _find(n: Node, own: Node3D) -> void:
	for c in n.get_children():
		if _parts.size() >= MOST:
			return
		if not c is Node3D or c is CollisionObject3D or c is Camera3D or c is AudioStreamPlayer3D or c is Light3D or _is_wheel(c):
			continue
		var mine := c as Node3D if _opens(c) else own
		if (c is MeshInstance3D or c is MultiMeshInstance3D) and not _holds(c):
			if (c as Node3D).visible:
				var far := 0.0
				if mine:
					far = LID if is_same(mine, lid) else VISOR if mine.has_meta(&"visor") or str(mine.name).to_lower().contains("visor") else DOOR
				_parts.append([c, (c as Node3D).transform, (c as Node3D).transform, mine, far, randf() * TAU if mine == null else float(mine.get_instance_id() % 628) * 0.01])
		else:
			_find(c, mine)

func _opens(n: Node) -> bool:
	for o: Variant in (car.get("openings") if car.get("openings") is Array else []):
		if is_same(o, n):
			return true
	return false

func _is_wheel(n: Node) -> bool:
	for w: Variant in (car.get("wheels") if car.get("wheels") is Array else []):
		if is_instance_valid(w) and (is_same(w, n) or is_same(w.get("hub"), n)):
			return true
	return false

# Something you touch, sit on or that lies on it hangs below this.
static func _holds(n: Node) -> bool:
	for c in n.get_children():
		if c is CollisionObject3D or c is CollisionShape3D or c is Camera3D or c is VehicleSeat or _holds(c):
			return true
	return false

func now(t: float, much: float, cam: Camera3D) -> void:
	var near := cam != null and cam.global_position.distance_squared_to(car.global_position) < 70.0 * 70.0
	if not near:
		still()
		return
	_quiet = false
	# Two swings that never quite meet, so that it doesn't look like a machine.
	var a := sin(t * 19.0 * TAU)
	var b := sin(t * 23.3 * TAU + 1.0)
	var body := Transform3D(Basis(Vector3.BACK, b * 0.0038 * much) * Basis(Vector3.RIGHT, a * 0.0026 * much), Vector3(b * 0.35, a, b * 0.25) * BODY * much)
	var to_car := car.global_transform.affine_inverse()
	var known := {}
	for i in range(_parts.size() - 1, -1, -1):
		var p: Array = _parts[i]
		if not is_instance_valid(p[0]) or not (p[0] as Node3D).is_inside_tree():
			_parts.remove_at(i)
			continue
		var n := p[0] as Node3D
		if n.transform != p[2]:
			_parts.remove_at(i)      # it moves by itself, like the steering wheel or a needle: hands off
			continue
		var up := n.get_parent() as Node3D
		if up == null:
			continue
		var moved: Transform3D
		if known.has(up):
			moved = known[up]
		else:
			var x := to_car * up.global_transform if up != car else Transform3D()
			moved = x.affine_inverse() * body * x
			var o := p[3] as Node3D
			if o != null and float(p[4]) > 0.0:
				var f := float(p[4]) * much
				var c := sin(t * 27.0 * TAU + float(p[5]))
				moved = moved * Transform3D(Basis(Vector3.RIGHT, c * f * 0.9) * Basis(Vector3.BACK, a * f * 0.5), Vector3(0, c * f * 0.55 + randf_range(-0.12, 0.12) * f, 0) / maxf(x.basis.get_scale().y, 0.0001))
			known[up] = moved
		n.transform = moved * (p[1] as Transform3D)
		p[2] = n.transform

# Doors come off and mirrors get put on: now and then it's looked up again, while nothing shakes.
func old() -> bool:
	return _quiet and Time.get_ticks_msec() - _born > 5000

func still() -> void:
	if _quiet:
		return
	_quiet = true
	for p: Array in _parts:
		if is_instance_valid(p[0]) and (p[0] as Node3D).transform == p[2]:
			(p[0] as Node3D).transform = p[1]
			p[2] = p[1]
