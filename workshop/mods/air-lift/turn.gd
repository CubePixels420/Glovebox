extends Object
# Turned shapes: a profile (x: how far out, y: up) spun round the upright axis.

static func spin(st: SurfaceTool, shape: PackedVector2Array, at: Vector3, steps: int) -> void:
	for i in shape.size() - 1:
		var a := shape[i]
		var b := shape[i + 1]
		var d := (b - a).normalized()
		var out := Vector2(d.y, -d.x)
		for k in steps:
			var p := TAU * k / steps
			var q := TAU * (k + 1) / steps
			var np := p if steps > 6 else (p + q) * 0.5
			var nq := q if steps > 6 else np
			var v := [_at(a, p), _at(b, p), _at(b, q), _at(a, q)]
			var n := [_at(out, np), _at(out, np), _at(out, nq), _at(out, nq)]
			for j: int in [0, 2, 1, 0, 3, 2]:
				st.set_normal(n[j])
				st.add_vertex(at + v[j])

# The same with a round normal along the profile too, for rubber.
static func soft(st: SurfaceTool, shape: PackedVector2Array, steps: int) -> void:
	var n := PackedVector2Array()
	for i in shape.size():
		var d := (shape[mini(i + 1, shape.size() - 1)] - shape[maxi(i - 1, 0)]).normalized()
		n.append(Vector2(d.y, -d.x))
	for i in shape.size() - 1:
		for k in steps:
			var p := TAU * k / steps
			var q := TAU * (k + 1) / steps
			for e: Array in [[i, p], [i + 1, q], [i + 1, p], [i, p], [i, q], [i + 1, q]]:
				st.set_normal(_at(n[e[0]], e[1]))
				st.add_vertex(_at(shape[e[0]], e[1]))

static func _at(p: Vector2, a: float) -> Vector3:
	return Vector3(cos(a) * p.x, p.y, sin(a) * p.x)

static func start() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st
