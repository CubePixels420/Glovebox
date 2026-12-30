extends RigidBody3D
# The flat box and the loose speaker. You carry them like anything else, and G or a click puts them down anywhere in a car.
# mod.gd counts what's in which car.

const Look := preload("look.gd")
const Stick := preload("res://addons/tld_items/tld_attachable.gd")
const DIR := "res://glovebox/mods/speakers/"
const GROUP := &"glovebox_speaker"

var kind := "spk_box"        # spk_box or spk
var loaded := 0              # speakers in the box, 0 to 2
var share: Node
var cones: Array[Node3D] = []
var _speakers: Array[Node3D] = []
var _outs: Array[Node3D] = []

func setup_kind(k: String) -> void:
	kind = "spk" if k == "spk" else "spk_box"
	loaded = 2 if k == "spk_box_full" else 0
	name = "CarSpeaker" if kind == "spk" else "SpeakerBox"
	_weigh()
	set_meta(&"kind", k)

func _weigh() -> void:
	mass = 1.6 if kind == "spk" else 4.0 + 1.6 * loaded

func _enter_tree() -> void:
	# A scene made in code only keeps the script, so what it is comes from its name.
	if not has_meta(&"kind"):
		setup_kind(scene_file_path.get_file().get_basename() if scene_file_path != "" else "spk_box_full")
	add_to_group(GROUP)
	if share == null:
		_make()

func _make() -> void:
	share = Share.new()
	add_child(share)
	var a := Stick.new()
	a.name = "Attachable"
	a.set("rigid", true)
	a.set("sits", true)
	add_child(a)
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.5, 0.86) if kind == "spk_box" else Vector2(0.66, 0.80)
	c.depth = 0.85 if kind == "spk_box" else 0.55
	c.use_rotation = true
	c.rotation_degrees = Vector3(14, 0, 0) if kind == "spk_box" else Vector3(0, 25, 0)
	add_child(c)
	var cs := CollisionShape3D.new()
	if kind == "spk":
		var y := CylinderShape3D.new()
		y.radius = 0.084
		y.height = 0.070
		cs.shape = y
		cs.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, -0.024))
	else:
		var b := BoxShape3D.new()
		b.size = Vector3(0.62, 0.30, 0.13)
		cs.shape = b
		cs.position = Vector3(0, 0.15, 0)
	add_child(cs)

func _ready() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	angular_damp = 1.5
	if has_node(^"Model"):
		return
	var m := Node3D.new()
	m.name = "Model"
	add_child(m)
	if kind == "spk":
		Look.add(m, "Spk")
		cones.append(Look.add(m, "SpkCone"))
		return
	Look.add(m, "SpkBox")
	for i in 2:
		var s := Node3D.new()
		s.name = "Speaker%d" % (i + 1)
		s.position = Look.HOLES[i]
		m.add_child(s)
		Look.add(s, "Spk")
		cones.append(Look.add(s, "SpkCone"))
		_speakers.append(s)
		var o := Out.new()
		o.name = "TakeOut%d" % (i + 1)
		o.thing = self
		o.which = i
		add_child(o)
		o.position = Look.HOLES[i] + Vector3(0, 0, 0.012)
		var a := Area3D.new()
		a.name = "Area"
		a.collision_mask = 0
		a.monitoring = false
		var cs := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = Vector3(0.13, 0.13, 0.03)
		cs.shape = b
		a.add_child(cs)
		o.add_child(a)
		_outs.append(o)
	_show()

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: car speaker" if kind == "spk" else "Pick up: empty speaker box" if loaded == 0 else "Pick up: speaker box"

func set_loaded(n: int) -> void:
	n = clampi(n, 0, 2)
	if loaded != n and kind == "spk_box":
		loaded = n
		_weigh()
		_show()

func _show() -> void:
	for i in _speakers.size():
		_speakers[i].visible = loaded > i
		(_outs[i].get_node(^"Area") as Area3D).collision_layer = Layers.INTERACT if loaded > i else 0

# ---------- for the save and for the others ----------

class Share extends Node:
	var _until := 0
	func _init() -> void:
		name = "Share"
	func _enter_tree() -> void:
		add_to_group(&"saveable")
		add_to_group(&"net_sync")
	func mine() -> void:
		_until = Time.get_ticks_msec() + 1500
		var net := get_node_or_null(^"/root/Net")
		if net and bool(net.call("is_online")):
			_set_all.rpc(int(get_parent().get("loaded")))
	@rpc("any_peer", "call_remote", "reliable")
	func _set_all(n: int) -> void:
		_until = Time.get_ticks_msec() + 1000
		get_parent().call("set_loaded", n)
	func save_data() -> Dictionary:
		return { loaded = int(get_parent().get("loaded")) }
	func load_data(d: Dictionary) -> void:
		get_parent().call("set_loaded", int(d.get("loaded", 0)))
	func get_net_state() -> Array:
		return [int(get_parent().get("loaded"))]
	func apply_net_state(s: Array, _age := 0.0) -> void:
		if s.size() == 1 and s[0] is int and Time.get_ticks_msec() > _until:
			get_parent().call("set_loaded", s[0])

# Takes a speaker out of its box.
class Out extends Node3D:
	var thing: Node
	var which := 0
	func use_press(_by: Node) -> void:
		get_node(^"/root/Glovebox/speakers").call("take_out", thing, which)
	func get_interact_text() -> String:
		return "Take the speaker out of the box"
	func can_interact(_by: Node) -> bool:
		return int(thing.get("loaded")) > which
