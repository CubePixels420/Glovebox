extends Node
# Doors like in the old versions. You hold one and move the mouse, it turns as far as your hand does, and it stays where you let go.

# A click counts as a pull that didn't move, so nothing swings open by itself.
const HELD := 1.0

var glovebox: Node
var on := true
var hands: Array = []      # the players' own "hands" nodes

func _ready() -> void:
	glovebox.add_switch("hand_doors", "Pull doors by hand", "Hold a door, hood or trunk and move the mouse. Off: a click opens it.", true, func(v: bool) -> void: on = v)
	get_tree().node_added.connect(func(n: Node) -> void:
		if n.has_signal(&"target_changed") and "_door_moved" in n:
			hands.append(n))

func _input(event: InputEvent) -> void:
	if not on or not (event is InputEventMouseMotion or event is InputEventAction or event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		return
	hands = hands.filter(func(h: Variant) -> bool: return is_instance_valid(h))
	for h: Node in hands:
		var door: Variant = h.get("_door")
		if not is_instance_valid(door):
			continue
		if event is InputEventMouseMotion:
			var o := _opening(door)
			if o and h.get("_key_down") == true and Core.mouse_should_be_captured() and not o.has_method("pull_step"):
				_pull(door, o, Core.mouse_look((event as InputEventMouseMotion).screen_relative), h.get("controller"))
				h.set("_door_moved", HELD)
				get_viewport().set_input_as_handled()
				return
		elif event.is_action_released(h.get("action_interact")) and (_opening(door) or _is_door(door)):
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

# The old rule: right and forward of your view, measured along the way the door moves. One degree of mouse is one degree of door.
func _pull(car: Node, o: VehicleOpening, look: Vector2, by: Node) -> void:
	var u: Dictionary = car.get("_using")
	var grab: Vector3 = u.get("grab", o.handle)
	var frame: Transform3D = (car as Node3D).get_global_transform_interpolated()
	var t := o.amount
	var a := clampf(t, 0.0, 0.98)
	var way := (frame * o.handle_at(a + 0.02, grab) - frame * o.handle_at(a, grab)).normalized()
	var view: Basis = by.call("look_basis")
	var step := 0.0
	if absf((frame.basis.inverse() * way).normalized().y) > 0.6:
		# Hoods and trunks: up and down only.
		var up := view.y.dot(way)
		var ahead := (- view.z).dot(way)
		step = (up if absf(up) > absf(ahead) else ahead) * - look.y
	else:
		step = (view.x * look.x - view.z * - look.y).dot(way)
	t = clampf(t + step / maxf(absf(o.open_angle), 0.2), 0.0, 1.0)
	o.amount = t
	o.target = t
	o.follow = true
	o.pose()
	car.call("set_opening", int(u.index), t, true)
