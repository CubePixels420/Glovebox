extends Node3D
# A parachute under every seat, if the parachute mod is there. Click it and it's on your back, click the empty place and it's under
# the seat again. Which ones are there is saved and the same for everybody.

const MOD := ^"/root/Glovebox/parachute"
const LOOK := "res://glovebox/mods/parachute/look.gd"
var under := Vector3(0, -0.305, -0.13)      # from where you sit
const NEAR := 0.16

var heli: Node3D
var there := []
var _packs: Array[Node3D] = []
var _until := 0

class Place extends Node3D:
	var of: Node
	var i := 0
	var vehicle: Node:
		get: return self
	func _enter_tree() -> void:
		add_to_group(&"aim_mesh")
	func aim_t(from: Vector3, way: Vector3, most: float) -> float:
		return of.call("aim", self, from, way, most)
	func can_interact(_by: Node) -> bool:
		return true
	func get_interact_text() -> String:
		return tr("Take the parachute") if of.get("there")[i] else tr("Put the parachute back")
	func use_press(_by: Node) -> void:
		of.call("press", i)

func _enter_tree() -> void:
	if there.is_empty():
		for k in _hips().size():
			there.append(true)
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func _ready() -> void:
	if not FileAccess.file_exists(LOOK):
		return
	var look := load(LOOK) as GDScript
	var hips := _hips()
	var turns: Array = heli.call("turns") if heli.has_method("turns") else []
	for k in hips.size():
		var p: Node3D = look.call("pack", true)
		add_child(p)
		var turn := Basis(Vector3.UP, float(turns[k]) if k < turns.size() else 0.0)
		p.basis = turn
		p.position = (hips[k] as Vector3) + turn * under
		(p.get_child(0) as GeometryInstance3D).visibility_range_end = 18.0
		_packs.append(p)
		var s := Place.new()
		s.of = self
		s.i = k
		s.name = "Chute%d" % k
		s.set_meta(&"attached_to", heli)
		add_child(s)
		s.position = p.position + turn * Vector3(0, 0.0, -0.15)
	_show()

# Where people sit in it. The plane only has the list.
func _hips() -> Array:
	return heli.call("hips") if heli.has_method("hips") else (heli.get("Body") as GDScript).get("HIPS")

func aim(s: Node3D, from: Vector3, way: Vector3, most: float) -> float:
	var mod := get_node_or_null(MOD)
	if mod == null or not is_instance_valid(heli) or not heli.is_inside_tree() or there[s.get("i")] == bool(mod.call("wears")):
		return INF                   # one is enough, and an empty place is only for somebody who has one
	var to := s.global_position - from
	var along := to.dot(way)
	return along if along > 0.05 and along < minf(most + 0.3, 1.9) and (to - way * along).length() < NEAR else INF

func press(i: int) -> void:
	var mod := get_node_or_null(MOD)
	if mod == null:
		return
	_claim()
	there[i] = not there[i]
	mod.call("wear", not there[i])
	_show()

func _show() -> void:
	for k in _packs.size():
		_packs[k].visible = there[k]

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

func save_data() -> Dictionary:
	return { chutes = there.duplicate() } if false in there else {}

func load_data(d: Dictionary) -> void:
	_take(d.get("chutes", []))

func get_net_state() -> Array:
	return there.duplicate()

func apply_net_state(state: Array, _age := 0.0) -> void:
	if Time.get_ticks_msec() >= _until:
		_take(state)

func _take(s: Variant) -> void:
	if s is Array and s.size() == there.size():
		for k in there.size():
			there[k] = s[k] == true
		_show()
