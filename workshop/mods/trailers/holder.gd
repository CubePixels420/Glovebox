extends "res://addons/alapok_vehicle/vehicle_wheel.gd"
# Where a spare wheel hangs on a trailer. Any wheel of the game goes on and comes off again, with its tyre, its cap and
# its dirt. It never touches the road, so the trailer doesn't count it as one of its wheels.

# on: the part it sits on, if that can come off. back: it hangs on the back instead of the front.
static func put_on(car: Node, on: Node, at: Vector3, back := false) -> VehicleWheel:
	var m: VehicleWheel = new()
	m.name = "TrailerSpare"
	m.part_type = "wheel"
	m.title = "Spare wheel"
	m.part_mass = 18.0
	m.driven = false
	m.vehicle = car
	m.transform = Transform3D(Basis(Vector3.UP, PI * (-0.5 if back else 0.5)), at)
	m.base = m.transform
	if on:
		m.set_meta(&"sits_on", str(on.name))
	# It starts as one of the trailer's own.
	var like := car.get_node_or_null(^"Wheel0/Model")
	if like:
		var h := Node3D.new()
		h.name = "Model"
		for g in like.get_children():
			h.add_child(g.duplicate())
		m.add_child(h)
		var w := like.get_parent()
		m.radius = w.radius
	car.add_child(m)
	m.set_mounted(false)
	return m

func there() -> bool:
	if not has_meta(&"sits_on"):
		return true
	var n := vehicle.get_node_or_null(^"TrailerNose") if vehicle else null
	return n != null and n.mounted and str(n.call("kind")) == "Spare"

func fits(type: String, is_engine := false) -> bool:
	return there() and super(type, is_engine)
