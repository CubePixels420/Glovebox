extends "res://glovebox/mods/heli/lights.gd"
# The plane's lights and the switches in its dash. The same as the helicopter's, without the searchlight.

func _ready() -> void:
	super()
	if _spot:
		_spot.queue_free()
		_spot = null

func _unhandled_input(_e: InputEvent) -> void:
	pass

func _search(_dt: float, _power: bool) -> void:
	pass

func press(what: String) -> void:
	_claim()
	if what == "cabin":
		cabin = not cabin
	elif what == "gyro":
		heli.set("gyro", heli.get("gyro") != true)
		_hint("Gyro on: {vehicle_steer_left} {vehicle_steer_right} turn it, and it can't roll over any more." if heli.get("gyro") == true else "Gyro off: {vehicle_steer_left} {vehicle_steer_right} roll it, and nothing stops you.")
	_click()

# Without the gyro is how it starts here, so both are kept.
func save_data() -> Dictionary:
	return { cabin = cabin, gyro = heli.get("gyro") == true }

func load_data(d: Dictionary) -> void:
	_take(d.get("cabin", false), OFF, 0, dir, false, d.get("gyro", false))
