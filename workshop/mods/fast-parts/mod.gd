extends Node
# Adds the fast engine and the high-grip wheels to the Mods page. Nothing else in the game spawns them.

const Parts := preload("parts.gd")

var glovebox: Node

func _ready() -> void:
	_add("Fast engine", Parts.engine_data, "Fits any car, like any other engine. Very fast.")
	_add("High-grip wheel", Parts.wheel_data.bind("small"), "Fits most cars.")
	_add("High-grip wheel, large", Parts.wheel_data.bind("big"), "For the muscle car.")
	_add("High-grip wheel, bus", Parts.wheel_data.bind("bus"), "For buses and trucks.")

# The part's data is only worked out when it's spawned.
func _add(label: String, data: Callable, about: String) -> void:
	glovebox.add_item(label, func() -> Dictionary: return { scene = Parts.PART, data = data.call() }, about)

func car_added(car: Node) -> void:
	var x: Node = Parts.new()
	x.name = "GloveboxFastParts"
	car.add_child(x)
