extends Node
# A robot you can carry. Put it in an empty driver seat and it drives along the road, as long as somebody is on board.

const Seat := preload("seat.gd")
const PART := "res://addons/tld_items/car01_part.tscn"

var glovebox: Node
var speed := 60.0      # km/h
var wait := 60.0       # seconds at each building

func _ready() -> void:
	glovebox.add_slider("driver-bot/speed", "Driver bot speed", "How fast he goes on a straight road, in km/h, unless you turn the dial on his panel. He slows down for bends by himself. Above 200 he drives as fast as the tyres hold. In a helicopter he always flies flat out, and the dial is the height.", 20.0, 210.0, 5.0, speed, func(v: float) -> void: speed = v)
	glovebox.add_slider("driver-bot/wait", "Driver bot stops", "How many seconds it waits at each building. 0: it drives past.", 0.0, 180.0, 5.0, wait, func(v: float) -> void: wait = v)
	glovebox.add_item("Driver bot", func() -> Dictionary: return { scene = PART, data = Seat.data() }, "Put him in an empty driver seat, then get in. On a motorbike, the panel is behind you.", "Vehicle parts")
	glovebox.items[-1]["found"] = { chance = 0.5 }
	var pic := (get_script() as Script).resource_path.get_base_dir().path_join("bot.png")
	if FileAccess.file_exists(pic):
		glovebox.items[-1]["picture"] = pic

func car_added(car: Node) -> void:
	if str(car.get("vclass")) == "trailer" or car.has_method("tail_dead"):       # he can't fly the old plane
		return
	await get_tree().process_frame
	if is_instance_valid(car) and not (car.get("seats") as Array).is_empty():
		Seat.fit(car, self)
