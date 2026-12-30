extends Node
# Saves a car with everything on it, and brings it back later, in any world. What's kept is exactly what the game itself
# writes into a save for that car: parts, paint, dirt, dents, fuel, and whatever other mods put on it.

const PAGE := "Saved cars"
const HOME := "res://glovebox/mods/garage/cars/"   # updates only replace scripts, so these stay
const ASK := "glovebox_car"
const MOST := 200
const LATE := 3.0            # seconds in which parts of a new car may still turn up

var glovebox: Node
var _name := ""

func _ready() -> void:
	glovebox.add_panel(_panel, PAGE)
	_better_undo.call_deferred()
	var net := get_node_or_null(^"/root/Net")
	if net:
		net.connect(&"big_message", _message)

# The game's own tools keep doing what they do, except that they remember more of what they delete.
var _tools: Node

func _better_undo() -> void:
	var menu := get_node_or_null(^"/root/Menu")
	var tools: Node = menu.get("dev_tools") if menu else null
	if tools == null or (tools.get_script() as Script).resource_path != "res://addons/alapok_menu/dev_tools.gd":
		return
	var better := load((get_script() as Script).resource_path.get_base_dir().path_join("undo.gd")) as GDScript
	if better == null or not better.can_instantiate():
		glovebox.say("The game's undo has changed, so it stays as it is.")
		return
	var was := {}
	for p: Dictionary in tools.get_property_list():
		if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			was[p.name] = tools.get(p.name)
	tools.set_script(better)
	for n: String in was:
		tools.set(n, was[n])
	tools.set("garage", self)
	_tools = tools

func car_added(car: Node) -> void:
	if car is RigidBody3D:
		car.tree_exiting.connect(func() -> void:
			if is_instance_valid(_tools) and is_instance_valid(car):
				_tools.call("going", car))

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	var n := _net()
	return n != null and bool(n.call("is_online"))

func _host() -> bool:
	return not _online() or bool(_net().call("is_server"))

func _toast(t: String) -> void:
	get_node(^"/root/Core").call("toast", t)

# ---------- saving ----------

# The car you sit in, or else the one you look at.
func _car() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			var s: Variant = p.get("seat")
			while is_instance_valid(s) and s is Node and not (s as Node).is_in_group(&"vehicle"):
				s = (s as Node).get_parent()
			if is_instance_valid(s) and s is Node3D:
				return s as Node3D
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var n: Node = (tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	return n as Node3D

static func take(car: Node3D) -> Dictionary:
	var parts := {}
	for n: Node in [car] + car.find_children("*", "", true, false):
		if not n.is_in_group(&"saveable") or not n.has_method("save_data") or not n.has_method("load_data"):
			continue
		var at := str(car.get_path_to(n))
		if at.contains("@"):
			continue             # a name the game made up, it's another one next time
		var d: Variant = n.call("save_data")
		if d is Dictionary and not (d as Dictionary).is_empty():
			parts[at] = (d as Dictionary).duplicate(true)
	var built: Dictionary = car.call("built_with") if car.has_method("built_with") else {}
	return { v = 1, scene = car.scene_file_path, kind = str(car.get("kind")), built = built, parts = parts }

func _file(n: String) -> String:
	return HOME + n.validate_filename().left(60).strip_edges() + ".car"

func save(n: String) -> void:
	var car := _car()
	if car == null:
		_toast("Look at a car or sit in it first.")
		return
	if car.scene_file_path == "":
		_toast("That one can't be saved.")
		return
	n = n.validate_filename().left(60).strip_edges()
	if n == "":
		var i := 1
		while FileAccess.file_exists(_file("My car %d" % i)):
			i += 1
		n = "My car %d" % i
	var had := FileAccess.file_exists(_file(n))
	if not had and names().size() >= MOST:
		_toast("You have %d saved cars, that's the most. Delete one first." % MOST)
		return
	DirAccess.make_dir_recursive_absolute(HOME)
	var f := FileAccess.open_compressed(_file(n), FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		_toast("Couldn't write the file.")
		return
	f.store_var(take(car))
	f.close()
	_toast(("%s is saved again." if had else "%s is saved.") % n)

func names() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(HOME) if DirAccess.dir_exists_absolute(HOME) else PackedStringArray():
		if f.ends_with(".car"):
			out.append(f.trim_suffix(".car"))
	out.sort()
	return out

func read(n: String) -> Dictionary:
	var f := FileAccess.open_compressed(_file(n), FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var d: Variant = f.get_var() if f else null
	return d if d is Dictionary and good(d) else {}

static func good(d: Dictionary) -> bool:
	var s := str(d.get("scene", ""))
	return d.get("parts") is Dictionary and d.get("built") is Dictionary and s.ends_with(".tscn") and not s.contains("..") and (s.begins_with("res://addons/tld_items/car") or s.begins_with("res://glovebox/mods/"))

# ---------- bringing one back ----------

func bring(n: String) -> void:
	var d := read(n)
	if d.is_empty():
		_toast("That file can't be read.")
		return
	if not ResourceLoader.exists(d.scene):
		_toast("You don't have the mod this car is from.")
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var ahead := -cam.global_basis.z
	ahead.y = 0.0
	ahead = ahead.normalized() if ahead.length() > 0.01 else Vector3.FORWARD
	var at := cam.global_position + ahead * 7.0
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 6.0, at + Vector3.DOWN * 20.0, Layers.WORLD))
	if not hit.is_empty():
		at = hit.position
	var turn := Basis.looking_at(ahead.cross(Vector3.UP), Vector3.UP).get_rotation_quaternion()
	if _host():
		put(d, Transform3D(Basis(turn), at + Vector3.UP * 0.9))
	else:
		_net().call("send_big", 1, ASK, [d, FloatingOrigin.to_world_of(cam, at + Vector3.UP * 0.9), turn])

func _message(sender: int, kind: String, value: Variant) -> void:
	if kind == "glovebox_undo":
		if is_instance_valid(_tools):
			_tools.call("heard", sender, value)
		return
	if kind != ASK or not _host() or not value is Array or value.size() != 3 or not value[0] is Dictionary or not value[1] is Vector3 or not value[2] is Quaternion:
		return
	var rights := glovebox.get_node_or_null("Rights")
	if rights == null or not bool(rights.call("lets", sender, "spawn")) or not good(value[0]) or not (value[1] as Vector3).is_finite() or not (value[2] as Quaternion).is_normalized() or not ResourceLoader.exists(value[0].scene):
		return
	var sc := get_tree().current_scene as Node3D
	if sc:
		put(value[0], Transform3D(Basis(value[2]), FloatingOrigin.to_local_of(sc, value[1])))

func put(d: Dictionary, xf: Transform3D) -> Node3D:
	var scene := load(d.scene) as PackedScene
	if scene == null:
		return null
	var car: Node3D
	if _online():
		car = _net().call("spawn", d.scene, xf, 1, (d.built as Dictionary).duplicate(true)) as Node3D
	else:
		car = scene.instantiate() as Node3D
		if car.has_method("load_before_ready"):
			car.call("load_before_ready", (d.built as Dictionary).duplicate(true))
		var home := get_tree().current_scene
		var base := str(car.name)
		var i := 2
		while home.has_node(NodePath(str(car.name))):
			car.name = "%s_%d" % [base, i]
			i += 1
		home.add_child(car)
		car.global_transform = xf
	if car:
		car.add_to_group(&"alapok_spawned")
		_dress(car, d, xf)
	return car

# Things from mods sit on a car a moment after it's there, so each gets its own back once it has turned up.
func _dress(car: Node3D, d: Dictionary, xf: Transform3D) -> void:
	var left: Dictionary = (d.parts as Dictionary).duplicate(true)
	var t := 0.0
	await get_tree().process_frame
	while t < LATE and not left.is_empty() and is_instance_valid(car) and car.is_inside_tree():
		for at: String in left.keys():
			var n := car if at == "." else car.get_node_or_null(NodePath(at))
			if n == null or not n.is_node_ready() or not n.has_method("load_data"):
				continue
			var x: Dictionary = left[at]
			left.erase(at)
			if n == car:
				x.position = FloatingOrigin.to_world_of(car, xf.origin)
				x.rotation = xf.basis.get_rotation_quaternion()
				x.velocity = Vector3.ZERO
				x.spin = Vector3.ZERO
				x.asleep = false
				x.engine_on = false
				x.ignition = false
				x.seats = []
				x.erase("on_hook")
			elif x.has("position") and x.has("rotation"):
				continue         # where something was in the old world
			n.call("load_data", x)
		await get_tree().create_timer(0.15).timeout
		t += 0.15

func remove(n: String) -> void:
	DirAccess.remove_absolute(_file(n))

# ---------- the page ----------

func _panel() -> Control:
	var all := VBoxContainer.new()
	all.name = "SavedCars"
	all.add_theme_constant_override("separation", 12)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	all.add_child(row)
	var edit := LineEdit.new()
	edit.placeholder_text = "Name"
	edit.max_length = 60
	edit.custom_minimum_size.x = 260
	row.add_child(edit)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	var b := Button.new()
	b.text = "Save this car"
	b.tooltip_text = "The one you sit in, or the one you look at. The same name again replaces the old one."
	b.pressed.connect(func() -> void:
		save(edit.text)
		edit.text = ""
		_fill(list))
	row.add_child(b)
	var l := Label.new()
	l.text = "Keeps the parts, engine, paint, dirt, dents, fuel and mods. Loose things in the car aren't saved."
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	all.add_child(l)
	all.add_child(list)
	_fill(list)
	return all

func _fill(list: Control) -> void:
	for c in list.get_children():
		c.queue_free()
	var all := names()
	if all.is_empty():
		var l := Label.new()
		l.text = "No saved cars yet."
		list.add_child(l)
	for n in all:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var l := Label.new()
		l.text = n
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		row.add_child(l)
		var s := Button.new()
		s.text = "Spawn"
		s.pressed.connect(bring.bind(n))
		row.add_child(s)
		var x := Button.new()
		x.text = "Delete"
		x.pressed.connect(func() -> void:
			if x.text == "Delete":
				x.text = "Sure?"
				return
			remove(n)
			_fill(list))
		row.add_child(x)
		list.add_child(row)
