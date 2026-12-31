extends Node3D
# Turns the propeller. When it's fast you see a blur with the blades hardly showing in it. It takes apart whoever walks into it.

const HUB := Vector3(0, 1.24, -2.62)
const REACH := 0.99
const TOP := 2700.0          # turns a minute

var plane: Node3D
var _prop: Node3D
var _home := Transform3D()
var _disc: MeshInstance3D
var _mat: ShaderMaterial
var _blades: Array = []
var _angle := randf() * TAU
var _seen := 0.0
var _faint := -1.0
var _dt := 1.0 / 60.0
var _bent := false
var _simple := RenderingServer.get_current_rendering_method() == "gl_compatibility"

func _ready() -> void:
	process_priority = 40
	_prop = plane.get_node_or_null(^"Prop") as Node3D
	if _prop == null:
		return
	_home = _prop.transform
	for i in 2:
		var b := _prop.find_child("Blade_%d" % (i + 1), true, false) as Node3D
		if b:
			_blades.append([b, b.transform])
	var from := load("res://glovebox/mods/heli/blades.gd") as GDScript
	if from == null:
		return
	var sh := Shader.new()
	sh.code = from.get_script_constant_map()["CODE"]
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.set_shader_parameter("blades", 2.0)
	_mat.set_shader_parameter("inner", 0.16)
	_mat.set_shader_parameter("tip", Vector3(0.72, 0.70, 0.64))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 48:
		for e: Array in [[i, 0.0], [i + 1, 1.0], [i, 1.0]]:
			var a: float = TAU * (float(e[0]) + (0.5 if e[1] == 0.0 else 0.0)) / 48.0
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(e[1], 0))
			st.add_vertex(Vector3(cos(a), 0, sin(a)) * REACH * float(e[1]))
	_disc = MeshInstance3D.new()
	_disc.name = "GloveboxDisc"
	_disc.mesh = st.commit()
	_disc.material_override = _mat
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc.visible = false
	_disc.set_meta(&"tld_no_wear", true)
	add_child(_disc)
	_disc.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), HUB)      # its upper side looks back at the cabin

func _process(dt: float) -> void:
	if _prop == null or not is_instance_valid(plane) or dt <= 0.0:
		return
	_dt = lerpf(_dt, clampf(dt, 0.002, 0.1), 0.08)
	var r := clampf(float(plane.get("rotor")), 0.0, 1.2)
	# Faster than half of the way to the next blade in one picture, and it would seem to stand still or turn backwards.
	var w := minf(r * TOP / 60.0 * TAU, PI * 0.27 / _dt)
	_seen = lerpf(_seen, w, 1.0 - exp(-dt * 6.0)) if w > 0.02 else w
	_angle = fposmod(_angle + _seen * dt, TAU)
	_prop.transform = _home * Transform3D(Basis(Vector3.BACK, -_angle), Vector3.ZERO)       # clockwise, for the pilot
	var broken: bool = plane.get("broken") == true
	if broken != _bent:
		_bent = broken
		for i in _blades.size():
			var b: Transform3D = _blades[i][1]
			(_blades[i][0] as Node3D).transform = b * Transform3D(Basis(Vector3.RIGHT, 0.45 - 0.2 * i).scaled(Vector3(1, 0.62 - 0.25 * i, 1)), Vector3.ZERO) if broken else b
	var fast := 0.0 if broken else smoothstep(0.10, 0.26, r)
	if _disc == null:
		return
	_disc.visible = fast > 0.01 and _prop.visible
	if _disc.visible:
		_mat.set_shader_parameter("much", fast * 0.8)
		_mat.set_shader_parameter("turned", _angle)
	if absf(fast - _faint) > 0.004:
		_faint = fast
		for b: Array in _blades:
			for g: Node in [b[0]] + (b[0] as Node).find_children("*", "GeometryInstance3D", true, false):
				if g is GeometryInstance3D:
					(g as GeometryInstance3D).transparency = 0.86 * fast
					if _simple:
						(g as GeometryInstance3D).visible = fast < 0.75
					(g as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if fast > 0.5 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
