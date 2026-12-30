extends Node3D
# The toilet fills the waste tank under the floor. When that's full nothing more goes in, until somebody goes outside and takes
# the red plug off the drain pipe.

const HOLDS := 20.0          # litres
const POO := 2.0             # litres each
const DRAIN := 1.6           # litres a second
const SND := "res://assets/shared/sounds/"
const SPLASH := "res://assets/water/watersplash1.ogg"

var car: RigidBody3D
var fit: Node3D
var vehicle: Node:           # what the player ends up aiming at
	get: return self

var litres := 0.0
var off := false             # the plug is off
var _until := 0
var _bowl: Vector3
var _cap: Node3D
var _cap_home: Transform3D
var _jet: CPUParticles3D
var _flow: AudioStreamPlayer3D
var _t := 0.0
var _spilt := 0.0
var _went := 0.0             # the player here has just gone, his stuff is on its way
var _poo_was := 0.0
var _told := 0

func _enter_tree() -> void:
	add_to_group(&"aim_mesh")
	add_to_group(&"saveable")
	add_to_group(&"net_sync")

func _ready() -> void:
	_bowl = car.at(0.875, -1.93, 1.40)
	_cap = car.find_child("DrainCap", true, false) as Node3D
	if _cap:
		_cap_home = _cap.transform
		position = car.global_transform.affine_inverse() * _cap.global_position
	fit.notes["ToiletLid"] = tank_text
	_jet = CPUParticles3D.new()
	_jet.amount = 60
	_jet.lifetime = 0.55
	_jet.emitting = false
	_jet.local_coords = false
	_jet.direction = Vector3(1, -0.1, 0)
	_jet.spread = 7.0
	_jet.initial_velocity_min = 0.8
	_jet.initial_velocity_max = 1.3
	_jet.gravity = Vector3(0, -9.8, 0)
	var q := SphereMesh.new()
	q.radius = 0.019
	q.height = 0.044
	q.radial_segments = 8
	q.rings = 4
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.36, 0.26, 0.10)
	m.roughness = 0.25
	q.material = m
	_jet.mesh = q
	add_child(_jet)
	_flow = AudioStreamPlayer3D.new()
	if ResourceLoader.exists(SND + "liquid2.ogg"):
		_flow.stream = load(SND + "liquid2.ogg")
		if _flow.stream is AudioStreamOggVorbis:
			(_flow.stream as AudioStreamOggVorbis).loop = true
	_flow.max_distance = 25.0
	_flow.pitch_scale = 0.8
	add_child(_flow)
	_show()

func tank_text() -> String:
	return "Tank full" if litres >= HOLDS - 0.01 else "Tank %d%%" % roundi(litres / HOLDS * 100.0)

# ---- the plug

func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	var to := global_position - from
	var along := to.dot(dir)
	if along < 0.0 or along > minf(most + 0.12, 2.4) or (car.global_basis.inverse() * -to).x < 0.0:
		return INF
	return along if (to - dir * along).length() < 0.085 else INF

func can_interact(_by: Node) -> bool:
	return true

func get_interact_text() -> String:
	return "Put the drain plug back on" if off else "Take the drain plug off"

func get_aim_value() -> String:
	return tank_text()

func use_press(_by: Node) -> void:
	_claim()
	off = not off
	_play(SND + ("open_can.ogg" if off else "close_can.ogg"))
	_show()

func _show() -> void:
	if _cap:
		# Off, it hangs next to the pipe.
		_cap.transform = _cap_home if not off else Transform3D(Basis(Vector3.BACK, -1.2) * _cap_home.basis, _cap_home.origin + Vector3(0.0, -0.055, 0.095))

func _play(path: String, at := Vector3.ZERO) -> void:
	if not ResourceLoader.exists(path):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = load(path)
	p.max_distance = 20.0
	add_child(p)
	p.position = at
	p.finished.connect(p.queue_free)
	p.play()

func _claim() -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")

# ---- filling and draining

func _pour(l: float, kind := "pee") -> void:
	var pud := get_tree().current_scene.get_node_or_null(^"Puddles") if get_tree().current_scene else null
	if pud and pud.has_method("pour"):
		pud.call("pour", global_position + car.global_basis.x * 0.35, l, kind)

# Something went down the toilet.
func add(l: float) -> void:
	_claim()
	litres = minf(litres + l, HOLDS)
	if litres >= HOLDS - 0.01:
		_say("The toilet tank is full. Take the red drain plug off, under the right side of the RV.")

func _say(t: String) -> void:
	if Time.get_ticks_msec() > _told:
		_told = Time.get_ticks_msec() + 8000
		get_node(^"/root/Core").call("toast", t)

func full() -> bool:
	return litres >= HOLDS - 0.01

func _physics_process(dt: float) -> void:
	# Draining. Everybody sees it, one of them pours the puddle.
	var out := off and litres > 0.0
	if out:
		var l := minf(DRAIN * dt, litres)
		litres -= l
		if car.get("_remote") != true:
			_spilt += l
			if _spilt >= 0.4 or litres <= 0.0:
				_pour(_spilt)
				_spilt = 0.0
	if _jet.emitting != out:
		_jet.emitting = out
		if out and _flow.stream:
			_flow.play()
		else:
			_flow.stop()
	var scene := get_tree().current_scene
	var needs := scene.get_node_or_null(^"Needs") if scene else null
	var me: Variant = needs.get("player") if needs else null
	if not is_instance_valid(me) or not me is Node3D or (me as Node3D).global_position.distance_squared_to(car.global_position) > 100.0:
		return
	var on_it: bool = car.call("seat_of", me) == car.THRONE
	if on_it and not fit.is_on("ToiletLid"):
		fit._move(fit.by_name["ToiletLid"], 1.0)
	var open: bool = on_it or fit.amount("ToiletLid") > 0.4
	_went = maxf(_went - dt, 0.0)
	var poo := float(needs.get("poo"))
	if _poo_was >= 30.0 and poo <= 0.01 and on_it:
		_went = 2.5
	_poo_was = poo
	if needs.get("_peeing") == true and open and (on_it or _aims_in(me)):
		if full():
			_say("The toilet tank is full. Take the red drain plug off, under the right side of the RV.")
		else:
			needs.set("_pee_l", 0.0)      # not on the floor
			_claim()
			litres = minf(litres + 0.28 * dt, HOLDS)
	_t -= dt
	if _t <= 0.0:
		_t = 0.1
		_look_for_it(open)

# Standing in front of it.
func _aims_in(me: Node3D) -> bool:
	var l := car.to_local(me.global_position + -me.global_basis.z * 0.7)
	return Vector2(l.x - _bowl.x, l.z - _bowl.z).length() < 0.6

func _look_for_it(open: bool) -> void:
	if not open:
		return
	for t: Node in get_tree().get_nodes_in_group(&"tld_turd"):
		if t.is_queued_for_deletion() or t.has_meta(&"flushed") or t.has_meta(&"carried_by"):
			continue
		var l := car.to_local((t as Node3D).global_position) - _bowl
		var flat := Vector2(l.x, l.z).length()
		var here := _went > 0.0 and flat < 1.1 and absf(l.y) < 1.4
		if not here and (flat > 0.30 or l.y < -0.12 or l.y > 0.35):
			continue
		if full():
			_say("The toilet tank is full. Take the red drain plug off, under the right side of the RV.")
			return
		t.set_meta(&"flushed", true)
		var net := get_node_or_null(^"/root/Net")
		var ent := t.get_node_or_null(^"NetEntity")
		if net and net.call("is_online") and ent:
			net.call("request_despawn", ent.get("net_id"), true)
		else:
			t.queue_free()
		_went = 0.0
		_play(SPLASH, _bowl - position)
		add(POO)

# ---- saving and playing together

func save_data() -> Dictionary:
	return { litres = snappedf(litres, 0.01), off = off }

func load_data(d: Dictionary) -> void:
	litres = clampf(float(d.get("litres", 0.0)), 0.0, HOLDS)
	off = bool(d.get("off", false))
	_show()

func get_net_state() -> Array:
	return [snappedf(litres, 0.1), off]

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() < 2 or Time.get_ticks_msec() < _until:
		return
	litres = clampf(float(state[0]), 0.0, HOLDS)
	if off != bool(state[1]):
		off = bool(state[1])
		_play(SND + ("open_can.ogg" if off else "close_can.ogg"))
		_show()

func use_release(_by: Node, _tap: bool) -> void:
	pass
