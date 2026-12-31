extends Node
# Saves a car with everything on it, and brings it back later, in any world. What's kept is exactly what the game itself
# writes into a save for that car: parts, paint, dirt, dents, fuel, and whatever other mods put on it.

const PAGE := "Saved cars"
const Shot := preload("shot.gd")
const ASK := "glovebox_car"
const MOST := 200
const THINGS := 150          # that many loose things come back with a car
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

# The car you look at, or else the one you sit in.
func _car() -> Node3D:
	var tools: Node = get_node(^"/root/Menu").get("dev_tools")
	var n: Node = (tools.call("aim", 60.0) as Dictionary).get("collider") if tools else null
	while n and not n.is_in_group(&"vehicle"):
		n = n.get("vehicle") if n.get("vehicle") is Node else n.get_parent()
	if n is Node3D:
		return n as Node3D
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") != true:
			var s: Variant = p.get("seat")
			while is_instance_valid(s) and s is Node and not (s as Node).is_in_group(&"vehicle"):
				s = (s as Node).get_parent()
			if is_instance_valid(s) and s is Node3D:
				return s as Node3D
	return null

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

# The game lets mods write files under res:// but not make folders there, so this is the folder's real place on the disk.
# Updates only replace the mod's own files, so the cars stay.
static func home() -> String:
	if ProjectSettings.get_setting("glovebox/packed", false):      # inside another mod loader it can't write next to itself
		return ProjectSettings.globalize_path("user://glovebox/cars") + "/"
	var d := OS.get_executable_path().get_base_dir().path_join("glovebox/mods/garage")
	if not DirAccess.dir_exists_absolute(d):
		d = ProjectSettings.globalize_path("res://glovebox/mods/garage")
	return d.path_join("cars") + "/"

func _file(n: String) -> String:
	return home() + n.validate_filename().left(60).strip_edges() + ".car"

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
	var d := {}
	var on: Array[RigidBody3D] = []
	if is_instance_valid(_tools) and car is RigidBody3D:
		var k: Dictionary = _tools.call("keep", car)
		d = k.car
		d.things = (k.things as Array).filter(func(r: Dictionary) -> bool: return not r.has("ride")).slice(0, THINGS)
		d.welds = k.welds
		d.path = k.path
		d.built = (k.get("data", {}) as Dictionary).merged(d.built, true)
		on = _tools.call("on_it", car)
	else:
		d = take(car)
	d.v = 2
	d.pic = await Shot.take(self, car, on.filter(func(b: RigidBody3D) -> bool: return not b.is_in_group(&"vehicle")))
	DirAccess.make_dir_recursive_absolute(home())
	var f := FileAccess.open_compressed(_file(n), FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		glovebox.say("Couldn't write %s: %s" % [_file(n), error_string(FileAccess.get_open_error())])
		_toast("Couldn't write the file.")
		return
	f.store_var(d)
	f.close()
	_toast(("%s is saved again." if had else "%s is saved.") % n)

func names() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(home()) if DirAccess.dir_exists_absolute(home()) else PackedStringArray():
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
	if d.has("things") and (not d.things is Array or not d.get("welds") is Dictionary or not d.get("path") is String or (d.things as Array).size() > THINGS):
		return false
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
		_bring_in(d, Transform3D(Basis(turn), at + Vector3.UP * 0.9))
	else:
		d.erase("pic")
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
		var d: Dictionary = value[0]
		if d.has("things"):
			d.things = (d.things as Array).filter(_harmless)
		_bring_in(d, Transform3D(Basis(value[2]), FloatingOrigin.to_local_of(sc, value[1])))

# What somebody else sends has to be a thing from the game or from a mod.
static func _harmless(r: Variant) -> bool:
	if not r is Dictionary or not r.get("rel") is Transform3D or not (r.rel as Transform3D).is_finite() or not r.get("path") is String or (r.rel as Transform3D).origin.length() > 30.0:
		return false
	if r.has("thing"):
		return r.thing is Dictionary and r.thing.get("id") is String and bool(load("res://addons/tld_items/tld_things.gd").call("_valid", r.thing))
	var s := str(r.get("scene", ""))
	return r.get("data") is Dictionary and r.get("parts") is Dictionary and r.get("metas") is Dictionary and r.get("name") is String and s.ends_with(".tscn") and not s.contains("..") and (s.begins_with("res://addons/tld_items/") or s.begins_with("res://assets/items/") or s.begins_with("res://glovebox/mods/"))

func _bring_in(d: Dictionary, xf: Transform3D) -> void:
	if d.has("things") and is_instance_valid(_tools):
		var sc := get_tree().current_scene
		_tools.call("_car_back", { car = d, name = "", path = d.path, pos = FloatingOrigin.to_world_of(sc, xf.origin), rot = xf.basis.get_rotation_quaternion(), things = d.things, welds = d.welds }, {}, true)
	else:
		put(d, xf)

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
		_let_down(car as RigidBody3D)
	return car

# The game holds a car that comes out of a file where it is until the world around it is loaded. In a world that never says it's done,
# that's for good, and the car hangs in the air. The same if it comes to rest on something of its own that's fixed in place.
func _let_down(car: RigidBody3D) -> void:
	if car == null:
		return
	var t := 0.0
	var still := 0.0
	while t < 14.0:
		await get_tree().create_timer(0.25).timeout
		t += 0.25
		if not is_instance_valid(car) or not car.is_inside_tree() or car.get("_remote") == true:
			return
		if t < 3.0 or car.has_meta(&"carried_by") or car.has_meta(&"parked_in"):
			continue
		var q := PhysicsRayQueryParameters3D.create(car.global_position + Vector3.UP * 0.5, car.global_position + Vector3.DOWN * 40.0, Layers.WORLD)
		if car.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			continue             # really no ground there yet
		if car.freeze and car.get("_load_frozen") == true:
			car.set("_load_hold", 0.0)
			car.set("_load_frozen", false)
			car.call("_find_cargo")
			car.freeze = false
			car.linear_velocity = Vector3.ZERO
			glovebox.say("%s was still waiting for the world to load, so it was let down." % car.name)
			continue
		var up: bool = not car.freeze and car.linear_velocity.length() < 0.3 and not (car.get("wheels") as Array).any(func(w: Node) -> bool: return w.get("mounted") == true and w.get("contact") == true)
		still = still + 0.25 if up else 0.0
		if still >= 0.75:
			still = 0.0
			var on := []
			car.contact_monitor = true
			car.max_contacts_reported = maxi(car.max_contacts_reported, 16)
			car.sleeping = false
			car.apply_central_impulse(Vector3.DOWN * car.mass * 0.05)
			await get_tree().physics_frame
			await get_tree().physics_frame
			for b: Node in car.get_colliding_bodies():
				if b is RigidBody3D and not b.is_in_group(&"vehicle") and not b in car.get_collision_exceptions():
					car.add_collision_exception_with(b)
					on.append(str(b.name))
			car.sleeping = false
			if not on.is_empty():
				glovebox.say("%s hung in the air on %s." % [car.name, on])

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
	b.tooltip_text = "The one you look at, or the one you sit in. The same name again replaces the old one."
	b.pressed.connect(func() -> void:
		b.disabled = true
		await save(edit.text)
		if is_instance_valid(b):
			b.disabled = false
			edit.text = ""
			_fill(list))
	row.add_child(b)
	var l := Label.new()
	l.text = "Look at a car and save it. It keeps the parts, engine, paint, dirt, dents, fuel and mods, and everything that lies in it or on it."
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	all.add_child(l)
	all.add_child(list)
	_fill(list)
	return all

func _fill(list: Control) -> void:
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	var all := names()
	if all.is_empty():
		var l := Label.new()
		l.text = "No saved cars yet."
		list.add_child(l)
	for n in all:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var d := read(n)
		var pic := TextureRect.new()
		pic.custom_minimum_size = Vector2(192, 120)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if d.get("pic") is PackedByteArray and not (d.pic as PackedByteArray).is_empty():
			var im := Image.new()
			if im.load_png_from_buffer(d.pic) == OK:
				pic.texture = ImageTexture.create_from_image(im)
		row.add_child(pic)
		var l := Label.new()
		l.text = n
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		row.add_child(l)
		var s := Button.new()
		s.text = "Spawn"
		s.pressed.connect(bring.bind(n))
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(s)
		var x := Button.new()
		x.text = "Delete"
		x.pressed.connect(func() -> void:
			if x.text == "Delete":
				x.text = "Sure?"
				return
			remove(n)
			_fill(list))
		x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(x)
		list.add_child(row)
