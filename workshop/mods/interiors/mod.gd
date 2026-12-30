extends Node
# Gloveboxes that open and hold things, windows you wind down, and rear seats that come out.

const CAR := "res://addons/tld_items/tld_car.gd"
const Parts := preload("parts.gd")
const Steps := preload("steps.gd")
const Loads := preload("loads.gd")
const Lamp := preload("lamp.gd")
const TruckRadio := preload("truck_radio.gd")

var glovebox: Node
var opts := { gloveboxes = true, windows = true, seats = true }

func _ready() -> void:
	glovebox.add_switch("gloveboxes", "Gloveboxes open", "Put something in by looking at the open glovebox with it in your hands. Applies to cars that load after you change it.", true, func(on: bool) -> void: opts.gloveboxes = on)
	glovebox.add_switch("windows", "Car windows open", "Hold the window handle and move the mouse. Applies to cars that load after you change it.", true, func(on: bool) -> void: opts.windows = on)
	glovebox.add_switch("seats", "Rear seats come out", "Look at a rear seat and take it out like any other part. Applies to cars that load after you change it.", true, func(on: bool) -> void: opts.seats = on)
	var car := load((get_script() as Script).resource_path.get_base_dir().path_join("car.gd")) as GDScript
	if car and car.can_instantiate():
		car.take_over_path(CAR)
	else:
		glovebox.say("The seat add-on didn't load, so rear seats stay in.")
		opts.seats = false
	get_tree().node_added.connect(_added)
	var s := Node.new()
	s.name = "Siphon"
	s.set_script(load((get_script() as Script).resource_path.get_base_dir().path_join("siphon.gd")))
	add_child(s)

func car_added(car: Node) -> void:
	if car is RigidBody3D and not car.has_node(^"GloveboxLoads"):
		var g := Loads.new()
		g.name = "GloveboxLoads"
		g.car = car
		car.add_child(g)
	if car is Node3D:
		Lamp.fit(car as Node3D)
		TruckRadio.fit(car as Node3D)
	var got: Dictionary = Parts.fit(car, opts)
	glovebox.once(str(got), "%s: %s" % [str(car.get("kind")) if "kind" in car else "starter car", got])
	if str(car.get("kind")) == "bus02_full":
		await get_tree().create_timer(0.3).timeout      # it finishes its back part a moment later
		if is_instance_valid(car):
			Steps.add(car)

func _added(n: Node) -> void:
	if n is RigidBody3D and str(n.name).begins_with("barnelenne"):
		_stool.call_deferred(n)
	if n.has_signal(&"dropped") and "held" in n and n.has_method("pick_up"):
		n.connect(&"dropped", _dropped)

func _stool(b: Variant) -> void:
	await get_tree().physics_frame
	if is_instance_valid(b):
		Loads.simpler(b)

# Something let go of at an open glovebox goes in.
func _dropped(b: RigidBody3D) -> void:
	if not is_instance_valid(b) or not b.is_inside_tree():
		return
	for car in get_tree().get_nodes_in_group(&"vehicle"):
		if (car as Node3D).global_position.distance_to(b.global_position) < 8.0:
			for s in car.get_children():
				if s.has_method("dropped") and s.has_method("place_for") and s.call("dropped", b):
					return
