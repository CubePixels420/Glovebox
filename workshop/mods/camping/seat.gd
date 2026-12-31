extends "res://addons/tld_items/tld_bed_seats.gd"
# The game's way of sitting on beds and stools, for one seat on a chair that can be folded, knocked over and carried off.

const Hand := preload("hand.gd")
const UPRIGHT := 0.75

var _spot: StaticBody3D

func begin(b: RigidBody3D, how: Array) -> void:
	body = b
	_owner3d = b
	var out := Vector3.FORWARD
	var eye := Node3D.new()
	eye.set_script(_eye_script())
	eye.name = "BedEye0"
	b.add_child(eye)
	eye.transform = Transform3D(Basis.looking_at(out, Vector3.UP), (how[0] as Vector3) + Vector3.UP * STOOL_EYE_UP)
	eye.set_meta(&"out", out)
	_eyes.append(eye)
	_spot = Spot.new()
	_spot.name = "BedSeat0"        # the game shows its sign for sitting for this name
	_spot.set("seats", self)
	_spot.set_meta(&"moves_you", true)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = how[2]
	cs.shape = bs
	cs.position = how[1]
	_spot.add_child(cs)
	b.add_child(_spot)

func on(yes: bool) -> void:
	var l := Layers.INTERACT if yes else 0
	if _spot.collision_layer != l:
		_spot.collision_layer = l

func busy() -> bool:
	return not _taken.is_empty()

func sit(by: Node) -> void:
	if body.global_basis.y.y > UPRIGHT:
		_sit(by, _eyes[0])

func free_for(_by: Node) -> bool:
	return _taken.is_empty() and body.get("opened") == true and body.global_basis.y.y > UPRIGHT

func all_up() -> void:
	if _sitting and is_instance_valid(_sitting) and _sitting.get(&"seat") == _eye_of:
		_stand_up()

# The game lets its beds go stiff once they lie still. These stay loose, so they can be kicked over, and then you're off.
func _physics_process(_dt: float) -> void:
	if _sitting and is_instance_valid(_sitting) and _sitting.get(&"seat") == _eye_of and is_instance_valid(body) and body.global_basis.y.y < UPRIGHT:
		_stand_up()

# It goes away with somebody on it: here too the others stand up, not only the one who sat there.
func _exit_tree() -> void:
	for i: int in _taken:
		var p := _player_of(int(_taken[i])) as Node3D if _online() else null
		if p and p != _sitting and p.is_inside_tree() and p.has_method(&"exit_seat") and p.get(&"seat") == _eyes[0]:
			p.call(&"exit_seat", p.global_position + Vector3.UP * 0.05)
	_taken.clear()
	super()

# Two who sit down in the same moment: everybody has to pick the same one. The host comes first, then the lower number.
@rpc("any_peer", "call_remote", "reliable")
func _net_sit(i: int, peer: int) -> void:
	if i != 0 or peer != multiplayer.get_remote_sender_id() and multiplayer.get_remote_sender_id() != 1:
		return
	var had := int(_taken.get(0, 0))
	if had == peer:
		return
	if had != 0:
		if had < peer:
			return
		var other := _sitting as Node if had == _me() else _player_of(had)
		if is_instance_valid(other) and other.has_method(&"exit_seat") and other.get(&"seat") == _eyes[0]:
			other.call(&"exit_seat", body.to_global(Vector3(0, 0.02, -0.8)))
		_sitting = null
		_eye_of = null
	super(i, peer)

class Spot extends StaticBody3D:
	var seats: Node
	func _init() -> void:
		collision_layer = 0
		collision_mask = 0
	func use_press(by: Node) -> void:
		seats.call("sit", by)
	func use_release(_by: Node, _tap: bool) -> void:
		pass
	func can_interact(by: Node) -> bool:
		return bool(seats.call("free_for", by))
	func get_interact_text() -> String:
		return "Sit"
	func get_take_off_text(_by: Node = null) -> String:
		return "Pick up"
	func take_off_press(by: Node) -> void:
		(seats.get("body") as Node).call("taken", by)
