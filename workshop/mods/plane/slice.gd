extends "res://glovebox/mods/heli/slice.gd"
# Whoever walks into the propeller.

const NOSE := Vector3(0, 1.24, -2.62)
const LONG := 0.98

func _init() -> void:
	why = "a propeller"

# How high on a body of this height it goes through it, or -1.
func _through(feet: Vector3, tall: float, more := 0.0) -> float:
	if feet.distance_squared_to(heli.global_position) > 60.0:
		return -1.0
	var to := heli.global_transform.orthonormalized().affine_inverse()
	var n := maxi(int(tall / 0.12), 1)
	var best := -1.0
	for i in n + 1:
		var h := 0.08 + (tall - 0.08) * i / n
		var at := to * (feet + Vector3.UP * h) - NOSE
		if absf(at.z) < 0.24 + more and Vector2(at.x, at.y).length() < LONG + 0.08 + more and (best < 0.0 or absf(h - tall * 0.58) < absf(best - tall * 0.58)):
			best = h
	return best

func _fling(at: Vector3) -> Vector3:
	var side := signf(heli.to_local(at).x)
	var b := heli.global_basis.orthonormalized()
	var own: Vector3 = heli.get("linear_velocity")
	return b.x * 3.0 * (side if side != 0.0 else 1.0) - b.z * 2.0 + own.limit_length(12.0) * 0.6
