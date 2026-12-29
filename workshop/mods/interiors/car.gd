extends "res://addons/tld_items/tld_car.gd"
# Adds "take off" to rear seats. Everything else about the car is the game's own.

func _loose_seat(i: int) -> VehicleMount:
	var m: Variant = (get_meta(&"glovebox_seats", {}) as Dictionary).get(i)
	return m as VehicleMount if is_instance_valid(m) else null

func _seat_aimed(by: Node) -> VehicleMount:
	if by == null:
		return null
	var a: Dictionary = _aims.get(by.get_instance_id(), {})
	if str(a.get("kind", "")) != "seat":
		return null
	var m := _loose_seat(int(a.index))
	return m if m and m.mounted and is_free(int(a.index)) else null

# A seat that has been taken out can't be sat in.
func seat_surface_t(i: int, lfrom: Vector3, ldir: Vector3) -> float:
	var m := _loose_seat(i)
	return INF if m and not m.mounted else super(i, lfrom, ldir)

func get_take_off_text(by: Node = null) -> String:
	var t := super(by)
	if t == "":
		var m := _seat_aimed(by)
		if m:
			return "Take out the " + m.title.to_lower()
	return t

func take_off_press(by: Node) -> void:
	var m := _seat_aimed(by)
	if m:
		request_take_off(mounts.find(m), by as Node3D)
		return
	super(by)

func server_take_off(i: int, peer: int, by: Node3D) -> Node:
	if i >= 0 and i < mounts.size():
		var seats_: Dictionary = get_meta(&"glovebox_seats", {})
		for k: int in seats_:
			if seats_[k] == mounts[i] and not is_free(k):
				return null
	return super(i, peer, by)
