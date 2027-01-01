extends Node
# Puts the old plane in the spawn list.

const DIR := "res://glovebox/mods/plane/"
const SCENE := DIR + "plane.tscn"
const Model := preload("model.gd")
const Propeller := preload("propeller.gd")

var glovebox: Node
var _scene: PackedScene      # keeps it known to the game under that name

func _ready() -> void:
	Model.start()
	# Other mods change what a car is while they load, so this waits for them.
	_make.call_deferred()
	glovebox.add_item("Old plane", SCENE, "Sit on the left. Hold Space for more throttle, Ctrl for less and to brake on the ground. W nose down, S nose up, A and D roll, the left and right arrows are the rudder. It wants about 100 km/h to take off.", "Vehicles")
	glovebox.add_slider("plane_quick", "Old plane: how fast it answers", "In percent. Lower is calmer and heavier, higher rolls and turns quicker.", 50.0, 200.0, 10.0, 100.0, func(v: float) -> void: (load(DIR + "flight.gd") as GDScript).set("quick", v / 100.0))
	glovebox.items[-1]["found"] = { chance = 0.0 }           # nowhere but at the airfields, it needs the room
	if FileAccess.file_exists(DIR + "plane.png"):
		glovebox.items[-1]["picture"] = DIR + "plane.png"

	glovebox.add_item("Propeller", func() -> Dictionary: return { scene = Propeller.PART, data = Propeller.data() }, "For the old plane. Take the broken one off, hold this one in front of the nose and press F. The window hammer straightens a bent one.", "Vehicle parts")
	glovebox.items[-1]["found"] = { chance = 0.3 }
	if FileAccess.file_exists(DIR + "propeller.png"):
		glovebox.items[-1]["picture"] = DIR + "propeller.png"

# A blow with the window hammer. Whoever hits it tells everybody, and the one the plane belongs to writes it down.
func mend_prop(on: Node3D, state: int) -> void:
	var scene := get_tree().current_scene
	var net := get_node_or_null(^"/root/Net")
	if scene and net and bool(net.call("is_online")):
		_mended.rpc(str(scene.get_path_to(on)), state)
	_mend(on, state)

@rpc("any_peer", "call_remote", "reliable")
func _mended(path: String, state: int) -> void:
	var n := get_tree().current_scene.get_node_or_null(NodePath(path)) if get_tree().current_scene else null
	if n is Node3D and state >= 0 and state <= 1:
		_mend(n as Node3D, state)

func _mend(n: Node3D, state: int) -> void:
	if str(n.get("part_type")) != Propeller.TYPE:
		return
	if n is VehicleMount:
		if (n as VehicleMount).mounted and (n as VehicleMount).vehicle.get("_remote") != true:
			(n as VehicleMount).vehicle.call("set_prop", state)
	elif n is VehiclePart:
		var d: Dictionary = n.get("data")
		d["source"] = Propeller.source(state)
		d["title"] = Propeller.TITLES[state]
		n.call("_build")
		if n.has_method("_keep_spawn_data"):
			n.call("_keep_spawn_data")

func _make() -> void:
	var c := RigidBody3D.new()
	c.name = "OldPlane"
	c.set_script(load(DIR + "plane.gd"))
	_scene = PackedScene.new()
	_scene.pack(c)
	c.free()
	_scene.take_over_path(SCENE)
