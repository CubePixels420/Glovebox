extends Node
# Hornets die when they get sprayed, with the spray paint as well as with the Jizz-o-nit.
# Every player's game looks after its own spray can and reports hits the way the game does for a fly swat, so everybody sees it.

const REACH := 3.0
const NARROW := 0.10      # how wide the spray is at the nozzle, and how much wider it gets per metre
const WIDER := 0.09
const WALLS := Layers.WORLD | Layers.VEHICLES

var glovebox: Node
var on := true
var _paint: Node
var _clean: Node
var _hit := {}            # hornet -> when it was hit, because the host needs a moment to answer

func _ready() -> void:
	glovebox.add_switch("hornet-spray", "Spray kills hornets", "Spray paint and Jizz-o-nit kill hornets.", true, func(v: bool) -> void: on = v)

func _physics_process(_dt: float) -> void:
	if not on:
		return
	var all := get_tree().get_nodes_in_group(&"tld_wasp")
	if all.is_empty():
		_hit.clear()
		return
	for s: Array in [_painting(), _cleaning()]:
		if not s.is_empty():
			_spray(all, s[0], s[1], s[2])

func _find(was: Node, n: String) -> Node:
	if is_instance_valid(was) and was.is_inside_tree():
		return was
	var scene := get_tree().current_scene
	return scene.get_node_or_null(NodePath(n)) if scene else null

# [where it comes out, which way, how far], or nothing when it isn't spraying.
func _painting() -> Array:
	_paint = _find(_paint, "SprayPaint")
	var mine: Variant = _paint.get("_mine") if _paint else null
	var jet: Variant = (mine as Dictionary).get("fx") if mine is Dictionary else null
	if not is_instance_valid(jet) or jet.get("emitting") != true:
		return []
	var from: Vector3 = jet.get("_want_from")
	var to: Vector3 = jet.get("_want_to")
	return [from, from.direction_to(to), REACH] if from.distance_to(to) > 0.05 else []

func _cleaning() -> Array:
	_clean = _find(_clean, "Cleaning")
	if _clean == null or not _clean.has_method("_tool") or _clean.call("_tool") != "polish":
		return []
	if float(_clean.get("_spray_t")) <= 0.0:
		return []
	var fx: Variant = (_clean.get("_fx") as Dictionary).get("polish")
	if not is_instance_valid(fx) or not fx is CPUParticles3D or (fx as CPUParticles3D).emission_points.is_empty():
		return []
	var p := fx as CPUParticles3D
	return [p.global_transform * p.emission_points[0], (p.global_basis * p.direction).normalized(), REACH]

func _spray(all: Array[Node], from: Vector3, dir: Vector3, far: float) -> void:
	var now := Time.get_ticks_msec()
	for w in all:
		if not w is Node3D or not w.has_method("hurt") or float(w.get("health")) <= 0.0 or now < int(_hit.get(w.get_instance_id(), 0)):
			continue
		var at := (w as Node3D).global_position
		var along := (at - from).dot(dir)
		if along < -0.25 or along > far:
			continue
		var size: float = float(w.call("length")) * 0.5 if w.has_method("length") else 0.03
		if at.distance_to(from + dir * along) > NARROW + WIDER * along + size and not _looked_at(at, size):
			continue
		var wall := get_viewport().get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, at, WALLS))
		if not wall.is_empty() and (wall.position as Vector3).distance_to(at) > 0.06:
			continue
		_hit[w.get_instance_id()] = now + 500
		w.call("hurt", 1.0, dir * 0.6)

# They hover right in front of your face, where the can in your hand sprays past them. Looking at one is enough there.
func _looked_at(at: Vector3, size: float) -> bool:
	for n: Node in [_paint, _clean]:
		var p: Variant = n.get("player") if is_instance_valid(n) else null
		if is_instance_valid(p) and p.has_method("aim_ray"):
			var r: Array = p.call("aim_ray")
			var dir := (r[1] as Vector3).normalized()
			var along := (at - (r[0] as Vector3)).dot(dir)
			return along > 0.1 and along < 1.2 and at.distance_to((r[0] as Vector3) + dir * along) < 0.16 + WIDER * along + size
	return false
