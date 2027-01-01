extends Node
# Puts the trailers and what goes on them in the spawn list.

const Model := preload("model.gd")
const Kit := preload("kit.gd")
const DIR := "res://glovebox/mods/trailers/"
const PART := "res://addons/tld_items/car01_part.tscn"
const MARK := 7800000
const SIDES := ["Nothing", "Boards", "Rack", "Box", "Canvas top"]
const NOSES := ["Nothing", "Tool box", "Spare wheel", "Can rack"]

var glovebox: Node
var _scenes: Array = []      # keeps them known to the game under these names
var _sides := 1
var _nose := 0
var _want: Array = []        # when one was ordered, and what's on it

func _ready() -> void:
	if not ResourceLoader.exists("res://assets/items/cars/full/utan_futo_full/utan_futo_full.tscn"):
		return
	Model.start()
	_sides = clampi(int(glovebox.kept("trailer_sides", 1)), 0, SIDES.size() - 1)
	_nose = clampi(int(glovebox.kept("trailer_nose", 0)), 0, NOSES.size() - 1)
	glovebox.add_panel(_panel, "Trailers")
	get_tree().node_added.connect(_added)
	for t: Array in [["small", "SmallTrailer", "Small trailer", "With a ramp at the back. Good for motorbikes, the Peel and whatever you find. The settings icon says what's on it."],
			["long", "CarTrailer", "Car trailer", "Four wheels and a long ramp: drive a car onto it, turn off the engine and it stays there. The settings icon says what's on it."],
			["camper", "CamperTrailer", "Camper trailer", "A small camper to pull behind your car, with two beds, a table and a kitchen."]]:
		var c := RigidBody3D.new()
		c.name = t[1]
		c.set_script(load(DIR + t[0] + ".gd"))
		var s := PackedScene.new()
		s.pack(c)
		c.free()
		s.take_over_path(DIR + t[0] + ".tscn")
		_scenes.append(s)
		if t[0] == "camper":
			glovebox.add_item(t[2], DIR + "camper.tscn", t[3], "Vehicles")
			glovebox.items[-1]["found"] = { garage = false }   # too tall
		else:
			glovebox.add_item(t[2], _order.bind(DIR + t[0] + ".tscn"), t[3], "Vehicles", "Trailers")
		glovebox.items[-1]["picture"] = DIR + t[0] + ".png"
	for k: Array in [["Boards", "Low wooden sides."], ["Stakes", "High wooden sides with gaps."], ["Box", "Closed all round, with a roller door at the back."], ["Tarp", "A canvas over hoops, open at the back."],
			["Tools", "Opens, and what you put in stays in."], ["Spare", "Any wheel of the game hangs on it: hold one, look at the holder and press F."], ["Cans", "Room for three fuel cans. Put real ones in, they ride along."]]:
		glovebox.add_item(Kit.KINDS[k[0]][1], func() -> Dictionary: return { scene = PART, data = Kit.data(k[0]) }, k[1] + " Fits the small trailer and the car trailer: hold it, look at the trailer and press F.", "Vehicle parts")
		glovebox.items[-1]["picture"] = DIR + "kit-%s.png" % str(k[0]).to_lower()
		glovebox.items[-1]["found"] = { chance = 0.2 }

func _order(scene: String) -> Dictionary:
	_want = [Time.get_ticks_msec(), MARK + _sides + _nose * 10]
	return { scene = scene, data = { paint = _want[1] } }

# A new one gets its number before it's built. Playing alone the menu doesn't hand ours over, so it's done here.
func _added(n: Node) -> void:
	if _want.is_empty() or not n is RigidBody3D or not n.scene_file_path.begins_with(DIR) or int(n.get("paint_seed")) >= 0:
		return
	var net := get_node_or_null(^"/root/Net")
	if (net == null or not bool(net.call("is_online"))) and Time.get_ticks_msec() - int(_want[0]) < 500:
		n.set("paint_seed", _want[1])
	_want = []

func _panel() -> Control:
	var row := HFlowContainer.new()
	row.name = "TrailerParts"
	for e: Array in [["Sides", SIDES, _sides, "trailer_sides"], ["Front", NOSES, _nose, "trailer_nose"]]:
		var l := Label.new()
		l.text = e[0]
		row.add_child(l)
		var o := OptionButton.new()
		for n: String in e[1]:
			o.add_item(n)
		o.selected = e[2]
		o.item_selected.connect(func(i: int) -> void:
			if e[3] == "trailer_sides":
				_sides = i
			else:
				_nose = i
			glovebox.keep(e[3], i))
		row.add_child(o)
	return row
