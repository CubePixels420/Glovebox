extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# Where a minigun sits on a helicopter. To the game the gun is a part like any other: it comes off, somebody carries it away, it lies in a
# car, it's saved and everybody sees it. What moves the gun while it's on here is in gun.gd, what somebody does with it in his hands in hand.gd.

const TYPE := "glovebox_minigun"
const SELF := "res://glovebox/mods/heli-army/gun_mount.gd"
const SOURCE := "maker:" + SELF + "|make_gun:minigun"
const PART := "res://addons/tld_items/car01_part.tscn"
const TITLE := "Minigun"
const KILOS := 38.0
const SIZE := Vector3(0.32, 0.36, 1.12)
const MIDDLE := Vector3(0, 0.03, -0.20)
const LOAD := "gun"          # the rounds in it, in what the game keeps with a part

var gun: Node3D              # the gun.gd that works it

static func data(rounds: int) -> Dictionary:
	return { type = TYPE, title = TITLE, mass = KILOS, source = SOURCE, keep_boxes = true, boxes = [[SIZE, Transform3D(Basis(), MIDDLE)]], engine_load = { LOAD: rounds } }

static func rounds_of(d: Variant, otherwise: int) -> int:
	var n: Variant = (d as Dictionary).get(LOAD, otherwise) if d is Dictionary else otherwise
	return int(n) if n is int or n is float else otherwise

static func put_on(ship: Node3D, gun_: Node3D, where: Transform3D, full: bool) -> VehicleMount:
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = str(gun_.name) + "Mount"
	m.part_type = TYPE
	m.title = TITLE
	m.part_mass = KILOS
	m.vehicle = ship
	m.transform = where
	m.set("gun", gun_)
	m.set_meta(&"out_to_you", true)
	m.add_box(SIZE, MIDDLE, false)
	ship.add_child(m)
	(ship.get("mounts") as Array).append(m)
	m.set_mounted(full)
	if full:
		m.set_look(SOURCE)
	return m

# The gun itself, or null while there's none.
func look() -> Node3D:
	return _look.find_child("Gun", true, false) as Node3D if mounted and is_instance_valid(_look) else null

# Nobody takes it away from under his own hands.
func _busy() -> bool:
	return is_instance_valid(gun) and bool(gun.call("manned"))

func ray_hit(from: Vector3, dir: Vector3) -> float:
	return INF if _busy() else super(from, dir)

func ray_mesh(from: Vector3, dir: Vector3) -> float:
	return INF if _busy() else super(from, dir)

# The game calls this for the one on the mount as well as for the loose one. Only the loose one can be fired from the hands.
static func make_gun(into: Node3D, _what: String) -> void:
	var g := (load("res://glovebox/mods/heli-army/fire.gd") as GDScript).call("piece", "Yaw/Pitch") as Node3D
	g.name = "Gun"
	g.transform = Transform3D()
	into.add_child(g)
	var on: Node = into
	while on and not on is VehicleMount and not on is RigidBody3D:
		on = on.get_parent()
	if on is VehiclePart:
		var h: Node3D = (load("res://glovebox/mods/heli-army/hand.gd") as GDScript).new()
		h.name = "Hand"
		h.set("part", on)
		g.add_child(h)

# A short line of text at the bottom of the screen.
static func line(on: Node) -> CanvasLayer:
	var l := CanvasLayer.new()
	l.layer = 5
	l.visible = false
	on.add_child(l)
	var t := Label.new()
	t.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	t.grow_horizontal = Control.GROW_DIRECTION_BOTH
	t.grow_vertical = Control.GROW_DIRECTION_BEGIN
	t.offset_bottom = -62.0
	t.offset_top = -62.0
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	t.add_theme_constant_override("outline_size", 5)
	t.add_theme_font_size_override("font_size", 17)
	l.add_child(t)
	return l
