extends RefCounted
# Where your room is in the game's world. On foot your body goes along when you walk around in your room, and you crouch by crouching.
# In a seat the room is bolted to the car.

const DUCK := 0.32           # metres your head goes down until you crouch in the game too
const STAY := 0.10           # how far your head may go upright before the body follows
const HIP := 0.80            # metres from your hip to your eyes
const LEAN := 0.70           # that far over a table at most

var mod: Node
var pl: Node3D
var turn := 0.0              # which way the room is turned: in the world, or in the car
var rest := Transform3D()    # where your head was when the view was centered
var room := Vector3.ZERO     # how far the body already went after your head
var room_was := Vector3.ZERO
var ducked := false          # by really ducking
var crouch := false          # by the stick
var level := 0.0             # 1: the horizon stays level in a car
var tall := 0.0              # metres on top of your height
var _yaw := INF
var _pitch := 0.0
var _mode := -1
var _quiet := 0.0
var fake := false            # the mouse move of this frame was made up by hands.gd

func seated() -> bool:
	return pl.get("mode") == CharacterController.Mode.SEATED and is_instance_valid(pl.get("seat"))

func now(t: Transform3D) -> Transform3D:
	var h := rest.affine_inverse() * t
	return Transform3D(h.basis, h.origin - room)

# From the room to the world.
func frame(drawn: bool) -> Transform3D:
	if seated():
		var st: Transform3D = pl.call("_seat_xf", drawn)
		var b := st.basis.orthonormalized()
		var up := level
		var roll: Variant = (pl.get("seat") as Node).get("view_roll")
		if roll is float:
			up = maxf(up, 1.0 - float(roll))
		var f := -b.z
		if up > 0.0 and absf(f.y) < 0.98:
			b = b.slerp(Basis.looking_at(f, Vector3.UP), up)
		return Transform3D(b * Basis(Vector3.UP, turn), st * _rest_head())
	var eye := float(pl.get("height")) - float(pl.get("eye_below_top"))
	var at := pl.global_position
	var r := room
	if drawn:
		at = pl.get_global_transform_interpolated().origin
		var k := Engine.get_physics_interpolation_fraction()
		r = room_was.lerp(room, k)
		at.y += lerpf(float(pl.get("_view_offset_prev")), float(pl.get("_view_offset")), k)
		if not ducked:
			eye = lerpf(float(pl.get("_eye_prev")), float(pl.get("_eye")), k)
	elif not ducked:
		eye = float(pl.call("_target_eye"))
	var b := Basis(Vector3.UP, turn)
	return Transform3D(b, at + Vector3.UP * (eye + tall) + b * (room - r))

func _rest_head() -> Vector3:
	var r: Variant = (pl.get("seat") as Node).get("rest_head")
	return (r if r is Vector3 else Vector3.ZERO) + Vector3.UP * tall

static func look(b: Basis) -> Vector2:
	var f := -b.z
	if absf(f.y) > 0.985:
		f = (b.y if f.y < 0.0 else -b.y) * Vector3(1, 0, 1) + Vector3(0, f.y, 0)
	return Vector2(atan2(-f.x, -f.z), asin(clampf(-b.z.normalized().y, -1.0, 1.0)))

# Before anything else in a frame: the game gets told where you look.
func update(dt: float) -> void:
	var m := int(pl.get("mode"))
	var h := now(mod.track.head)
	var l := look(h.basis)
	if m != _mode:
		if m == CharacterController.Mode.SEATED:
			turn = 0.0
			_quiet = 0.5
		else:
			turn = float(pl.get("yaw")) - l.x
			_quiet = 0.0
		_mode = m
		room = Vector3(mod.track.head.origin.x - rest.origin.x, 0, mod.track.head.origin.z - rest.origin.z)
		room = rest.basis.inverse() * room
		room_was = room
		h = now(mod.track.head)
		ducked = false
	elif _yaw != INF and not fake:
		# Whatever else turned you: a teleport, the mouse, the stick of a gamepad.
		var d := wrapf(float(pl.get("yaw")) - _yaw, -PI, PI)
		if absf(d) > 0.00001 and _quiet <= 0.0:
			turn = wrapf(turn + d, -PI, PI)
		if mod.track.sim:
			mod.track.sim.call("nod", float(pl.get("pitch")) - _pitch)
	fake = false
	_quiet -= dt
	if seated():
		var st := pl.call("_seat_xf", true) as Transform3D
		var f := frame(true)
		var to: Vector3 = st.affine_inverse() * (f * h.origin)
		var s := pl.get("seat") as Node
		pl.set("head_offset", s.call("clamp_head", to) if s.has_method("clamp_head") else to.limit_length(0.3))
	elif m == CharacterController.Mode.WALK:
		ducked = h.origin.y < -DUCK * (0.8 if ducked else 1.0)
		pl.set("leaning", true)
		var o := (Basis(Vector3.UP, -l.x) * h.origin * Vector3(1, 0, 1)).limit_length(LEAN)
		pl.set("head_offset", Vector3(o.x, (pl.get("head_offset") as Vector3).y, o.z))
	else:
		ducked = false
	_yaw = wrapf(turn + l.x, -PI, PI)
	_pitch = clampf(l.y, -1.5, 1.5)
	pl.set("yaw", _yaw)
	pl.set("pitch", _pitch)

# Walking around in your room.
func step() -> void:
	room_was = room
	if int(pl.get("mode")) != CharacterController.Mode.WALK or pl.get("_load_hold") != null and float(pl.get("_load_hold")) > 0.0:
		return
	var o: Vector3 = now(mod.track.head).origin * Vector3(1, 0, 1)
	# Bending over from the hip your head goes forward and down. As much as fits with how low it is, is leaning, and your feet stay.
	var low := maxf(-now(mod.track.head).origin.y, 0.0)
	var stay := minf(STAY + sqrt(2.0 * HIP * low), LEAN)
	if o.length() < stay:
		_no_wall(o)
		return
	if o.length() > 1.5:              # the headset was put down and picked up somewhere else
		room += o
		return
	var way := Basis(Vector3.UP, turn) * (o - o.normalized() * maxf(stay - 0.02, 0.0))
	var from := pl.global_position
	var hit := (pl as CharacterBody3D).move_and_collide(way + Vector3.UP * 0.02)
	pl.global_position.y = from.y
	var went := Basis(Vector3.UP, -turn) * ((pl.global_position - from) * Vector3(1, 0, 1))
	# Into a wall with your head: the room gives way, so you can't look through it.
	# Leaning over something is fine, as long as there's no wall in front of your eyes.
	room += went
	if hit:
		_no_wall(o - went)

func _no_wall(o: Vector3) -> void:
	if o.length() < 0.08:
		return
	var to := Basis(Vector3.UP, turn) * o
	var from := Vector3(pl.global_position.x, (frame(false) * now(mod.track.head).origin).y, pl.global_position.z)
	var q := PhysicsRayQueryParameters3D.create(from, from + to + to.normalized() * 0.12, Layers.WORLD | Layers.VEHICLES, [(pl as CollisionObject3D).get_rid()])
	var hit := pl.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var free := maxf(from.distance_to(hit.position) - 0.12, 0.0)
		if free < o.length():
			room += o.normalized() * (o.length() - free)

func snap(a: float) -> void:
	# Around your head, not around the middle of the room.
	var h: Vector3 = now(mod.track.head).origin * Vector3(1, 0, 1)
	turn = wrapf(turn + a, -PI, PI)
	var gone := h - Basis(Vector3.UP, -a) * h
	room += gone
	room_was += gone
	_yaw = wrapf(_yaw + a, -PI, PI)
	pl.set("yaw", _yaw)

# Where the headset's own zero point is, for the picture.
func origin() -> Transform3D:
	return frame(true) * Transform3D(Basis(), -room) * rest.affine_inverse()

func center(t: Transform3D) -> void:
	var f := -t.basis.z
	rest = Transform3D(Basis(Vector3.UP, atan2(-f.x, -f.z)), t.origin)
	room = Vector3.ZERO
	room_was = Vector3.ZERO
	if pl and seated():
		turn = 0.0
