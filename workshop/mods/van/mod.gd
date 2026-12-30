extends Node
# The minivan with a wall behind the front seats that has no window. It's the game's own van with the game's own solid
# partition, which the game never uses. Which vans have it is written in their paint number, so it's saved, and shared with
# the other players, like the paint is. People without Glovebox see the ordinary van.

const SCENE := "res://addons/tld_items/cars/car09full.tscn"
const WALL := "res://assets/shared/meshes/car09_meshes/separator_teli.res"
const MARK := 7700000        # ordinary paint numbers are below 100000
const SOME := 4              # one in so many of the vans you find has it

var glovebox: Node
var _want := -10000          # when one was asked for

func _ready() -> void:
	if not ResourceLoader.exists(SCENE) or not ResourceLoader.exists(WALL):
		return
	glovebox.add_item("Minivan, solid partition", _make, "The minivan with a wall behind the front seats that has no window. The wall comes off like any other part.", "Vehicles")
	var pic := "res://glovebox/mods/van/van.png"
	if FileAccess.file_exists(pic):
		glovebox.items[-1]["picture"] = pic
	get_tree().node_added.connect(_added)

func _make() -> Dictionary:
	_want = Time.get_ticks_msec()
	return { scene = SCENE, data = { paint = MARK + randi() % 100000 } }

static func is_van(n: Node) -> bool:
	return str(n.get("kind")) in ["car09full", "car09full_slide"]

# A brand new van gets its number before it's built. Offline the menu doesn't hand ours over, so it's done here.
func _added(n: Node) -> void:
	if not n is RigidBody3D or not is_van(n) or int(n.get("paint_seed")) >= 0 or n.scene_file_path == "":
		return
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		return               # there the game sends the number along
	if Time.get_ticks_msec() - _want < 500:
		_want = -10000
		n.set("paint_seed", MARK + randi() % 100000)
	elif randi() % SOME == 0:
		n.set("paint_seed", MARK + randi() % 100000)

func car_added(car: Node) -> void:
	if not is_van(car):
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(car) and car.is_inside_tree() and int(car.get("paint_seed")) >= MARK:
		wall(car)

# The solid sheet takes the place of the one with the hole, in the same paint, and the glass and its rubber go.
static func wall(car: Node) -> void:
	var m := car.find_child("Part_SeparatorSlot", true, false)
	if m == null or m.has_meta(&"glovebox_wall"):
		return
	m.set_meta(&"glovebox_wall", true)
	for c in m.get_children():
		var mi := c as MeshInstance3D
		if mi == null:
			continue
		var n := str(mi.name)
		if n.contains("glas") or n.contains("rubber"):
			m.remove_child(mi)
			mi.queue_free()
		elif n.begins_with("separator"):
			var paint := mi.get_active_material(0)
			mi.mesh = load(WALL)
			mi.set_surface_override_material(0, paint)
	# The game's partition can be walked through; it only has a box to aim at. This one is solid while it's on.
	var boxes: Array = m.call("boxes")
	if not boxes.is_empty():
		var size: Vector3 = boxes[0][0]
		size[size.min_axis_index()] = 0.06
		m.call("add_box", size, (boxes[0][1] as Transform3D).origin)
		m.call("update_shapes")
