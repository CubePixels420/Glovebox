extends Node3D
# What makes a car a police car: the bar on the roof, the siren and the cage in the back. The paint is in paint.gd. One copy sits on every car of that model and does
# nothing until it's told to. Shared with the others and saved with the car. It's on the panels themselves,
# and a spray can or a panel that gets worse doesn't take it off.

const Beacon := preload("beacon.gd")
const Roof := preload("roof.gd")
var car: Node3D
var on := false
var siren := false
var bolt := true           # the bolt outside on the rear doors: with it on nobody in the back gets out by himself
var _until := 0
var _built := false
var _t := 0.0
var _bar: Node3D
var beacon: Node3D

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func be(yes: bool, loud: bool) -> void:
	_until = Time.get_ticks_msec() + 900
	for c in get_children():
		if c.has_method("take_control"):
			c.call("take_control")
	on = yes
	siren = loud

func set_bolt(yes: bool) -> void:
	be(on, siren)
	bolt = yes

func get_net_state() -> Array:
	return [on, siren, bolt]

func apply_net_state(s: Array, _age := 0.0) -> void:
	if s.size() >= 2 and Time.get_ticks_msec() >= _until:
		on = s[0] == true
		siren = s[1] == true
		if s.size() > 2:
			bolt = s[2] == true

func save_data() -> Dictionary:
	return { police = true, bolt = bolt } if on else {}

func load_data(d: Dictionary) -> void:
	on = d.get("police") == true
	bolt = d.get("bolt", true) == true
	siren = false

func _process(dt: float) -> void:
	if not on:
		return
	_t -= dt
	if not _built and _t <= 0.0:
		_t = 0.5
		_build()
	if not _built:
		return
static func _file(n: String) -> String:
	return "res://glovebox/mods/police/" + n

# ---------- the look ----------

func _build() -> void:
	var cond: Variant = car.get("_cond")
	if not cond is Dictionary or (cond as Dictionary).is_empty():
		return
	_built = true
	_cage()
	var at: Dictionary = Roof.place(car)
	_light_bar(at.home if not at.is_empty() else Transform3D(Basis(), Vector3(0, 0.9, 0)), at.get("drop", 0.05), at.get("wide", 1.0))

# The partition behind the front seats and the bolt on the rear doors.
func _cage() -> void:
	var c := (load(_file("cage.gd")) as GDScript).new() as Node3D
	c.name = "GloveboxCage"
	c.set("car", car)
	c.set("badge", self)
	car.add_child(c)

func _light_bar(at: Transform3D, drop: float, wide: float) -> void:
	_bar = Node3D.new()
	_bar.name = "Bar"
	_bar.transform = at
	add_child(_bar)
	beacon = Beacon.new()
	beacon.name = "Beacon"
	beacon.scale.x = wide
	_bar.add_child(beacon)
	beacon.make("Classic", 0, drop)
