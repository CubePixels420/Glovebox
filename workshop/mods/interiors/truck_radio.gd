extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# A place for a radio on the dashboard of the little cargo truck (the Targonca), which has none. Any radio out of another car fits.

const TRUCK := "/targonca_full.tscn"
const TYPE := "tld_radio01"
const LOOKS := "res://assets/items/pickupable/parts/radio01/radio01.tscn"

static func fit(car: Node3D) -> void:
	var works: Variant = car.get("works")
	if not car.scene_file_path.ends_with(TRUCK) or not works is Object or not works.has_method("add_radio") or car.has_node(^"GloveboxTruckRadio"):
		return
	for m: Node in car.get("mounts"):
		if str(m.get("part_type")).contains("radio"):
			return               # the game has made one itself
	var m: VehicleMount = (load("res://glovebox/mods/interiors/truck_radio.gd") as GDScript).new()
	m.name = "GloveboxTruckRadio"
	m.part_type = TYPE
	m.title = "Radio"
	m.part_mass = 2.0
	m.vehicle = car
	m.transform = Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3(0.14, 0.875, -1.50))
	m.add_box(Vector3(0.19, 0.07, 0.14), Vector3.ZERO, false)
	# A radio that didn't come out of another car brings no looks of its own: then it's the one that belongs here that shows.
	if ResourceLoader.exists(LOOKS):
		(load("res://addons/tld_items/car01_parts.gd") as GDScript).call("add_models", m, [[LOOKS, Transform3D()]])
	car.add_child(m)
	(car.get("mounts") as Array).append(m)
	m.set_mounted(false)
	works.call("add_radio")
