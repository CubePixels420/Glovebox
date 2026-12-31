extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# The place for the robot in the driver seat. The game treats the robot like any other car part: it snaps in, comes out again,
# is saved, and every player sees it.

const TYPE := "glovebox_driver_bot"
const SELF := "res://glovebox/mods/driver-bot/seat.gd"
const Pilot := preload("pilot.gd")
const MODEL := "bot.glb"

static var _model: Node3D
static var _tried := false

var pilot: Node3D

static func data() -> Dictionary:
	return { type = TYPE, title = "Driver bot", mass = 22.0, source = "maker:%s|make_bot:1" % SELF, boxes = [[Vector3(0.48, 0.86, 0.34), Transform3D(Basis(), Vector3(0, 0.44, 0.0))], [Vector3(0.3, 0.46, 0.68), Transform3D(Basis(), Vector3(0, -0.04, -0.33))]] }

static func fit(car: Node, mod: Node) -> void:
	if car.has_node(^"GloveboxBotSeat"):
		return
	var seat: Node3D = car.get("seats")[0]
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = "GloveboxBotSeat"
	m.part_type = TYPE
	m.title = "Driver bot"
	m.part_mass = 22.0
	m.vehicle = car
	m.set_meta(&"from_inside", true)
	var sit := car.get_node_or_null(^"SitPoint0") as Node3D
	m.position = sit.position if sit else seat.position + Vector3(0, -0.66, -0.05)
	m.add_box(Vector3(0.42, 0.75, 0.35), Vector3(0, 0.38, 0.02), false)
	car.add_child(m)
	(car.get("mounts") as Array).append(m)
	m.set_mounted(false)
	var p := Pilot.new()
	p.name = "GloveboxPilot"
	p.car = car
	p.place = m
	p.mod = mod
	m.set("pilot", p)
	car.add_child(p)
	# Somebody who joined later got the car's parts before this place was there, so he takes them once more.
	var net := car.get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")) and not bool(net.call("is_server")) and "_mount_version" in car:
		car.set("_mount_version", -1)

# Only into an empty seat.
func fits(type: String, _is_engine := false) -> bool:
	if type != TYPE:
		return false
	var who: Array = vehicle.get("occupants")
	return who.is_empty() or not is_instance_valid(who[0]) or who[0] == pilot

static func make_bot(into: Node3D, _what: String) -> void:
	var m := _own_model()
	if m:
		into.add_child(m.duplicate())
		return
	# Without the model: a plain box figure.
	for b: Array in [[Vector3(0.34, 0.42, 0.24), Vector3(0, 0.3, 0.05)], [Vector3(0.26, 0.22, 0.24), Vector3(0, 0.66, 0.0)]]:
		var x := MeshInstance3D.new()
		x.mesh = BoxMesh.new()
		(x.mesh as BoxMesh).size = b[0]
		x.position = b[1]
		into.add_child(x)

static func _own_model() -> Node3D:
	if _tried:
		return _model
	_tried = true
	var path := SELF.get_base_dir().path_join(MODEL)
	if not FileAccess.file_exists(path):
		return null
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(path), "", st) != OK:
		return null
	_model = doc.generate_scene(st) as Node3D
	return _model
