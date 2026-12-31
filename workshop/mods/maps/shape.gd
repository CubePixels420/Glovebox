extends RefCounted
# The ground of one map, for the game's own terrain. It's asked from threads, so it only reads.

var cx := 0.0
var cz := 0.0
var base := 0.0
var place: RefCounted
var edge := 80.0

func _init(at: Vector3, p: RefCounted, e: float) -> void:
	cx = at.x
	cz = at.z
	base = at.y
	place = p
	edge = e

func ground(x: float, z: float, h: float) -> float:
	x -= cx
	z -= cz
	var half: Vector2 = place.half
	var d := Vector2(maxf(absf(x) - half.x, 0.0), maxf(absf(z) - half.y, 0.0)).length()
	if d >= edge:
		return h
	var y: float = base + float(place.height(x, z))
	return y if d <= 0.0 else lerpf(y, h, smoothstep(0.0, edge, d))

func keeps_off(x: float, z: float) -> bool:
	return absf(x - cx) < place.half.x + 20.0 and absf(z - cz) < place.half.y + 20.0
