extends Node
# Air bags for every car and trailer, and the remote that works them.

const Bag := preload("bag.gd")
const Lift := preload("lift.gd")
const DIR := "res://glovebox/mods/air-lift/"
const PART := "res://addons/tld_items/car01_part.tscn"
const REMOTE := DIR + "remote.tscn"

var glovebox: Node
var lean := { front = -5.0, back = -8.0 }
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
	lean.merge(glovebox.kept("camber", {}), true)
	glovebox.add_panel(_panel, "Air lift")
	glovebox.add_item("Air lift bag", func() -> Dictionary: return { scene = PART, data = Bag.data() }, "Take the wheel off, put this on the hub, then put the wheel back. One for every wheel.", "Vehicle parts", "Air lift")
	glovebox.items[-1]["picture"] = DIR + "bag.png"
	glovebox.items[-1]["found"] = { chance = 1.0, with = ["Air lift bag", "Air lift bag", "Air lift bag", "Air lift remote"] }
	glovebox.add_item("Air lift remote", REMOTE, "Hold it. Scroll picks the wheels, the left mouse button lifts and the right one lowers.", "Vehicle parts", "Air lift")
	glovebox.items[-1]["picture"] = DIR + "remote.png"
	glovebox.items[-1]["found"] = { chance = 0.0 }   # lies next to the bags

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
	l.text = "Hold the remote: scroll picks the wheels, left mouse button up, right mouse button down. It works on the car you sit in, or the one you look at. At 0, keep the right mouse button down for two seconds to slam it."
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	all.add_child(l)
	all.add_child(HSeparator.new())
	var c := Label.new()
	c.text = "Camber: how far the wheels lean. Below zero the tops lean in. It needs no air lift and is only for looks."
	c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	all.add_child(c)
	for e: Array in [["Front", "front"], ["Back", "back"]]:
		var line := HBoxContainer.new()
		all.add_child(line)
		var t := Label.new()
		t.custom_minimum_size.x = 170
		t.text = "%s: %d degrees" % [e[0], lean[e[1]]]
		line.add_child(t)
		var s := HSlider.new()
		s.min_value = -Lift.TILT
		s.max_value = Lift.TILT
		s.step = 1.0
		s.value = lean[e[1]]
		s.custom_minimum_size = Vector2(260, 30)
		s.value_changed.connect(func(v: float) -> void:
			lean[e[1]] = v
			glovebox.keep("camber", lean)
			t.text = "%s: %d degrees" % [e[0], v])
		line.add_child(s)
	var two := HFlowContainer.new()
	all.add_child(two)
	for b: Array in [["Lean the wheels of the car I'm looking at", true], ["Stand them up again", false]]:
		var q := Button.new()
		q.text = b[0]
		q.pressed.connect(func() -> void:
			var car := _looked_at()
			if car:
				car.lean(true, lean.front if b[1] else 0.0)
				car.lean(false, lean.back if b[1] else 0.0)
			get_node(^"/root/Core").call("toast", "Look at a car first." if car == null else "Done."))
		two.add_child(q)
	return all

func _looked_at() -> Node:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var n: Node = (tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	return n.get_node_or_null(^"AirLift") if n else null

func _put(on: bool) -> void:
	var l := _looked_at()
	var say := "Look at a car first."
	if l:
		say = "That car already has it." if on and l.has_all() else ("The air lift is on. Use the remote." if on else "The air lift is off.")
		l.put(on)
	get_node(^"/root/Core").call("toast", say)
