extends Node3D
# Parked, the camper stands on two legs at the back. They come down to the ground by themselves and hold it level, also where the ground
# isn't or where one tyre has less air than the other. Hitched up, or as soon as it rolls, they're up.

const AT := Vector3(0.80, 0.25, 2.10)        # a leg
const UNDER := 0.047                         # from there down to the bottom of its foot
const DOWN := 0.46                           # m, how far it comes out
const MOST := 0.22                           # rad. On a steeper slope it stays as it is
const STIFF := 190000.0
const CALM := 21000.0

var car: RigidBody3D
var _legs: Array[Node3D] = []
var _rest: Array[Vector3] = []
var _out := [0.0, 0.0]
var _still := 0.0
var _tries := 0.0
var _t := 0.0
var _want := [0.0, 0.0]

func _ready() -> void:
	for n: String in ["LegL", "LegR"]:
		var l := car.get_node_or_null(NodePath("Body/" + n)) as Node3D
		if l:
			_legs.append(l)
			_rest.append(l.position)

func _towed() -> bool:
	var t: Variant = car.get("trailer")
	return t != null and is_instance_valid(t) and (t.get("towed") != null or t.get("holder") != null)

func parked() -> bool:
	return _still > 0.8

func _physics_process(dt: float) -> void:
	var moving: bool = not car.sleeping and car.linear_velocity.length() > 0.45
	_still = 0.0 if moving or _towed() else minf(_still + dt, 2.0)
	if not parked() or car.freeze or car.get("_remote") == true:
		_tries = 0.0
		return
	var b := car.global_basis.orthonormalized()
	var lean := b.y.cross(Vector3.UP)
	if b.y.y < cos(MOST) or lean.length() > MOST:
		return
	if car.sleeping:
		# It went to rest leaning. It gets a few seconds to stand up straight, and then it's left alone for a while.
		_tries += dt
		if absf(lean.dot(b.z)) < 0.006 or _tries > 1.0 and _tries < 40.0:
			return
		_tries = 0.0
		car.sleeping = false
	# Only around its own length. Front to back its wheels and the foot at the drawbar hold it.
	var ax := b.z
	var k := clampf(lean.dot(ax) * STIFF, -7000.0, 7000.0)
	car.apply_torque(ax * (k - car.angular_velocity.dot(ax) * CALM))

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.25
		for i in _legs.size():
			_want[i] = _reach(i) if parked() else 0.0
	for i in _legs.size():
		var o := move_toward(float(_out[i]), float(_want[i]), dt * 0.35)
		if o != float(_out[i]):
			_out[i] = o
			_legs[i].position = _rest[i] - Vector3(0, o, 0)

func _reach(i: int) -> float:
	if not car.is_inside_tree():
		return 0.0
	var from := car.global_transform * Vector3(AT.x * (-1.0 if i == 0 else 1.0), AT.y, AT.z)
	var down := -car.global_basis.y.normalized()
	var q := PhysicsRayQueryParameters3D.create(from, from + down * (DOWN + UNDER), Layers.WORLD, [car.get_rid()])
	var hit := car.get_world_3d().direct_space_state.intersect_ray(q)
	return 0.0 if hit.is_empty() else clampf(from.distance_to(hit.position) - UNDER, 0.0, DOWN)
