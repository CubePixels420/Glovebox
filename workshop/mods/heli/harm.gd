extends Node
# What bullets do to it. The engine sits on the roof: after a few hits it smokes, after a few more it's dead. The rotor at the tail is
# what keeps the helicopter from spinning round under the big one, so when either is gone it falls and turns, and nobody can hold it.
# Whoever shoots counts the hits and tells the others. Whoever flies it decides what comes of it.

var engine := AABB(Vector3(-0.62, 2.02, -0.75), Vector3(1.24, 0.75, 2.85))
var tail_at := AABB(Vector3(-0.30, 1.05, 5.55), Vector3(0.95, 2.35, 1.55))
var smoke_at := Vector3(0, 2.45, 1.1)
var over := 2.78             # above this there are only the blades, and between them it goes on
const SMOKES := 5
const DEAD := 12
const TAIL_DEAD := 8

var heli: Node3D
var hits := 0
var tail := 0
var _until := 0
var _cloud: CPUParticles3D

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func dead() -> bool:
	return hits >= DEAD or tail >= TAIL_DEAD

func engine_dead() -> bool:
	return hits >= DEAD

# A bullet that was stopped at `at`, flying in `dir`. It goes through the thin metal over the engine.
func shot(at: Vector3, dir: Vector3) -> void:
	var to := heli.global_transform.orthonormalized().affine_inverse()
	var a := to * at
	var b := a + to.basis * dir.normalized() * (3.5 if a.y > over else 0.7)
	var e: bool = bool(heli.call("has_engine")) and (engine.intersects_segment(a - (b - a) * 0.1, b) != null or engine.has_point(a))
	var t := tail_at.intersects_segment(a - (b - a) * 0.1, b) != null or tail_at.has_point(a)
	if not e and not t:
		return
	_claim()
	if e:
		hits = mini(hits + 1, DEAD)
	else:
		tail = mini(tail + 1, TAIL_DEAD)

func hit_hard(n: int) -> void:
	_claim()
	hits = mini(hits + n, DEAD)

func mend() -> void:
	if hits > 0 or tail > 0:
		_claim()
		hits = 0
		tail = 0

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func _process(_dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree():
		return
	var burnt: bool = heli.get("burnt") == true
	if engine_dead() and heli.get("engine_on") == true and heli.get("_remote") != true:
		heli.set("engine_on", false)
		heli.set("starter", false)
	var smokes := hits >= SMOKES and not burnt
	if smokes and _cloud == null:
		_cloud = heli.get("burning").call("_cloud", false)
		_cloud.position = smoke_at
		_cloud.emission_box_extents = Vector3(0.25, 0.1, 0.5)
		_cloud.amount = 30
	if _cloud:
		_cloud.emitting = smokes
		if smokes:
			_cloud.color = Color(1, 1, 1, 0.45 if hits < DEAD else 1.0)

# ---------- for the save and for the others ----------

func save_data() -> Dictionary:
	return { harm = [hits, tail] } if hits > 0 or tail > 0 else {}

func load_data(d: Dictionary) -> void:
	_take(d.get("harm", []))

func get_net_state() -> Array:
	return [hits, tail]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() >= _until:
		_take(state)

func _take(s: Variant) -> void:
	if s is Array and s.size() == 2 and (s[0] is int or s[0] is float) and (s[1] is int or s[1] is float):
		hits = clampi(int(s[0]), 0, DEAD)
		tail = clampi(int(s[1]), 0, TAIL_DEAD)
