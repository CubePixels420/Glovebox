extends RefCounted
# The pieces of the first helicopter's cockpit that are in this one too, and how far each of them is moved.

static func borrowed() -> Dictionary:
	var pilot := Transform3D(Basis(), Vector3(-0.13, 0.14, -0.83))
	var mate := Transform3D(Basis(), Vector3(0.13, 0.14, -0.83))
	var mid := Transform3D(Basis(), Vector3(0, 0.14, -0.83))
	var over := Transform3D(Basis(), Vector3(0, 0, -0.72))
	var out := {}
	for n: String in ["Seat_1", "Cyclic_L", "Collective_L", "Pedal_L1", "Pedal_L2"]:
		out[n] = pilot
	for n: String in ["Seat_2", "Cyclic_R", "Pedal_R1", "Pedal_R2"]:
		out[n] = mate
	for n: String in ["Overhead", "Lever_Brake", "Switch_Cabin", "Switch_Search", "Switch_Gyro"]:
		out[n] = over
	for n: String in ["Dash", "DashTrim", "Gauges", "Needle_1", "Needle_2", "Needle_3", "Needle_4", "Needle_5", "Needle_6", "Lamp_Warn", "RadioPlace"]:
		out[n] = mid
	return out
