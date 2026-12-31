extends Node
# Doors like in the old versions. You hold one and move the mouse, it turns as far as your hand does, and it stays where you let go.

# A click counts as a pull that didn't move, so nothing swings open by itself.
const HELD := 1.0

var glovebox: Node
var on := true
var hand := preload("pull.gd").new()
var held: Object           # what's being pulled now
var holder: Node           # by which hands
var hands: Array = []      # the players' own "hands" nodes

func _ready() -> void:
	glovebox.add_switch("hand_doors", "Pull doors by hand", "Hold a door, hood or trunk and move the mouse. Off: a click opens it.", true, func(v: bool) -> void: on = v)
	get_tree().node_added.connect(func(n: Node) -> void:
		if n.has_signal(&"target_changed") and "_door_moved" in n:
			hands.append(n))

var _tell := 0.0

# While you hold a car door it's yours, also when your hand rests. Otherwise the host's game would push it back to where it last knew it.
func _process(dt: float) -> void:
	_tell -= dt
	if _tell > 0.0 or not is_instance_valid(held) or not held is VehicleOpening:
		return
	_tell = 0.1
	var o := held as VehicleOpening
	var car: Variant = o.get("vehicle")
	if not is_instance_valid(car) or car.get("_remote") != true:
		return
	var u: Dictionary = car.get("_using")
	if str(u.get("kind", "")) == "opening" and is_same(car.get("openings")[int(u.index)], o):
		o.target = o.amount
		car.call("set_opening", int(u.index), o.amount, true)

func _input(event: InputEvent) -> void:
	if not on or not (event is InputEventMouseMotion or event is InputEventAction or event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		return
	hands = hands.filter(func(h: Variant) -> bool: return is_instance_valid(h))
	for h: Node in hands:
		var door: Variant = h.get("_door")
		if not is_instance_valid(door) or h.get("_key_down") != true and event is InputEventMouseMotion:
			# Every player in the game has hands. Only the ones that hold it can let go of it.
			if is_same(holder, h):
				held = null
			continue
		if event is InputEventMouseMotion:
			var o := _opening(door)
			var part := o == null and _is_door(door)
			if (part and door.call("wants_drag") or o and not o.has_method("pull_step")) and Core.mouse_should_be_captured():
				if not is_same(held, o if o else door):
					held = o if o else door
					holder = h
					hand.begin()
				var look := Core.mouse_look((event as InputEventMouseMotion).screen_relative)
				if part:
					_pull_door(door, look, h.get("controller"))
				else:
					_pull(door, o, look, h.get("controller"))
				h.set("_door_moved", HELD)
				get_viewport().set_input_as_handled()
				return
		elif event.is_action_released(h.get("action_interact")):
			if is_same(holder, h):
				held = null
			if _opening(door) or _is_door(door):
				h.set("_door_moved", HELD)

# The car door being held. Sun visors keep their click.
static func _opening(car: Node) -> VehicleOpening:
	if not car is Vehicle:
		return null
	var u: Dictionary = car.get("_using")
	if str(u.get("kind", "")) != "opening":
		return null
	var o: VehicleOpening = car.get("openings")[int(u.index)]
	return null if o.has_meta(&"visor") else o

# Doors of buildings, and lids of things.
static func _is_door(n: Node) -> bool:
	return n is Door or (n.get_script() is Script and str((n.get_script() as Script).resource_path).ends_with("tld_lid_handle.gd"))

# In VR it follows the hand that holds it.
func _palm(by: Node) -> Vector3:
	var v := get_node_or_null(^"/root/Glovebox/vr")
	return v.call("pulling", by) if v and v.has_method("pulling") else Vector3.INF

# One degree of mouse is one degree of door.
func _pull(car: Node, o: VehicleOpening, look: Vector2, by: Node) -> void:
	var u: Dictionary = car.get("_using")
	var grab: Vector3 = u.get("grab", o.handle)
	var frame: Transform3D = (car as Node3D).get_global_transform_interpolated()
	var at := func(a: float) -> Vector3: return frame * o.handle_at(a, grab)
	var palm := _palm(by)
	var t := hand.follow(o.amount, at, palm) if palm.is_finite() else hand.move(o.get_instance_id(), look, o.amount, at, by.call("look_basis"), _eye(by), absf(o.open_angle))
	var arrived := t != o.amount and (t <= 0.0 or t >= 1.0)
	o.amount = t
	o.target = t
	o.follow = true
	o.pose()
	# The other players get where it stops for certain, not only roughly.
	car.call("set_opening", int(u.index), t, true, arrived)

func _pull_door(d: Node, look: Vector2, by: Node) -> void:
	if d is Door:
		var door := d as Door
		if not door.dragging:
			return
		door.call("_claim")
		var palm := _palm(by)
		var t := hand.follow(door.amount, door._handle_world, palm, -1.0 if door.two_way else 0.0) if palm.is_finite() else hand.move(door.get_instance_id(), look, door.amount, door._handle_world, by.call("look_basis"), _eye(by),
				deg_to_rad(door.open_rotation_degrees.length()), -1.0 if door.two_way else 0.0)
		door.amount = t
		door.target = t
		door.set("_open_left", door.auto_close if absf(t) > 0.0 else 0.0)
		return
	var lid: Node = d.get("lid")
	if not is_instance_valid(lid) or not lid.get("_dragging"):
		return
	var body := lid.get_parent() as Node3D
	var mid: Vector3 = lid.get("_mid")
	var at := func(a: float) -> Vector3: return body.global_transform * ((lid.call("_pose_xf", a) as Transform3D) * mid)
	var palm := _palm(by)
	var t := hand.follow(float(lid.get("_target")), at, palm) if palm.is_finite() else hand.move(lid.get_instance_id(), look, float(lid.get("_target")), at, by.call("look_basis"), _eye(by), 1.7)
	lid.set("_target", t)
	lid.set("_amount", t)

static func _eye(by: Node) -> Vector3:
	return by.call("eye_position") if by.has_method("eye_position") else (by as Node3D).global_position + Vector3.UP * 1.6
