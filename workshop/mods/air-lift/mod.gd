extends Node
# Air bags for every car and trailer, and the remote that works them.

const Bag := preload("bag.gd")
const Lift := preload("lift.gd")
const DIR := "res://glovebox/mods/air-lift/"
const PART := "res://addons/tld_items/car01_part.tscn"
const REMOTE := DIR + "remote.tscn"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	var r := RigidBody3D.new()
	r.name = "LiftRemote"
	r.set_script(load(DIR + "remote.gd"))
	for k in r.get_children():
		r.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(r)
	r.free()
	_scene.take_over_path(REMOTE)
	glovebox.add_panel(_panel, "Air lift")
	glovebox.add_item("Air lift bag", func() -> Dictionary: return { scene = PART, data = Bag.data() }, "Take the wheel off, put this on the hub, then put the wheel back. One for every wheel.", "Vehicle parts", "Air lift")
	glovebox.items[-1]["picture"] = DIR + "bag.png"
	glovebox.add_item("Air lift remote", REMOTE, "Hold it. Scroll picks the wheels, the left mouse button lifts and the right one lowers.", "Vehicle parts", "Air lift")
	glovebox.items[-1]["picture"] = DIR + "remote.png"

func car_added(car: Node) -> void:
	if str(car.get("vclass")) == "bike":
		return
	var l := Lift.new()
	l.name = "AirLift"
	car.add_child(l)

func _panel() -> Control:
	var all := VBoxContainer.new()
	all.name = "AirLift"
	all.add_theme_constant_override("separation", 14)
	var row := HFlowContainer.new()
	all.add_child(row)
	for b: Array in [["Put it on the car I'm looking at", "An air bag at every wheel. The wheels stay on.", _put.bind(true)], ["Take it off that car", "", _put.bind(false)],
			["Give me the remote", "", func() -> void: glovebox.get_node("ModMenu").call("spawn", { what = REMOTE })]]:
		var q := Button.new()
		q.text = b[0]
		q.tooltip_text = b[1]
		q.pressed.connect(b[2])
		row.add_child(q)
	var l := Label.new()
	l.text = "Hold the remote: scroll picks the wheels, left mouse button up, right mouse button down. It works on the car you sit in, or the one you look at."
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	all.add_child(l)
	return all

func _put(on: bool) -> void:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var n: Node = (tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	var l := n.get_node_or_null(^"AirLift") if n else null
	var say := "Look at a car first."
	if l:
		say = "That car already has it." if on and l.has_all() else ("The air lift is on. Use the remote." if on else "The air lift is off.")
		l.put(on)
	get_node(^"/root/Core").call("toast", say)
