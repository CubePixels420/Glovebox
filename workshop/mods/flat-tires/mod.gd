extends Node
# Tires that can be shot flat. The guns ask pop() for it.

const Flats := preload("flats.gd")

var glovebox: Node

func car_added(car: Node) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(car) or not car.is_inside_tree() or car.has_node(^"GloveboxFlats") or not car.get("wheels") is Array or (car.get("wheels") as Array).is_empty():
		return
	var f := Flats.new()
	f.name = "GloveboxFlats"
	f.car = car
	car.add_child(f)

static func has_tire(w: Variant) -> bool:
	return is_instance_valid(w) and w is VehicleWheel and w.mounted and not w.has_meta(&"no_tyre")

func pop(car: Node, wheel: Node) -> bool:
	var f := car.get_node_or_null(^"GloveboxFlats")
	return f != null and bool(f.call("pop", (car.get("wheels") as Array).find(wheel)))
