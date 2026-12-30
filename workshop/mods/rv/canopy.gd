extends Node3D
# The awning on the right side. The yellow switch on the light panel inside rolls it out and back in.

const OUT := 2.35            # metres it comes out
const DROP := 0.42           # how much lower the front edge is
const FROM := -2.38          # along the RV, in the drawing's measures
const TO := 1.05
const TOP := 2.78
const LANES := 14            # stripes, in awning.jpg

const Model := preload("model.gd")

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
static var _canvas: StandardMaterial3D

# The switch has to be there before fit.gd looks for it. It's the sixth on the panel with the lights, so the panel gets longer.
static func add_switch(on: Node3D) -> void:
	var paint := {}
	var body := Model.piece("BodyIn")
	for i in (body.mesh.get_surface_count() if body else 0):
		var m := body.mesh.surface_get_material(i)
		if m:
			paint[m.resource_name] = m
	if body:
		body.free()
	for b: Array in [
			["wood_dark", Vector3(0.745, 0.781, -0.056), Vector3(0.855, 0.815, -0.044)],
			["alu", Vector3(0.753, 0.790, -0.0445), Vector3(0.847, 0.824, -0.041)],
			["black_plastic", Vector3(0.764, 0.795, -0.042), Vector3(0.812, 0.8265, -0.0399)],
			["black_plastic", Vector3(0.8170, 0.8093, -0.042), Vector3(0.8212, 0.8137, -0.0399)],
			["black_plastic", Vector3(0.8235, 0.8093, -0.042), Vector3(0.8277, 0.8137, -0.0399)],
			["black_plastic", Vector3(0.8300, 0.8093, -0.042), Vector3(0.8342, 0.8137, -0.0399)]]:
		var m := MeshInstance3D.new()
		var x := BoxMesh.new()
		x.size = b[2] - b[1]
		m.mesh = x
		m.material_override = paint.get(b[0])
		m.position = (b[1] + b[2]) * 0.5
		m.set_meta(&"tld_no_wear", true)
		m.visibility_range_end = 14.0
		on.add_child(m)
	var k := Model.piece("SwitchPorch")
	if k == null:
		return
	k.name = "SwitchAwning"
	k.position = on.at(k.position.x, -k.position.z, k.position.y) - Vector3(0, 0.034, 0)
	var yellow := StandardMaterial3D.new()
	yellow.albedo_color = Color(0.86, 0.62, 0.05)
	yellow.roughness = 0.4
	k.material_override = yellow
	on.add_child(k)

# Faded stripes with stains and dust. Without the picture it's plain cloth.
static func canvas() -> StandardMaterial3D:
	if _canvas == null:
		_canvas = StandardMaterial3D.new()
		_canvas.roughness = 1.0
		_canvas.metallic_specular = 0.15
		_canvas.cull_mode = BaseMaterial3D.CULL_DISABLED
		_canvas.backlight_enabled = true      # the sun shines through a little
		_canvas.backlight = Color(0.20, 0.17, 0.12)
		var im := Image.load_from_file("res://glovebox/mods/rv/awning.jpg") if FileAccess.file_exists("res://glovebox/mods/rv/awning.jpg") else null
		if im:
			im.generate_mipmaps()
			_canvas.albedo_texture = ImageTexture.create_from_image(im)
			_canvas.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		else:
			_canvas.albedo_color = Color(0.72, 0.66, 0.53)
	return _canvas

func _ready() -> void:
	position = car.at(1.205, 0.0, TOP)
	if _metal == null:
		_metal = StandardMaterial3D.new()
		_metal.albedo_color = Color(0.72, 0.73, 0.74)
		_metal.metallic = 0.6
		_metal.roughness = 0.4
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
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for l in 2:
		for k in 9:
			var x := k / 8.0
			st.set_normal(Vector3(0.07 * PI * cos(PI * x) / OUT, 1, 0).normalized())
			st.set_uv(Vector2(x * 0.995, l))
			st.add_vertex(Vector3(x, -0.07 * sin(PI * x), -FROM - (TO - FROM) * l))
	for k in 8:
		for i: int in [k, k + 10, k + 1, k, k + 9, k + 10]:
			st.add_index(i)
	st.set_material(canvas())
	return st.commit()

# The edge that hangs down, in waves. It's the front end of the same cloth.
func _make_flap() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := (TO - FROM) / LANES
	for l in LANES:
		for k in 6:
			var a := k / 6.0
			var b := (k + 1) / 6.0
			var z := -FROM - w * l
			var da := 0.12 + 0.07 * sin(PI * a)
			var db := 0.12 + 0.07 * sin(PI * b)
			var p := [Vector3(0, 0, z - w * a), Vector3(0, 0, z - w * b), Vector3(0.01, -db, z - w * b), Vector3(0.01, -da, z - w * a)]
			var uv := [Vector2(0.88, (l + a) / LANES), Vector2(0.88, (l + b) / LANES), Vector2(0.88 + db * 0.6, (l + b) / LANES), Vector2(0.88 + da * 0.6, (l + a) / LANES)]
			for i: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3.RIGHT)
				st.set_uv(uv[i])
				st.add_vertex(p[i])
	st.set_material(canvas())
	return st.commit()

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
