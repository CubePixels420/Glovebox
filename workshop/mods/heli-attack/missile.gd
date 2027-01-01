extends Node3D
# A guided missile on its way. It drops off the rail, lights, and turns after its target as fast as it can, which isn't very fast.
# Everybody sees his own. Only the one who launched it decides what it hits, the others only see it end.

const FX := "res://glovebox/mods/explosives/fx.gd"
const DROPS := 0.30          # seconds before it lights
const LOW := 0.06            # with the ground close under it
const TOP := 125.0           # m/s
const PUSH := 95.0
const TURNS := 1.75          # rad/s at the most
const LONGEST := 11.0
const NEAR := 3.2            # metres. Going past this close, it goes off

var mod: Node                # the explosives mod
var ship: Node3D
var own := false
var by := -1                 # not a number a player has, so the explosives mod leaves it to us
var skip: Array = []
var goal: Node3D
var v := Vector3.ZERO
var look: Node3D
var drops := DROPS
var _t := 0.0
var _done := false
var _last := INF
var _lit := false
var _was := Vector3.INF      # where the target was, to see how fast it goes
signal ended

func _ready() -> void:
	name = "Missile"
	add_to_group(&"glovebox_rocket")
	if look:
		add_child(look)

func _light() -> void:
	_lit = true
	var fx := load(FX) as GDScript if FileAccess.file_exists(FX) else null
	if fx == null:
		return
	var trail: Node = fx.call("trail")
	add_child(trail)
	trail.set("position", Vector3(0, 0, 0.95))
	trail.set("emitting", true)
	var f := MeshInstance3D.new()
	f.mesh = fx.call("flame")
	f.position = Vector3(0, 0, 0.82)
	f.scale = Vector3.ONE * 1.5
	add_child(f)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.62, 0.28)
	l.light_energy = 3.0
	l.omni_range = 9.0
	l.position = Vector3(0, 0, 1.0)
	add_child(l)
	var a: Variant = fx.call("speaker", "fly.ogg", 16.0, 500.0)
	if a is AudioStreamPlayer3D:
		if (a as AudioStreamPlayer3D).stream is AudioStreamOggVorbis:
			((a as AudioStreamPlayer3D).stream as AudioStreamOggVorbis).loop = true
		add_child(a)
		(a as AudioStreamPlayer3D).play()
	fx.call("launch", get_tree().current_scene, global_position, -global_basis.z)

# The middle of what it's after.
static func middle(n: Node3D) -> Vector3:
	if n.is_in_group(&"vehicle"):
		var b: Variant = n.get("_body_box")
		return n.global_transform * (b as AABB).get_center() if b is AABB and (b as AABB).has_volume() else n.global_position
	return n.global_position + Vector3.UP * (0.9 if n is CharacterBody3D else 0.15)

static func there(n: Variant) -> bool:
	return is_instance_valid(n) and n is Node3D and (n as Node3D).is_inside_tree() and not (n as Node3D).is_queued_for_deletion() and (n as Node3D).is_visible_in_tree()

func _physics_process(dt: float) -> void:
	if _done or dt <= 0.0:
		return
	_t += dt
	var dir := -global_basis.z
	if _t < drops:
		v += Vector3.DOWN * 9.0 * dt
	else:
		if not _lit:
			_light()
		var fast := minf(maxf(v.dot(dir), 12.0) + PUSH * dt, TOP)
		if there(goal):
			var at := middle(goal)
			var goes := (at - _was) / dt if _was.is_finite() else Vector3.ZERO
			_was = at
			if goes.length() > 120.0:            # the world was moved, or it was
				goes = Vector3.ZERO
			var far := global_position.distance_to(at)
			var to := at + goes * minf(far / maxf(fast, 30.0), 2.0) - global_position
			if to.length() > 0.1:
				var off := dir.angle_to(to)
				if off > 0.0001:
					dir = dir.slerp(to.normalized(), minf(TURNS * clampf((_t - drops) * 3.0, 0.15, 1.0) * dt / off, 1.0)).normalized()
			if own and far < NEAR and far > _last:
				_end(global_position)
				return
			_last = far
		else:
			_was = Vector3.INF
			_last = INF
		# The air turns what's left of the old way into the new one.
		v = dir * fast + (v - dir * v.dot(dir)) * exp(-dt * 7.0)
		if absf(dir.y) < 0.995:
			global_basis = Basis.looking_at(dir, Vector3.UP)
	var from := global_position
	var to := from + v * dt
	if _t > 0.15:
		var out: Array[RID] = []
		out.assign(skip)
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to + v.normalized() * 0.5, Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CHARACTERS, out))
		if not hit.is_empty():
			_end((hit.position as Vector3) - v.normalized() * 0.15)
			return
	global_position = to
	if _t > LONGEST:
		_end(to)

func _end(at: Vector3) -> void:
	if _done:
		return
	_done = true
	visible = false
	set_physics_process(false)
	for c in get_children():
		if c is AudioStreamPlayer3D:
			(c as AudioStreamPlayer3D).stop()
	if own:
		if is_instance_valid(mod):
			mod.call("blast", 1, at, null)
		ended.emit()
	queue_free()
