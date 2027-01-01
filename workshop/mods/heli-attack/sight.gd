extends CanvasLayer
# What you see when you aim: a small ring where the rockets or the bullets go, a square round what a missile is after, and what's left.
# Only for the one who aims.

const LONG := 4.0            # seconds the number stays after a change

var of: Node3D
var _t := 0.0
var _label: Label
var _draw_on: Control
var _ring := Vector2.INF
var _square := Rect2()
var _lock := 0.0
var _font_size := 15

func _ready() -> void:
	layer = 4
	_draw_on = Control.new()
	_draw_on.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw_on.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_on.draw.connect(_paint)
	add_child(_draw_on)
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_label.offset_bottom = -64.0
	_label.offset_top = -64.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_label.add_theme_constant_override("outline_size", 5)
	_label.add_theme_font_size_override("font_size", 17)
	add_child(_label)
	visible = false

func tell() -> void:
	_t = LONG

func _process(dt: float) -> void:
	_t = maxf(_t - dt, 0.0)
	var who: Variant = of.call("me") if is_instance_valid(of) else null
	var on: bool = who != null and Core.mouse_should_be_captured() and of.heli.get("burnt") != true
	if visible != on:
		visible = on
	if not on:
		return
	var w: int = of.get("weapon")
	# The guns have a line of their own for what's left, as soon as they fire.
	var theirs: bool = w == 2 and (of.get("guns") as Array).any(func(g: Variant) -> bool: return is_instance_valid(g) and g.get("_layer") is CanvasLayer and (g.get("_layer") as CanvasLayer).visible)
	_label.visible = _t > 0.0 and not theirs
	if _label.visible:
		_label.text = "%s  %d" % [tr(of.NAMES[w]), int(of.call("left", w))]
		_label.modulate.a = minf(_t, 1.0)
	var cam := get_viewport().get_camera_3d()
	_ring = Vector2.INF
	_square = Rect2()
	_lock = of.get("lock")
	if cam:
		if (w == 0 or w == 2 and bool(of.call("free_guns"))) and bool(of.heli.call("inside")):
			var at := _where(cam, w)
			if not cam.is_position_behind(at):
				_ring = cam.unproject_position(at)
		var goal: Variant = of.get("target")
		if w == 1 and is_instance_valid(goal) and goal is Node3D and (goal as Node3D).is_inside_tree():
			var at: Vector3 = of.Missile.middle(goal)
			if not cam.is_position_behind(at):
				var mid := cam.unproject_position(at)
				var side := cam.unproject_position(at + cam.global_basis.x * (2.6 if (goal as Node).is_in_group(&"vehicle") else 1.0))
				var r := clampf(mid.distance_to(side), 15.0, 130.0) * lerpf(2.2, 1.0, clampf(_lock, 0.0, 1.0))
				_square = Rect2(mid - Vector2.ONE * r, Vector2.ONE * r * 2.0)
	_draw_on.queue_redraw()

# Where it goes from here. A rocket sinks a little on its way, and it takes the speed of the helicopter along.
func _where(cam: Camera3D, w: int) -> Vector3:
	var dir: Vector3 = of.call("ahead")
	var heli := of.heli as Node3D
	var from := heli.global_transform * Vector3(0, 1.4, -3.2)
	var space := heli.get_world_3d().direct_space_state
	var out: Array[RID] = []
	out.assign(of.call("_own_rids"))
	if w == 2:
		var to := from + dir * 500.0
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD | Layers.VEHICLES, out))
		return hit.position if not hit.is_empty() else to
	# The same sums as in the explosives mod, in big steps.
	var v := 32.0
	var fall := 0.0
	var t := 0.0
	var carry: Vector3 = of.call("speed")
	for i in 16:
		const STEP := 0.2
		v = minf(v + 95.0 * STEP, 95.0)
		fall += 1.6 * STEP
		t += STEP
		var to := from + (dir * v + Vector3.DOWN * fall + carry * exp(-t * 1.5)) * STEP
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD | Layers.VEHICLES, out))
		if not hit.is_empty():
			return hit.position
		from = to
	return from

func _paint() -> void:
	const SOFT := Color(0.55, 1.0, 0.55, 0.75)
	const DARK := Color(0, 0, 0, 0.35)
	if _ring.is_finite():
		for q: Array in [[DARK, 3.5], [SOFT, 1.5]]:
			_draw_on.draw_arc(_ring, 13.0, 0.0, TAU, 28, q[0], q[1], true)
			for d: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]:
				_draw_on.draw_line(_ring + d * 13.0, _ring + d * 21.0, q[0], q[1], true)
		_draw_on.draw_circle(_ring, 1.6, SOFT)
	if _square.size.x > 0.0:
		var c := Color(1.0, 0.25, 0.15, 0.95) if _lock >= 1.0 else Color(0.55, 1.0, 0.55, 0.8)
		if _lock >= 1.0:
			_draw_on.draw_rect(_square.grow(1.0), DARK, false, 4.0)
			_draw_on.draw_rect(_square, c, false, 2.0)
		else:
			# Only its corners until it has him.
			var s := _square.size.x * 0.28
			for k: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
				var p := _square.position + _square.size * k
				var to := Vector2(1.0 - 2.0 * k.x, 1.0 - 2.0 * k.y) * s
				_draw_on.draw_line(p, p + Vector2(to.x, 0), c, 2.0)
				_draw_on.draw_line(p, p + Vector2(0, to.y), c, 2.0)
