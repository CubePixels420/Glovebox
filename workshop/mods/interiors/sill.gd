extends RefCounted
# A door that's bent more than its glass: wound down, the glass would come through the lining. So below the edge of the window it isn't drawn.

const SILL := &"glovebox_sill"      # on the door in the car's body: how high that edge is, in the car
const CODE := "shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform vec4 color : source_color;
uniform float rough;
uniform float shine;
uniform float metal;
uniform vec4 edge;
varying vec3 at;
void vertex() { at = VERTEX; }
void fragment() {
	if (dot(at, edge.xyz) < edge.w) discard;
	ALBEDO = color.rgb;
	ALPHA = color.a;
	ROUGHNESS = rough;
	SPECULAR = shine;
	METALLIC = metal;
}"

static var _shader: Shader

# `door` is where the door is in the car, `glass` a list of [mesh, where it was]. Gives back what to call whenever the glass has moved.
static func cut(door: Transform3D, high: float, glass: Array) -> Callable:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CODE
	var mats := {}
	return func(t: float) -> void:
		for g: Array in glass:
			var m := g[0] as MeshInstance3D if is_instance_valid(g[0]) else null
			if m == null:
				continue
			var film: Array = m.get_children().filter(func(c: Node) -> bool: return str(c.name).begins_with("GloveboxTintFilm"))
			if t <= 0.0:
				for f: MeshInstance3D in film:
					(f.material_override as ShaderMaterial).set_shader_parameter("edge", Vector4(0, 0, 0, -1))
				if mats.has(m) and m.get_surface_override_material(0) == mats[m][0]:
					m.set_surface_override_material(0, mats[m][1])
				continue
			if not mats.has(m):
				var was := m.get_active_material(0) as BaseMaterial3D
				if was == null:
					continue
				var s := ShaderMaterial.new()
				s.resource_name = "glass"
				s.shader = _shader
				s.set_shader_parameter("color", was.albedo_color)
				s.set_shader_parameter("rough", was.roughness)
				s.set_shader_parameter("shine", was.metallic_specular)
				s.set_shader_parameter("metal", was.metallic)
				mats[m] = [s, m.get_surface_override_material(0)]
			var x := door * m.transform
			var edge := Vector4(x.basis.x.y, x.basis.y.y, x.basis.z.y, high - x.origin.y)
			mats[m][0].set_shader_parameter("edge", edge)
			for f: MeshInstance3D in film:
				(f.material_override as ShaderMaterial).set_shader_parameter("edge", edge)
			m.set_surface_override_material(0, mats[m][0])
