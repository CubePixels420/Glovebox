extends RigidBody3D
# The box, the loose speaker and the amplifier. You carry them like anything else, and G puts them down anywhere:
# trunk, back seat, truck bed, roof. They stay there and drive along. sound.gd works out what's in which car.

const Look := preload("look.gd")
const Stick := preload("res://addons/tld_items/tld_attachable.gd")
const DIR := "res://glovebox/mods/subwoofer/"
const GROUP := &"glovebox_sub"

var kind := "box"            # box, sub or amp
var loaded := false          # a box with its speaker in it
var gain := 0.5              # of the amplifier
var share: Node
var cone: MeshInstance3D
var at := 0.0                # where its cone is in its swing, 1 is as far out as it can go
var going := 0.0
var speaker: Node3D
var led: Array[MeshInstance3D] = []
var knob: Node3D
var _out: Node3D
var _turned := -1.0

static func scene_of(k: String) -> String:
	return DIR + k + ".tscn"

func setup_kind(k: String) -> void:
	kind = "box" if k.begins_with("box") else k
	loaded = k == "box_sub"
	name = { "box": "SubBox", "box_sub": "SubBox", "sub": "Subwoofer", "amp": "Amplifier" }[k]
	mass = { "box": 14.0, "box_sub": 22.0, "sub": 9.0, "amp": 5.0 }[k]
	set_meta(&"kind", k)

func _enter_tree() -> void:
	# A scene made in code only keeps the script, so what it is comes from its name.
	if not has_meta(&"kind"):
		setup_kind(scene_file_path.get_file().get_basename() if scene_file_path != "" else "box_sub")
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
	c.screen_point = { "box": Vector2(0.5, 0.92), "sub": Vector2(0.66, 0.80), "amp": Vector2(0.62, 0.84) }[kind]
	c.depth = { "box": 1.15, "sub": 0.70, "amp": 0.75 }[kind]
	c.use_rotation = true
	c.rotation_degrees = { "box": Vector3(12, 0, 0), "sub": Vector3(0, 25, 0), "amp": Vector3(48, 0, 0) }[kind]
	add_child(c)
	var cs := CollisionShape3D.new()
	if kind == "sub":
		var y := CylinderShape3D.new()
		y.radius = 0.166
		y.height = 0.19
		cs.shape = y
		cs.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, -0.075))
	else:
		var b := BoxShape3D.new()
		b.size = Vector3(0.80, 0.42, 0.42) if kind == "box" else Vector3(0.55, 0.054, 0.215)
		cs.shape = b
		cs.position = Vector3(0, b.size.y * 0.5, 0)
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
	match kind:
		"box":
			Look.add(m, "Box")
			speaker = Node3D.new()
			speaker.name = "Speaker"
			speaker.position = Look.HOLE
			m.add_child(speaker)
			Look.add(speaker, "Sub")
			cone = Look.add(speaker, "Cone")
			_out = Knob.new()
			_out.name = "TakeOut"
			_out.set("what", "out")
			_area(_out, Vector3(0.13, 0.13, 0.04))
			_out.position = Look.HOLE + Vector3(0, 0, 0.022)
			_show()
		"sub":
			Look.add(m, "Sub")
			cone = Look.add(m, "Cone")
		"amp":
			Look.add(m, "Amp")
			knob = Look.add(m, "Knob", Transform3D(Basis(), Look.KNOB))
			for i in 2:
				var l := Look.add(m, "Led", Transform3D(Basis(), Look.LEDS[i]))
				l.material_override = StandardMaterial3D.new()
				led.append(l)
			var k := Knob.new()
			k.name = "GainKnob"
			k.set("what", "gain")
			_area(k, Vector3(0.05, 0.035, 0.05))
			k.position = Look.KNOB + Vector3(0, 0.012, 0)
			_turn_knob()

func _area(k: Node3D, size: Vector3) -> void:
	k.set("thing", self)
	add_child(k)
	var a := Area3D.new()
	a.name = "Area"
	a.collision_layer = Layers.INTERACT
	a.collision_mask = 0
	a.monitoring = false
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	a.add_child(cs)
	k.add_child(a)

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return { "box": "Pick up: subwoofer box" if loaded else "Pick up: empty subwoofer box", "sub": "Pick up: subwoofer", "amp": "Pick up: amplifier" }[kind]

# How far the cone may go depends on the gain. "beat" is a new bass note, and "hum" is what the music does all the time.
# The note throws the cone out, it swings back in past the middle and settles.
func work(beat: float, hum: float, gain_now: float, dt: float) -> void:
	going += beat * 42.0
	for i in 4:
		going += (-at * 1100.0 - going * 20.0) * dt * 0.25
		at += going * dt * 0.25
	var most := lerpf(0.10, 1.0, smoothstep(0.0, 1.0, gain_now))
	var x := at + hum * 0.30
	Look.Stretch.put(cone, (x / (1.0 + absf(x) * 0.25)) * 1.2 * most)

func rest() -> void:
	at = 0.0
	going = 0.0
	Look.Stretch.put(cone, 0.0)

func set_loaded(on: bool) -> void:
	if loaded != on:
		loaded = on
		mass = 22.0 if on else 14.0
		_show()

func _show() -> void:
	if speaker:
		speaker.visible = loaded
		(_out.get_node(^"Area") as Area3D).collision_layer = Layers.INTERACT if loaded else 0

func set_gain(v: float) -> void:
	gain = clampf(v, 0.0, 1.0)
	_turn_knob()

func _turn_knob() -> void:
	if knob and _turned != gain:
		_turned = gain
		knob.basis = Basis(Vector3.UP, deg_to_rad(225.0 - 270.0 * gain))

func light(on: bool, clip: float) -> void:
	if led.size() < 2:
		return
	_glow(led[0], Color(0.15, 0.45, 1.0) if on else Color(0.05, 0.07, 0.12), 3.5 if on else 0.0)
	_glow(led[1], Color(1.0, 0.12, 0.05) if clip > 0.0 else Color(0.12, 0.04, 0.03), 3.5 * clip)

func _glow(l: MeshInstance3D, c: Color, e: float) -> void:
	var m := l.material_override as StandardMaterial3D
	m.albedo_color = c
	m.emission_enabled = e > 0.0
	m.emission = c
	m.emission_energy_multiplier = e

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
			_set_all.rpc(get_parent().get("loaded"), get_parent().get("gain"))
	@rpc("any_peer", "call_remote", "reliable")
	func _set_all(on: bool, g: float) -> void:
		if is_finite(g):
			_until = Time.get_ticks_msec() + 1000
			get_parent().call("set_loaded", on)
			get_parent().call("set_gain", g)
	func save_data() -> Dictionary:
		return { loaded = get_parent().get("loaded"), gain = snappedf(get_parent().get("gain"), 0.01) }
	func load_data(d: Dictionary) -> void:
		get_parent().call("set_loaded", bool(d.get("loaded", false)))
		get_parent().call("set_gain", float(d.get("gain", 0.5)))
	func get_net_state() -> Array:
		return [get_parent().get("loaded"), snappedf(get_parent().get("gain"), 0.01)]
	func apply_net_state(s: Array, _age := 0.0) -> void:
		if s.size() == 2 and s[0] is bool and Time.get_ticks_msec() > _until:
			get_parent().call("set_loaded", s[0])
			get_parent().call("set_gain", float(s[1]))

# The gain knob turns like the radio's: scroll, or hold and move the mouse. The one on the speaker takes it out of its box.
class Knob extends Node3D:
	var thing: Node
	var what := ""
	func use_press(_by: Node) -> void:
		if what == "out":
			get_node(^"/root/Glovebox/subwoofer").call("take_out", thing)
	func wants_drag() -> bool:
		return what == "gain"
	func takes_wheel() -> bool:
		return what == "gain"
	func use_drag(look: Vector2, _by: Node) -> void:
		if what == "gain":
			_change(float(thing.get("gain")) - look.y * 0.45)
	func use_release(_by: Node, _tap: bool) -> void:
		if what == "gain":
			thing.get("share").call("mine")
	func get_interact_text() -> String:
		return "Take the subwoofer out of the box" if what == "out" else str((load("res://addons/tld_items/tld_controls.gd") as GDScript).call("words", "Gain  ({scroll}, or hold {interact} + mouse)"))
	func get_aim_value() -> String:
		return "Gain: %d%%" % roundi(float(thing.get("gain")) * 100.0) if what == "gain" else ""
	func can_interact(_by: Node) -> bool:
		return what == "gain" or thing.get("loaded") == true
	func _change(v: float) -> void:
		thing.call("set_gain", v)
	func _unhandled_input(event: InputEvent) -> void:
		if what != "gain":
			return
		var s := InputSetup.scroll(event)
		if s == 0 or not Core.mouse_should_be_captured() or not _aimed():
			return
		_change(snappedf(float(thing.get("gain")) + 0.05 * signf(s), 0.05))
		thing.get("share").call("mine")
		get_viewport().set_input_as_handled()
	func _aimed() -> bool:
		for p in get_tree().get_nodes_in_group(&"player"):
			if p.get("remote") == true:
				continue
			var it := p.get_node_or_null(^"Interactor")
			var t: Variant = it.get("target") if it else null
			if t is Node and (t == self or is_ancestor_of(t as Node)):
				return true
		return false
