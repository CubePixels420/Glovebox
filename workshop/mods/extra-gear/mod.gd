extends Node
# One more gear on top for everything that has gears. This only says which cars get it, with a mark on the car. The numbers are changed
# in fast-parts/boost.gd, together with what the turbos and the nitrous do to them.

const MARK := &"glovebox_gear"          # on the car: how much faster it can go with it
const FASTER := 1.15

var glovebox: Node
var on := true

func _ready() -> void:
	glovebox.add_switch("extra_gear", "Extra gear", "One more gear on top for every car, bus and motorbike: calmer revs when you cruise and about 15 % more top speed. The automatic uses it by itself.", true, func(yes: bool) -> void:
		on = yes
		for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
			car_added(c))

func car_added(car: Node) -> void:
	if on and _has_gears(car):
		car.set_meta(MARK, FASTER)
	elif car.has_meta(MARK):
		car.remove_meta(MARK)

static func _has_gears(car: Node) -> bool:
	var works: Variant = car.get("works")
	return is_instance_valid(works) and str(car.get("vclass")) != "trailer" and works.has_method("forward_ratios") and not (works.call("forward_ratios") as Array).is_empty()
