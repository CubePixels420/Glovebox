extends RigidBody3D
# A big tank to fill NOS bottles from. Hold it, look at a bottle and keep the left mouse button down. It's good for three.

const Look := preload("look.gd")
const SCENE := "res://glovebox/mods/nos/tank.tscn"
const HOLDS := 3.0           # bottles
const TIME := 7.0            # seconds for a whole one
const REACH := 2.4

var left := 1.0
var _noise: AudioStreamPlayer3D
var _acc := 0.0
var _told := 0.0
var _net := 0                # until when somebody else says it's running

func _init() -> void:
	name = "NosTank"
	mass = 14.0
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.74, 1.02)
	c.depth = 0.75
	c.use_rotation = true
	c.rotation_degrees = Vector3(0, 25, 0)
	add_child(c)
	for s: Array in [[0.10, 0.49, 0.245], [0.04, 0.10, 0.54]]:
		var cs := CollisionShape3D.new()
		var y := CylinderShape3D.new()
		y.radius = s[0]
		y.height = s[1]
		cs.shape = y
		cs.position = Vector3(0, s[2], 0)
		add_child(cs)
	add_child(Share.new())

func _ready() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.20, 0)
	angular_damp = 1.2
	if not has_node(^"Model"):
		var m := Node3D.new()
		m.name = "Model"
		add_child(m)
		Look.add(m, "Tank")

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: nitrous refill tank (%d%%)" % roundi(left * 100.0)

func _holder() -> Node3D:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") == true:
			continue
		var it := p.get_node_or_null(^"Interactor")
		if it and is_same(it.get("held"), self):
			return p as Node3D
	return null

# The bottle in front of you: in a car (its rig), or lying about (the part).
func _aimed(who: Node3D) -> Node:
	var ray: Array = who.call("aim_ray")
	var from: Vector3 = ray[0]
	var dir := (ray[1] as Vector3).normalized()
	var best: Node = null
	var near := 0.30
	for r: Node in get_tree().get_nodes_in_group(&"glovebox_nos"):
		var at := Vector3.INF
		if r is VehiclePart:
			at = (r as Node3D).to_global(Vector3(0, 0.1, 0))
		elif r.get("mount") != null and (r.get("mount") as VehicleMount).mounted:
			at = (r.get("mount") as Node3D).to_global(Vector3(0, 0.1, 0) * float((r.get("mount") as Node).get("small")))
		if at == Vector3.INF:
			continue
		var along := (at - from).dot(dir)
		var off := at.distance_to(from + dir * along)
		if along > 0.0 and along < REACH and off < near:
			near = off
			best = r
	return best

func _physics_process(dt: float) -> void:
	var who := _holder()
	if who == null:
		_sound(Time.get_ticks_msec() < _net)
		return
	var scene := get_tree().current_scene
	var hands := scene.get_node_or_null(^"Hands") if scene else null
	var press: bool = hands != null and hands.get("lmb") == true
	var b := _aimed(who)
	var on := false
	_told -= dt
	if b:
		var full: float = b.call("fill") if b.has_method("fill") else float(load("res://glovebox/mods/nos/place.gd").fill_of(str((b.get("data") as Dictionary).get("source", ""))))
		if press and left <= 0.0:
			if _told <= 0.0:
				_told = 3.0
				get_node(^"/root/Core").call("toast", "The refill tank is empty.")
		elif press and full < 1.0:
			on = true
			var much := minf(minf(dt / TIME, 1.0 - full), left * HOLDS)
			left = maxf(left - much / HOLDS, 0.0)
			_acc += much
			if _acc > 0.03 or full + _acc >= 0.999 or left <= 0.0:
				_give(b, _acc)
				_acc = 0.0
		var mod := get_node_or_null(^"/root/Glovebox/nos")
		if mod:
			mod.call("hint", "Bottle %d%%, tank %d%%. Hold the left mouse button to fill." % [roundi(minf(full + _acc, 1.0) * 100.0), roundi(left * 100.0)] if full < 0.999 else "The bottle is full.")
	_sound(on)
	if on:
		for c in get_children():
			if c.has_method("busy"):
				c.call("busy")

func _give(b: Node, much: float) -> void:
	if b.has_method("pour"):
		b.call("pour", much)
	else:
		get_node(^"/root/Glovebox/nos").call("pour_into", b, much)

func _sound(on: bool) -> void:
	if on and not is_instance_valid(_noise):
		_noise = AudioStreamPlayer3D.new()
		_noise.stream = Look.sound("flow.ogg", true)
		_noise.unit_size = 4.0
		_noise.pitch_scale = 0.8
		add_child(_noise)
	if is_instance_valid(_noise) and _noise.playing != on:
		_noise.playing = on

# How much is left, for the save and for the others.
class Share extends Node:
	var _busy := 0
	func _init() -> void:
		name = "Share"
	func _enter_tree() -> void:
		add_to_group(&"saveable")
		add_to_group(&"net_sync")
	func busy() -> void:
		_busy = Time.get_ticks_msec() + 300
		for c in get_children():
			if c.has_method("take_control"):
				c.call("take_control")
	func save_data() -> Dictionary:
		return { left = snappedf(get_parent().get("left"), 0.001) }
	func load_data(d: Dictionary) -> void:
		get_parent().set("left", clampf(float(d.get("left", 1.0)), 0.0, 1.0))
	func get_net_state() -> Array:
		var on := Time.get_ticks_msec() < _busy
		return [snappedf(get_parent().get("left"), 0.005), on, Time.get_ticks_msec() / 200 if on else 0]
	func apply_net_state(state: Array, _age := 0.0) -> void:
		if state.size() < 2 or Time.get_ticks_msec() < _busy:
			return
		get_parent().set("left", clampf(float(state[0]), 0.0, 1.0))
		if state[1] == true:
			get_parent().set("_net", Time.get_ticks_msec() + 800)
