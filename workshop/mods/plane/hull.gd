extends RefCounted
# The outside of the fuselage as something to bump into. It follows the sheet metal, so nothing sinks into the corners or the tail.

# Along the plane: where, belly, top, half as wide as it is, height of the widest place, how square
const R := [[-2.52, 1.04, 1.44, 0.34, 1.24, 2.4], [-2.40, 0.87, 1.55, 0.51, 1.22, 2.8], [-2.15, 0.79, 1.60, 0.555, 1.20, 3.0], [-1.75, 0.73, 1.63, 0.575, 1.19, 3.1],
	[-1.38, 0.69, 1.66, 0.585, 1.19, 3.2], [-1.18, 0.67, 1.79, 0.60, 1.22, 3.3], [-0.90, 0.66, 2.02, 0.615, 1.26, 3.5], [-0.72, 0.66, 2.08, 0.62, 1.28, 3.6],
	[-0.10, 0.66, 2.09, 0.62, 1.29, 3.6], [0.45, 0.68, 2.07, 0.60, 1.32, 3.4], [1.0, 0.75, 1.95, 0.51, 1.33, 2.9], [1.6, 0.85, 1.80, 0.40, 1.335, 2.6],
	[2.6, 1.02, 1.67, 0.265, 1.35, 2.4], [3.6, 1.16, 1.58, 0.165, 1.37, 2.2], [4.40, 1.25, 1.53, 0.085, 1.39, 2.0], [4.62, 1.30, 1.50, 0.045, 1.40, 2.0]]
const THICK := 0.05

# front, back, from which height, to which: the belly and the top are 0 and 9. Then "s" for what you can look and reach through,
# and 1 or -1 for only the right or the left side.
const SIDES := [
	[-2.40, -1.75, 0.0, 0.93], [-1.75, -1.40, 0.0, 0.93], [-2.40, -1.75, 1.44, 9.0], [-1.75, -1.38, 1.48, 9.0], [-2.40, -1.75, 0.90, 1.46, "", 1], [-1.75, -1.38, 0.90, 1.50, "", 1],
	[-1.38, -1.18, 0.0, 1.55], [-1.18, -0.89, 0.0, 1.58], [-1.38, -1.18, 1.55, 9.0, "s"], [-1.18, -0.90, 1.58, 9.0, "s"],
	[-0.88, 0.02, 0.0, 0.79], [-0.88, 0.02, 1.98, 9.0],
	[0.03, 0.45, 0.0, 1.46], [0.45, 1.0, 0.0, 1.46], [0.03, 0.45, 1.46, 9.0, "s"], [0.45, 1.0, 1.46, 9.0, "s"]]
const TAIL := [1.0, 1.6, 2.6, 3.6, 4.62]

static func at(z: float) -> Array:
	for i in R.size() - 1:
		if z <= float(R[i + 1][0]) or i == R.size() - 2:
			var k := clampf(inverse_lerp(R[i][0], R[i + 1][0], z), 0.0, 1.0)
			return range(1, 6).map(func(c: int) -> float: return lerpf(R[i][c], R[i + 1][c], k))
	return []

static func wide(s: Array, y: float) -> float:
	var k: float = (y - s[3]) / (s[1] - s[3]) if y > s[3] else (s[3] - y) / (s[3] - s[0])
	return s[2] * pow(maxf(1.0 - pow(clampf(k, 0.0, 1.0), s[4]), 0.0), 1.0 / s[4])

# [the shape, can you look through it]
static func shapes() -> Array:
	var out := []
	for i in TAIL.size() - 1:
		var p := PackedVector3Array()
		for z: float in [TAIL[i], TAIL[i + 1]]:
			var s := at(z)
			for k in 20:
				var a := TAU * k / 20.0
				var r: float = 2.0 / s[4]
				var h: float = s[1] - s[3] if sin(a) > 0.0 else s[3] - s[0]
				p.append(Vector3(s[2] * signf(cos(a)) * pow(absf(cos(a)), r), s[3] + h * signf(sin(a)) * pow(absf(sin(a)), r), z))
		out.append([_solid(p), false])
	for q: Array in SIDES:
		for side: float in [-1.0, 1.0]:
			if q.size() > 5 and float(q[5]) != side:
				continue
			var p := PackedVector3Array()
			for z: float in [q[0], q[1]]:
				var s := at(z)
				var a := maxf(q[2], s[0] + 0.004)
				var b := minf(q[3], s[1] - 0.004)
				for k in 6:
					var t := k / 5.0
					var y := lerpf(a, b, 1.0 - pow(1.0 - t, 2.0) if q[3] > 5.0 else t * t if q[2] < 0.5 else t)      # closer together in the corner
					var x := wide(s, y)
					p.append(Vector3(side * x, y, z))
					p.append(Vector3(side * maxf(x - THICK, 0.0), clampf(y, a + THICK * float(q[2] < 0.5), maxf(b - THICK * float(q[3] > 5.0), a)), z))
			out.append([_solid(p), q.size() > 4 and str(q[4]) == "s"])
	return out

static func _solid(p: PackedVector3Array) -> ConvexPolygonShape3D:
	var c := ConvexPolygonShape3D.new()
	c.points = p
	return c
