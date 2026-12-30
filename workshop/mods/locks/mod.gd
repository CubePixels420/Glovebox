extends Node
# Puts the same lock on every door of every car.

const Locks := preload("locks.gd")

var glovebox: Node

func car_added(car: Node) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(car) or not car.is_inside_tree() or car.has_node(^"GloveboxLocks") or not car.get("openings") is Array:
		return
	var doors: Array = (car.get("openings") as Array).filter(func(o: Variant) -> bool: return is_instance_valid(o) and o is VehicleOpening and o.blocks_when_closed and o.handle != Vector3.ZERO)
	if doors.is_empty():
		return
	var l := Locks.new()
	l.name = "GloveboxLocks"
	l.car = car
	l.doors = doors
	car.add_child(l)
