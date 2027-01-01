extends "res://addons/alapok_vehicle/vehicle_mount.gd"
# The propeller. To the game it's a part like any other: it comes off, lies around, goes into a trunk, is saved and everybody sees it.
# How broken it is stands in its source, so that goes along with it everywhere. prop.gd turns it.

const TYPE := "glovebox_propeller"
const SELF := "res://glovebox/mods/plane/propeller.gd"
const DIR := "res://glovebox/mods/plane/"
const PART := "res://addons/tld_items/car01_part.tscn"
const STATES := ["good", "bent", "wreck"]
const TITLES := ["Propeller", "Bent propeller", "Broken propeller"]
const KILOS := 16.0
const BOXES := [[Vector3(0.29, 0.29, 0.40), Vector3(0, 0, -0.11)], [Vector3(0.15, 0.84, 0.09), Vector3(0, 0.56, 0)], [Vector3(0.15, 0.84, 0.09), Vector3(0, -0.56, 0)]]
# The game's own metals, put together by where the paint is gone.
const PAINTED := "res://assets/shared/materials/darkmetal2_middle.tres"
const RED := "res://assets/shared/surfaces/metal2_2_middle/metal2_2_middle.tres"
const BARE := "res://assets/shared/materials/metal2_1_used.tres"
const CODE := "shader_type spatial;
uniform sampler2D dark : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D dark_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D red : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D bare : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D bare_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 at = UV * 2.0;
	vec3 d = texture(dark, at).rgb;
	vec3 r = texture(red, at).rgb;
	vec3 b = texture(bare, at * 1.3).rgb;
	float n = texture(noise, UV * vec2(3.1, 2.3)).r * 0.6 + texture(noise, UV.yx * 9.0).r * 0.4;
	float off = smoothstep(0.50, 0.58, COLOR.r + (n - 0.5) * 0.9);
	float dust = texture(noise, UV * 1.7).r;
	vec3 paint = mix(d * 0.9, vec3(0.62, 0.60, 0.54) * (0.55 + 0.7 * r.g), COLOR.g);
	paint = mix(paint, vec3(0.42, 0.035, 0.025) * (0.5 + 1.1 * r.g), COLOR.b);
	paint = mix(paint, vec3(0.36, 0.26, 0.17), 0.22 * smoothstep(0.45, 0.8, dust));
	ALBEDO = mix(paint, b * 1.05, off);
	METALLIC = mix(0.15, 0.75, off);
	ROUGHNESS = mix(0.55, 0.38, off) + 0.2 * (dust - 0.5);
	NORMAL_MAP = mix(texture(dark_n, at).rgb, texture(bare_n, at * 1.3).rgb, off);
	NORMAL_MAP_DEPTH = 0.8;
}"

static var _models := {}

static func source(state: int) -> String:
	return "maker:%s|make_prop:%s" % [SELF, STATES[clampi(state, 0, 2)]]

# 0 as new, 1 bent, 2 a wreck
static func state_of(src: String) -> int:
	return maxi(STATES.find(src.get_slice("|make_prop:", 1)), 0)

static func boxes_of() -> Array:
	return BOXES.map(func(b: Array) -> Array: return [b[0], Transform3D(Basis(), b[1])])

static func data(state := 0) -> Dictionary:
	return { type = TYPE, title = TITLES[state], mass = KILOS, source = source(state), keep_boxes = true, boxes = boxes_of() }

static func put_on(plane: Node3D, where: Vector3) -> VehicleMount:
	var m: VehicleMount = (load(SELF) as GDScript).new()
	m.name = "Prop"
	m.part_type = TYPE
	m.title = TITLES[0]
	m.part_mass = KILOS
	m.vehicle = plane
	m.position = where
	m.set_meta(&"out_to_you", true)
	m.set_meta(&"reach_more", 0.5)
	for b: Array in BOXES:
		m.add_box(b[0], b[1], false)
	plane.add_child(m)
	m.set_mounted(true)
	m.set_look(source(0))
	return m

# -1 when there's none on it.
func state() -> int:
	return state_of(look_src) if mounted else -1

func look() -> Node3D:
	return _look if mounted and is_instance_valid(_look) else null

func set_look(src: String) -> void:
	if src == "" or not src.contains("|make_prop:"):      # saved before the propeller could come off
		src = source(0)
	super(src)
	title = TITLES[state_of(src)]

static func make_prop(into: Node3D, what: String) -> void:
	var from := _model(what)
	if from == null:
		return
	var p := from.duplicate() as Node3D
	p.name = "Propeller"
	into.add_child(p)
	var fix := (load(DIR + "mend.gd") as GDScript).new() as Node3D
	fix.name = "Mend"
	into.add_child(fix)

static func _model(what: String) -> Node3D:
	if _models.is_empty():
		_models["none"] = null
		var doc := GLTFDocument.new()
		var st := GLTFState.new()
		if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR + "props.glb"), "", st) != OK:
			return null
		var made := doc.generate_scene(st)
		var mat := _metal()
		for n: String in STATES:
			var p := made.get_node_or_null(NodePath(n)) as Node3D
			if p == null:
				continue
			made.remove_child(p)
			p.owner = null
			for m: MeshInstance3D in p.find_children("*", "MeshInstance3D", true, false):
				m.owner = null
				var s := SurfaceTool.new()
				s.create_from(m.mesh, 0)
				s.generate_tangents()
				m.mesh = s.commit()
				m.mesh.surface_set_material(0, mat)
				m.set_meta(&"tld_no_wear", true)
				m.set_meta(&"no_cargo", true)
			for c in p.get_children():
				c.owner = null
			_models[n] = p
		made.free()
	return _models.get(what)

static func _metal() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = CODE
	var m := ShaderMaterial.new()
	m.shader = sh
	for q: Array in [[PAINTED, "dark", "dark_n"], [RED, "red", ""], [BARE, "bare", "bare_n"]]:
		var own := load(q[0]) as ShaderMaterial if ResourceLoader.exists(q[0]) else null
		if own == null:
			continue
		m.set_shader_parameter(q[1], own.get_shader_parameter("albedo_texture"))
		if q[2] != "":
			m.set_shader_parameter(q[2], own.get_shader_parameter("normal_map"))
	var f := FastNoiseLite.new()
	f.seed = 5
	f.frequency = 0.022
	f.fractal_octaves = 4
	var im := f.get_seamless_image(256, 256)
	im.generate_mipmaps()
	m.set_shader_parameter("noise", ImageTexture.create_from_image(im))
	return m
