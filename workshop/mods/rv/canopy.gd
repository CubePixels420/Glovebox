extends Node3D
# The awning on the right side. A yellow switch by the door, outside and inside, rolls it out and back in.

const OUT := 2.35            # metres it comes out
const DROP := 0.42           # how much lower the front edge is
const FROM := -2.38          # along the RV, in the drawing's measures
const TO := 1.05
const TOP := 2.78
const LANES := 14            # stripes

var car: RigidBody3D
var fit: Node
var _shown := 0.0
var _cloth: MeshInstance3D
var _flap: MeshInstance3D
var _bar: MeshInstance3D
var _legs: Array[MeshInstance3D] = []
var _shape: CollisionShape3D
var _hum: AudioStreamPlayer3D
static var _metal: StandardMaterial3D
static var _cloths := []

# The switches have to be there before fit.gd looks for them.
static func add_switches(on: Node3D) -> void:
	var yellow := StandardMaterial3D.new()
	yellow.albedo_color = Color(0.95, 0.72, 0.03)
	yellow.roughness = 0.35
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.03, 0.03, 0.03)
	black.roughness = 0.6
	for s: Array in [["SwitchAwning", Vector3(1.172, 0.135, 1.62), 1.0], ["SwitchAwningIn", Vector3(1.083, 0.135, 1.80), -1.0]]:
		var plate := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(0.012, 0.085, 0.060)
		plate.mesh = b
		plate.material_override = black
		plate.name = s[0] + "Plate"
		plate.position = on.at(s[1].x, s[1].y, s[1].z)
		plate.set_meta(&"tld_no_wear", true)
		on.add_child(plate)
		var k := MeshInstance3D.new()
		var r := BoxMesh.new()
		r.size = Vector3(0.020, 0.056, 0.034)
		k.mesh = r
		k.material_override = yellow
		k.name = s[0]
		k.position = plate.position + Vector3(s[2] * 0.008, 0, 0)
		k.set_meta(&"tld_no_wear", true)
		on.add_child(k)

func _ready() -> void:
	position = car.at(1.205, 0.0, TOP)
	if _metal == null:
		_metal = StandardMaterial3D.new()
		_metal.albedo_color = Color(0.72, 0.73, 0.74)
		_metal.metallic = 0.6
		_metal.roughness = 0.4
		for c: Color in [Color(0.86, 0.80, 0.66), Color(0.80, 0.34, 0.08), Color(0.86, 0.80, 0.66), Color(0.20, 0.30, 0.14)]:
			var m := StandardMaterial3D.new()
			m.albedo_color = c
			m.roughness = 0.95
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			_cloths.append(m)
	_cloth = _mesh(_make_cloth())
	_flap = _mesh(_make_flap())
	var bar := CylinderMesh.new()
	bar.top_radius = 0.018
	bar.bottom_radius = 0.018
	bar.height = TO - FROM
	bar.radial_segments = 8
	bar.rings = 1
	_bar = _mesh(bar)
	_bar.material_override = _metal
	for i in 2:
		var leg := CylinderMesh.new()
		leg.top_radius = 0.014
		leg.bottom_radius = 0.017
		leg.height = 1.0
		leg.radial_segments = 8
		leg.rings = 1
		var m := _mesh(leg)
		m.material_override = _metal
		_legs.append(m)
	_shape = CollisionShape3D.new()
	_shape.name = "BodyShapeAwning"
	var s := BoxShape3D.new()
	s.size = Vector3(1, 0.03, TO - FROM)
	_shape.shape = s
	_shape.disabled = true
	_shape.set_meta(&"see_through", true)
	car.add_child(_shape)
	_hum = AudioStreamPlayer3D.new()
	var wav := AudioStreamWAV.load_from_file("res://glovebox/mods/rv/awning.wav")
	if wav:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = wav.data.size() / 2
	_hum.stream = wav
	_hum.unit_size = 4.0
	_hum.max_distance = 35.0
	_hum.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
	add_child(_hum)
	_pose()

func _mesh(m: Mesh) -> MeshInstance3D:
	var i := MeshInstance3D.new()
	i.mesh = m
	i.set_meta(&"tld_no_wear", true)
	add_child(i)
	return i

# One metre out and flat. It's stretched to where it has to go.
func _make_cloth() -> ArrayMesh:
	var out := ArrayMesh.new()
	for c in _cloths.size():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for l in range(c, LANES, _cloths.size()):
			var z0 := -FROM - (TO - FROM) * l / LANES
			var z1 := -FROM - (TO - FROM) * (l + 1) / LANES
			for k in 8:
				var p := []
				for q: Array in [[k, z0], [k + 1, z0], [k + 1, z1], [k, z1]]:
					var x := float(q[0]) / 8.0
					p.append(Vector3(x, -0.07 * sin(PI * x), q[1]))
				for i: int in [0, 2, 1, 0, 3, 2]:
					st.set_normal(Vector3.UP)
					st.add_vertex(p[i])
		st.set_material(_cloths[c])
		st.commit(out)
	return out

# The edge that hangs down, in waves.
func _make_flap() -> ArrayMesh:
	var out := ArrayMesh.new()
	for c in _cloths.size():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for l in range(c, LANES, _cloths.size()):
			var w := (TO - FROM) / LANES
			for k in 6:
				var a := float(k) / 6.0
				var b := float(k + 1) / 6.0
				var z := -FROM - w * l
				var p := [Vector3(0, 0, z - w * a), Vector3(0, 0, z - w * b), Vector3(0.01, -0.12 - 0.07 * sin(PI * b), z - w * b), Vector3(0.01, -0.12 - 0.07 * sin(PI * a), z - w * a)]
				for i: int in [0, 1, 2, 0, 2, 3]:
					st.set_normal(Vector3.RIGHT)
					st.add_vertex(p[i])
		st.set_material(_cloths[c])
		st.commit(out)
	return out

func _process(dt: float) -> void:
	var want := 1.0 if fit.is_on("SwitchAwning") else 0.0
	# Nobody drives off with it out.
	if want > 0.0 and absf(float(car.call("forward_speed"))) > 2.8 and car.get("_remote") != true:
		fit._move(fit.by_name.SwitchAwning, 0.0)
	var moving := absf(_shown - want) > 0.0005
	if moving != _hum.playing:
		_hum.playing = moving
	if not moving:
		return
	_shown = move_toward(_shown, want, dt / 6.0)
	_pose()

func shelter() -> float:
	return _shown

func _pose() -> void:
	var on := _shown > 0.005
	for m: MeshInstance3D in [_cloth, _flap, _bar] + _legs:
		m.visible = on
	_shape.disabled = _shown < 0.6
	if not on:
		return
	var tip := Vector3(OUT * _shown, -DROP * _shown, 0)
	_cloth.transform = Transform3D(Basis(tip, Vector3.UP, Vector3.BACK), Vector3.ZERO)
	_flap.position = tip
	_bar.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), tip + Vector3(0, -0.008, -(FROM + TO) * 0.5))
	for i in 2:
		var z := -(FROM + 0.08) if i == 0 else -(TO - 0.08)
		var foot := Vector3(-0.045, 0.86 - TOP, z)
		var head := tip + Vector3(-0.01, -0.015, z)
		var d := head - foot
		var y := d.normalized()
		var x := y.cross(Vector3.BACK).normalized()
		_legs[i].transform = Transform3D(Basis(x, d, x.cross(y)), (foot + head) * 0.5)
	var s := _shape.shape as BoxShape3D
	s.size.x = tip.length()
	_shape.transform = Transform3D(Basis(tip.normalized(), Vector3.BACK.cross(tip.normalized()), Vector3.BACK), position + tip * 0.5 - Vector3(0, 0.03, (FROM + TO) * 0.5))
