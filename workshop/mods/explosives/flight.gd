extends Node3D
# A rocket on its way. Everybody sees his own, they all fly the same. Only the one who fired it decides what it hits.

const Item := preload("item.gd")
const Fx := preload("fx.gd")
const START := 32.0
const TOP := 95.0
const PUSH := 95.0
const DROP := 1.6
const LONGEST := 8.0

var mod: Node
var own := false
var by := 0
var skip: Array = []
var dir := Vector3.FORWARD
var carry := Vector3.ZERO      # the car it was fired from
var eye := Vector3.INF
var _v := START
var _fall := 0.0
var _t := 0.0
var _done := false
var _trail: CPUParticles3D

func _ready() -> void:
	name = "Rocket"
	add_to_group(&"glovebox_rocket")
	var m := Item.model("rocket")
	if m:
		add_child(m)
	basis = _facing()
	_trail = Fx.trail()
	add_child(_trail)
	_trail.position = Vector3(0, 0, 0.35)
	_trail.emitting = true
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.62, 0.28)
	l.light_energy = 3.0
	l.omni_range = 9.0
	l.position = Vector3(0, 0, 0.5)
	add_child(l)
	var f := MeshInstance3D.new()
	f.mesh = Fx.flame()
	f.position = Vector3(0, 0, 0.36)
	add_child(f)
	var a := Fx.speaker("fly.ogg", 14.0, 400.0)
	if a:
		(a.stream as AudioStreamOggVorbis).loop = true
		add_child(a)
		a.play()

func _facing() -> Basis:
	return Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)

func _physics_process(dt: float) -> void:
	if _done:
		return
	_t += dt
	_v = minf(_v + PUSH * dt, TOP)
	_fall += DROP * dt
	var from := eye if own and eye.is_finite() else global_position
	eye = Vector3.INF
	var to := global_position + (dir * _v + Vector3.DOWN * _fall + carry * exp(-_t * 1.5)) * dt
	for n: Node in get_tree().get_nodes_in_group(&"glovebox_shield"):       # a partition in a car
		var part: float = n.call("stops_shot", from, to)
		if part < 1.0:
			_end(from.lerp(to, part) - (to - from).normalized() * 0.12)
			return
	var out: Array[RID] = []
	out.assign(skip)
	for i in 6:
		var q := PhysicsRayQueryParameters3D.create(from, to, Layers.WORLD | Layers.PROPS | Layers.VEHICLES | Layers.CHARACTERS, out)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			break
		# Whatever lies loose around you in your own car doesn't set it off.
		if skip.size() > 2 and _t < 0.12 and hit.collider is RigidBody3D and (hit.collider as RigidBody3D).mass < 60.0:
			out.append(hit.rid)
			continue
		_end((hit.position as Vector3) - (to - from).normalized() * 0.12)
		return
	global_position = to
	if _t > LONGEST:
		_end(to)

func _end(at: Vector3) -> void:
	_done = true
	if own:
		mod.call("blast", 1, at, null)
		queue_free()
	else:
		visible = false
		get_tree().create_timer(1.5).timeout.connect(queue_free)
