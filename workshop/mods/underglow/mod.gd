extends Node
# Underglow and rock lights for every car, and the remote that works them.

const Kit := preload("kit.gd")
const DIR := "res://glovebox/mods/underglow/"
const REMOTE := DIR + "glow.tscn"

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	var r := RigidBody3D.new()
	r.name = "GlowRemote"
	r.set_script(load(DIR + "remote.gd"))
	for k in r.get_children():
		r.remove_child(k)
		k.free()
	_scene = PackedScene.new()
	_scene.pack(r)
	r.free()
	_scene.take_over_path(REMOTE)
	glovebox.add_panel(_panel, "Underglow")
	glovebox.add_item("Underglow remote", REMOTE, "Underglow and rock lights. Hold it and look at a car: the left mouse button puts them on and switches them, scroll picks the color, the right one the effect.", "Vehicle parts", "Underglow")
	glovebox.items[-1]["picture"] = DIR + "glow.png"
	glovebox.items[-1]["found"] = { big = false }

func car_added(car: Node) -> void:
	var k := Kit.new()
	k.name = "GloveboxGlow"
	car.add_child(k)

func _panel() -> Control:
	var all := VBoxContainer.new()
	all.name = "Underglow"
	all.add_theme_constant_override("separation", 14)
	var row := HFlowContainer.new()
	all.add_child(row)
	for b: Array in [["Put it on the car I'm looking at", _put.bind(true)], ["Take it off that car", _put.bind(false)], ["Give me the remote", func() -> void: glovebox.get_node("ModMenu").call("spawn", { what = REMOTE })]]:
		var q := Button.new()
		q.text = b[0]
		q.pressed.connect(b[1])
		row.add_child(q)
	var l := Label.new()
	l.text = "Hold the remote and look at a car, or sit in it. Left mouse button: on and off. Scroll: color. Right mouse button: steady, breathing, flashing or rainbow. Middle mouse button: underglow, rock lights or both. It needs the car's battery."
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	all.add_child(l)
	return all

func _put(on: bool) -> void:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var n: Node = (tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	var k: Node = n.get_node_or_null(^"GloveboxGlow") if n else null
	if k:
		k.fit(on)
	get_node(^"/root/Core").call("toast", "Look at a car first." if k == null else "The lights are on. Use the remote for the color." if on else "The lights are off that car.")
