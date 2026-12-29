extends Area3D
# The handle of a car window. Hold it and move the mouse, or turn the wheel, and the window goes exactly as far as you want.
# Its height is saved and shared with other players like the game's own mirrors.

signal moved(t: float)

const RATE := 1.1       # how much one turn of the view winds
const NOTCH := 0.08     # one click of the mouse wheel

var amount := 0.0       # 0 closed, 1 open
var shown := 0.0
var slides := false
var way := Vector3.ZERO # which way the glass goes, in this node's frame; for sliding windows
var knob := Callable()  # where the hand holds the handle right now
var _local_until := 0
var vehicle: Node:      # what the player ends up aiming at
	get: return self

const REACH := 0.1      # how close to the handle you have to look
const SUNK := 0.45      # the door's own shape is thicker than it looks and covers the handle

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")
	add_to_group(&"saveable")
	add_to_group(&"net_sync")

# The game asks this before anything else gets the aim. Without it the handle only answers where it sticks out of the door's shape.
func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	if collision_layer == 0 or not is_inside_tree():
		return INF
	var to := global_position - from
	var along := to.dot(dir)
	if along < 0.0 or along > most + SUNK or along > 2.0:
		return INF
	return along if (to - dir * along).length() < REACH else INF

func can_interact(_by: Node) -> bool:
	return true

func get_interact_text() -> String:
	return ("Slide" if slides else "Wind") + " the window (hold and move, or scroll)"

func get_aim_value() -> String:
	return "%d%% open" % roundi(amount * 100.0)

func wants_drag() -> bool:
	return true

func takes_wheel() -> bool:
	return true

func use_press(_by: Node) -> void:
	_claim()

func use_drag(delta: Vector2, _by: Node) -> void:
	var step := delta.y
	if slides:
		var cam := get_viewport().get_camera_3d()
		var w := (global_basis * way).normalized()
		step = delta.x * (signf(w.dot(cam.global_basis.x)) if cam and absf(w.dot(cam.global_basis.x)) > 0.2 else 1.0)
	turn(step * RATE)

func use_release(_by: Node, _tap: bool) -> void:
	_local_until = Time.get_ticks_msec() + 800

func hand_target(_by: Node) -> Array:
	return [self, knob.call() if knob.is_valid() else Vector3.ZERO]

func turn(by_: float) -> void:
	_claim()
	amount = clampf(amount + by_, 0.0, 1.0)

func _claim() -> void:
	_local_until = Time.get_ticks_msec() + 800
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func _unhandled_input(event: InputEvent) -> void:
	if collision_layer == 0 or not event is InputEventMouseButton:
		return
	var s := InputSetup.scroll(event)
	if s == 0 or not Core.mouse_should_be_captured() or not _aimed():
		return
	turn(-float(s) * NOTCH)
	get_viewport().set_input_as_handled()

func _aimed() -> bool:
	for p in get_tree().get_nodes_in_group(&"player"):
		for c in p.get_children():
			if "target" in c and c.has_signal(&"target_changed") and is_same(c.get("target"), self):
				return true
	return false

func _process(dt: float) -> void:
	if shown == amount:
		return
	shown = lerpf(shown, amount, 1.0 - exp(-dt * 18.0))
	if absf(shown - amount) < 0.001:
		shown = amount
	moved.emit(shown)

func save_data() -> Dictionary:
	return { amount = amount }

func load_data(d: Dictionary) -> void:
	amount = clampf(float(d.get("amount", 0.0)), 0.0, 1.0)
	shown = amount
	moved.emit(shown)

func get_net_state() -> Array:
	return [snappedf(amount, 0.001)]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if not state.is_empty() and state[0] is float and Time.get_ticks_msec() >= _local_until:
		amount = clampf(state[0], 0.0, 1.0)
