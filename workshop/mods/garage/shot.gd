extends RefCounted
# A picture of a car just as it stands there, with everything on it and in it. Only the shapes are copied, into a little studio of
# their own, so it's always daylight and nothing stands in the way.

const SIZE := Vector2i(480, 300)
const SANDS: Array[StringName] = [&"rx", &"ry", &"rz", &"radius", &"rubber"]      # where the sand on each piece is, see sandy/sand.gd

static func take(by: Node, car: Node3D, things: Array) -> PackedByteArray:
	if DisplayServer.get_name() == "headless":
		return PackedByteArray()
	var vp := SubViewport.new()
	vp.size = SIZE
	vp.own_world_3d = true
	vp.world_3d = World3D.new()
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.62, 0.62, 0.66)
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = e
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -150, 0)
	sun.light_energy = 1.25
	vp.add_child(sun)
	var stage := Node3D.new()
	vp.add_child(stage)
	var inv := car.global_transform.affine_inverse()
	var box := AABB()
	for top: Node in [car] + things:
		for m: MeshInstance3D in ([top] if top is MeshInstance3D else []) + top.find_children("*", "MeshInstance3D", true, false):
			if m.mesh == null or not m.is_visible_in_tree() or m.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				continue
			var at := inv * m.global_transform
			# Soft tops and people have bones. Without them their shape is all over the place.
			var shape: Mesh = m.mesh
			if m.skin != null and m.get_node_or_null(m.skeleton) is Skeleton3D:
				shape = m.bake_mesh_from_current_skeleton_pose()
				if shape == null:
					continue
			var b := at * shape.get_aabb()
			if m.top_level or b.size.length() > 14.0 or b.get_center().length() > 9.0:
				continue             # skid marks, smoke and the like
			var c := MeshInstance3D.new()
			c.mesh = shape
			c.transform = at
			c.material_override = m.material_override
			c.material_overlay = m.material_overlay
			c.transparency = m.transparency
			for i in m.get_surface_override_material_count():
				c.set_surface_override_material(i, m.get_surface_override_material(i))
			for q: StringName in SANDS:
				var had: Variant = m.get_instance_shader_parameter(q)
				if had != null:
					c.set_instance_shader_parameter(q, had)
			for i in m.get_blend_shape_count() if is_same(shape, m.mesh) else 0:
				c.set_blend_shape_value(i, m.get_blend_shape_value(i))
			stage.add_child(c)
			box = b if box.size == Vector3.ZERO else box.merge(b)
	if box.size == Vector3.ZERO:
		vp.free()
		return PackedByteArray()
	by.add_child(vp)
	var cam := Camera3D.new()
	vp.add_child(cam)
	cam.fov = 28.0
	cam.near = 0.05
	cam.far = 200.0
	var dir := Vector3(-1.0, 0.5, -1.25).normalized()
	var mid := box.get_center()
	# As close as it can be with every corner still in the picture.
	var far := 1.0
	var look := Basis.looking_at(-dir, Vector3.UP)
	var up := tan(deg_to_rad(cam.fov * 0.5)) * 0.94
	var side := up * float(SIZE.x) / float(SIZE.y)
	for i in 8:
		var p := look.inverse() * (box.get_endpoint(i) - mid)
		far = maxf(far, maxf(absf(p.x) / side, absf(p.y) / up) + p.z)
	cam.global_transform = Transform3D(look, mid + dir * far)
	cam.current = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	# What's drawn for the first time can still be missing in the first picture.
	for i in 3:
		await RenderingServer.frame_post_draw
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var im := vp.get_texture().get_image()
	vp.queue_free()
	if im == null or im.is_empty():
		return PackedByteArray()
	var used := im.get_used_rect()
	return im.get_region(used).save_png_to_buffer() if used.has_area() else PackedByteArray()
