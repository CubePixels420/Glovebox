extends "res://addons/tld_items/tld_drivetrain.gd"
# The game's own clutch and engine, with the numbers of the ECU in between. Everything that isn't set stays what it was.

const STANDS := 2.0      # m/s, slower than this is standing at the line
const CUT := 4           # how many steps the hard limiter takes the spark away

var ecu: Node
var cut_until := 0
var waits := false       # at the line, holding the launch revs

# The first thing the game asks for after it has written down what the engine is like.
func _slope(car: Vehicle) -> float:
	if not _spec.has("ecu"):
		_spec["ecu"] = true
		var t: Dictionary = ecu.tune
		if float(t.idle) > 0.0:
			_spec.idle = float(t.idle) * RAD
			_spec.stalls = minf(float(_spec.stalls), float(_spec.idle) * 0.7)
		if float(t.limit) > 0.0:
			_spec.top = float(t.limit) * RAD
		_spec.brake = float(_spec.brake) * float(t.brake)
		waits = float(t.launch) > 0.0 and absf(_u) < STANDS and bool(car.get("engine_on")) \
				and (car.pedals_apart and car.gas_pedal > 0.5 and float(car.get("shift").clutch) > 0.5 or not car.pedals_apart and car.rev_input > COCKS)
		if waits:
			_spec.top = minf(float(_spec.top), float(t.launch) * RAD)
	return super(car)

func _limiter(w: float) -> float:
	if not bool(ecu.tune.hard) and not waits:
		return super(w)
	var now := Engine.get_physics_frames()
	if w >= float(_spec.top) * 0.985 and now >= cut_until:
		cut_until = now + CUT
		ecu.cut()
	return 0.0 if now < cut_until else 1.0

func _revved(by: float) -> float:
	return float(_spec.top) * 1.02 if waits else super(by)

func _fades(car: Vehicle, f: float) -> float:
	f = super(car, f) * float(ecu.tune.power)
	var most := float(ecu.tune.speed) / 3.6
	return f if most <= 0.0 else f * clampf((most + 0.3 - absf(_u)) / 0.6, 0.0, 1.0)
