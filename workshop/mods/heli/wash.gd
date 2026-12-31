extends Node3D
# The wind of the rotor on the ground: dust runs outwards in a ring, and light things lying there slide away a little.

const HIGH := 18.0           # metres over the ground
const WIDE := 5.2
const SEEN := 260.0
const LAYERS := Layers.WORLD | Layers.VEHICLES
# What comes off each ground: its color and how much of it.
const GROUND := {
	"sand": [Color(0.80, 0.70, 0.52), 1.0], "dirt": [Color(0.58, 0.46, 0.33), 0.95], "gravel": [Color(0.66, 0.61, 0.54), 0.85],
	"grass": [Color(0.60, 0.55, 0.38), 0.65], "mud": [Color(0.42, 0.33, 0.24), 0.35], "snow": [Color(0.93, 0.95, 0.98), 1.0],
	"rock": [Color(0.62, 0.58, 0.52), 0.55], "asphalt": [Color(0.72, 0.65, 0.53), 0.42], "concrete": [Color(0.74, 0.69, 0.60), 0.38],
	"wood": [Color(0.74, 0.69, 0.60), 0.0], "metal": [Color(0.74, 0.69, 0.60), 0.0], "ice": [Color(0.93, 0.95, 0.98), 0.3], "water": [Color(0.90, 0.94, 0.97), 0.6] }

var heli: Node3D
var strength := 0.0          # 0 to 1, right now
var _p: GPUParticles3D
var _m: ParticleProcessMaterial
var _look: ShaderMaterial
var _t := 0.0
var _push := 0.0
var _want := 0.0
var _color := Color(0.80, 0.70, 0.52)
var _spot := Vector3.ZERO
var _up := Vector3.UP
var _at := Vector3.INF
var _v := Vector3.ZERO

static var _puff: Texture2D
static var _shader: Shader

# Dust is lit through and through, from whichever side the sun comes. And it's soft where it meets the ground and right before your eyes.
const CODE := "shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled, specular_disabled;
uniform sampler2D puff : source_color, filter_linear_mipmap;
uniform sampler2D deep : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 color : source_color;
void vertex() {
	mat4 to = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float a = INSTANCE_CUSTOM.x;
	to = to * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	float s = length(MODEL_MATRIX[0].xyz);
	to = to * mat4(vec4(s, 0.0, 0.0, 0.0), vec4(0.0, s, 0.0, 0.0), vec4(0.0, 0.0, s, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * to;
}
void fragment() {
	float d = texture(deep, SCREEN_UV).r;
	vec3 ndc = OUTPUT_IS_SRGB ? vec3(SCREEN_UV, d) * 2.0 - 1.0 : vec3(SCREEN_UV * 2.0 - 1.0, d);
	vec4 v = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float room = VERTEX.z - v.z / v.w;
	ALBEDO = color.rgb;
	ALPHA = texture(puff, UV).a * COLOR.a * color.a * smoothstep(0.0, 0.9, room) * smoothstep(0.4, 3.0, -VERTEX.z);
}
void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (LIGHT_IS_DIRECTIONAL ? 0.30 : 0.18);
}"

static func puff() -> Texture2D:
	if _puff:
		return _puff
	var n := FastNoiseLite.new()
	n.seed = 7
	n.frequency = 0.045
	n.fractal_octaves = 3
	var im := Image.create(64, 64, true, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a) * clampf(0.62 + n.get_noise_2d(x, y) * 0.6, 0.0, 1.0)
			im.set_pixel(x, y, Color(1, 1, 1, a))
	im.generate_mipmaps()
	_puff = ImageTexture.create_from_image(im)
	return _puff

func _make() -> void:
	_m = ParticleProcessMaterial.new()
	_m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_m.emission_ring_axis = Vector3.UP
	_m.emission_ring_height = 0.25
	_m.emission_ring_radius = WIDE * 0.95
	_m.emission_ring_inner_radius = WIDE * 0.45
	_m.direction = Vector3.UP
	_m.spread = 25.0
	_m.initial_velocity_min = 0.1
	_m.initial_velocity_max = 0.7
	_m.radial_velocity_min = 5.0
	_m.radial_velocity_max = 9.5
	var slow := Curve.new()             # it rushes off, stops at the edge and rolls up there
	slow.add_point(Vector2(0.0, 1.0))
	slow.add_point(Vector2(0.35, 0.55))
	slow.add_point(Vector2(1.0, 0.08))
	var st := CurveTexture.new()
	st.curve = slow
	_m.radial_velocity_curve = st
	_m.gravity = Vector3(0, 0.55, 0)
	_m.angle_min = -180.0
	_m.angle_max = 180.0
	_m.angular_velocity_min = -35.0
	_m.angular_velocity_max = 35.0
	_m.scale_min = 0.8
	_m.scale_max = 1.6
	var grow := Curve.new()
	grow.max_value = 8.0
	grow.add_point(Vector2(0.0, 1.3))
	grow.add_point(Vector2(1.0, 7.0))
	var gt := CurveTexture.new()
	gt.curve = grow
	_m.scale_curve = gt
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.0))
	g.set_color(1, Color(1, 1, 1, 0.0))
	g.add_point(0.08, Color(1, 1, 1, 0.85))
	g.add_point(0.5, Color(1, 1, 1, 0.55))
	var ct := GradientTexture1D.new()
	ct.gradient = g
	_m.color_ramp = ct
	_look = ShaderMaterial.new()
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CODE
	_look.shader = _shader
	_look.set_shader_parameter("puff", puff())
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = _look
	_p = GPUParticles3D.new()
	_p.name = "Dust"
	_p.amount = 300
	_p.lifetime = 3.2
	_p.fixed_fps = 30
	_p.randomness = 0.4
	_p.local_coords = false
	_p.emitting = false
	_p.process_material = _m
	_p.draw_pass_1 = q
	_p.visibility_aabb = AABB(Vector3(-32, -4, -32), Vector3(64, 22, 64))
	_p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_p.top_level = true
	add_child(_p)

func _physics_process(dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree():
		return
	var rotor := clampf(float(heli.get("rotor")), 0.0, 1.1)
	if rotor < 0.2 and strength < 0.01:
		strength = 0.0
		if _p and _p.emitting:
			_p.emitting = false
		_at = Vector3.INF
		return
	_t -= dt
	if _t <= 0.0:
		_t = 0.1
		_ground(rotor)
	strength = move_toward(strength, _want, dt * 1.6)
	if _p == null:
		if strength < 0.02:
			return
		_make()
	_p.emitting = strength > 0.02
	if _p.emitting:
		_p.amount_ratio = clampf(0.25 + strength * 0.75, 0.0, 1.0)
		_p.global_transform = Transform3D(_flat(_up), _spot + _up * 0.15)
		_m.radial_velocity_min = 2.5 + 3.5 * strength
		_m.radial_velocity_max = 4.5 + 7.0 * strength
		_look.set_shader_parameter("color", Color(_color, clampf(strength * 2.2, 0.0, 1.0)))
	_push -= dt
	if _push <= 0.0:
		_push = 0.2
		if _want > 0.25:
			_blow(_want)

static func _flat(n: Vector3) -> Basis:
	var x := n.cross(Vector3.BACK).normalized()
	return Basis(x, n, x.cross(n)).orthonormalized()

func _ground(rotor: float) -> void:
	_want = 0.0
	var now := heli.global_position
	if _at != Vector3.INF and now.distance_to(_at) < 12.0:
		_v = _v.lerp((now - _at) / 0.1, 0.4)
	_at = now
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(now) > SEEN:
		return
	var from := heli.to_global(Vector3(0, 1.0, 0))
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * (HIGH + 1.0), LAYERS)
	if heli is CollisionObject3D:
		q.exclude = [(heli as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var kind := ""
	var y := -INF
	if not hit.is_empty():
		y = hit.position.y
		_up = (hit.normal as Vector3) if (hit.normal as Vector3).y > 0.5 else Vector3.UP
		kind = VehicleSurfaces.at(hit.collider, hit.position, get_tree())
		if _of_vehicle(hit.collider):
			kind = "metal"
	var lakes := get_tree().get_first_node_in_group(&"tld_lakes")
	if lakes and lakes.has_method("at_place") and lakes.has_method("surface"):
		var lake: Variant = lakes.call("at_place", now)
		if lake is Node3D:
			var level := float(lakes.call("surface", lake, now))
			if level > y and level > from.y - HIGH - 1.0 and level < from.y:
				y = level
				_up = Vector3.UP
				kind = "water"
	if kind == "":
		return
	_spot = Vector3(now.x, y, now.z)
	var of: Array = GROUND.get(kind, GROUND.dirt)
	_color = of[0] if strength < 0.05 else _color.lerp(of[0], 0.25)
	var h := maxf(from.y - 1.0 - y, 0.0)
	var pull := clampf(float(heli.get("collective")), -1.0, 1.0) if heli.get("landed") != true else -0.6
	# Flying fast it leaves its wind behind, and flat on the ground with nothing lifted there's less of it.
	var gone := smoothstep(9.0, 22.0, Vector2(_v.x, _v.z).length())
	_want = clampf(rotor * rotor * (0.62 + 0.38 * pull) * (1.0 - smoothstep(3.0, HIGH, h)) * (1.0 - gone) * float(of[1]) * 1.35, 0.0, 1.0)

static func _of_vehicle(n: Object) -> bool:
	var c := n as Node
	while c:
		if c.is_in_group(&"vehicle"):
			return true
		c = c.get_parent()
	return false

# Light things on the ground, and only the ones this game moves. Nothing in a car, on a car or in somebody's hands.
func _blow(k: float) -> void:
	var ball := SphereShape3D.new()
	ball.radius = WIDE * 1.3
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = ball
	q.transform = Transform3D(Basis(), _spot)
	q.collision_mask = Layers.PROPS
	var net := get_node_or_null(^"/root/Net")
	var online: bool = net != null and bool(net.call("is_online"))
	var done := {}
	for e: Dictionary in get_world_3d().direct_space_state.intersect_shape(q, 24):
		var b := e.collider as RigidBody3D
		if b == null or done.has(b) or b.freeze or b.mass > 12.0 or b.is_in_group(&"vehicle") or b.global_position.y > _spot.y + 0.7:
			continue
		done[b] = true
		if b.has_meta(&"attached_to") or b.has_meta(&"parked_in") or b.has_meta(&"carried_by") or b.has_meta(&"in_lake"):
			continue
		if online:
			var ent: Node = net.call("entity_of", b)
			if ent == null or int(ent.get("owner_peer")) != int(net.call("my_id")):
				continue
		var to := b.global_position - _spot
		to.y = 0.0
		var d := to.length()
		var way := to / d if d > 0.3 else Vector3(1, 0, 0).rotated(Vector3.UP, randf() * TAU)
		var hard := k * smoothstep(0.0, 1.5, d + 0.4) * (1.0 - smoothstep(WIDE * 0.8, WIDE * 1.3, d)) / (1.0 + b.mass * 0.25)
		if hard < 0.08 or b.linear_velocity.dot(way) > 2.2:
			continue
		b.sleeping = false
		b.apply_central_impulse((way * 1.25 + Vector3.UP * 0.35) * hard * b.mass * randf_range(0.6, 1.2))
		b.apply_torque_impulse(Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * hard * b.mass * 0.08)
