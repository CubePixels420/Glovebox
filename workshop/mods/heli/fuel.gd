extends Node
# Says when the fuel runs low: a word to the two in front, the lamp in the dash (needles.gd asks for `level`), and a beep in the cabin.

const LOW := [0.20, 0.10, 0.05]
const EVERY := [0.0, 0.0, 4.0, 1.1]      # seconds between two beeps
var each_minute := 1.9     # litres it takes
const BEEP := "res://glovebox/mods/heli/beep.ogg"

var heli: Node3D
var level := 0               # 0: enough, 3: nearly empty
var _said := 0
var _ran := false
var _t := 0.0
var _beep: AudioStreamPlayer3D

func _ready() -> void:
	if FileAccess.file_exists(BEEP):
		_beep = AudioStreamPlayer3D.new()
		_beep.stream = AudioStreamOggVorbis.load_from_file(BEEP)
		_beep.unit_size = 1.2
		_beep.max_distance = 6.0
		_beep.volume_db = -13.0
		if AudioServer.get_bus_index(&"Effects") >= 0:
			_beep.bus = &"Effects"
		add_child(_beep)
		_beep.position = ((heli.call("hips") as Array)[0] as Vector3) + Vector3(0.42, 0.23, -0.68) if heli.has_method("hips") else Vector3(0, 1.25, -2.3)

func _in_front() -> bool:
	var all: Variant = heli.get("occupants")
	for i in 2:
		if all is Array and (all as Array).size() > i and is_instance_valid(all[i]) and all[i].is_in_group(&"player") and all[i].get("remote") != true:
			return true
	return false

func _process(dt: float) -> void:
	if not is_instance_valid(heli) or not heli.is_inside_tree():
		return
	var runs: bool = heli.get("engine_on") == true or heli.get("starting") == true
	var full := float(heli.get("fuel")) / maxf(float(heli.get("fuel_cap")), 1.0)
	level = 0
	if heli.get("burnt") != true:
		for q: float in LOW:
			level += int(full <= q)
	if runs != _ran:
		_ran = runs
		if runs:
			_said = 0        # with little in it he's told when it starts
	if level < _said:
		_said = level
	if runs and level > _said and _in_front():
		_said = level
		var left := maxi(roundi(float(heli.get("fuel")) / each_minute), 1)
		var core := get_node_or_null(^"/root/Core")
		if core and full > 0.0005:
			core.call("toast", tr(["Low fuel. It lasts for about %d minutes.", "Very low fuel. It lasts for about %d minutes. Look for a place to land.", "Land now! The tank is nearly empty."][level - 1]) % ([left] if level < 3 else []))
	_t -= dt
	if _beep and runs and level >= 2 and _t <= 0.0 and heli.get("landed") != true:
		_t = EVERY[level]
		if bool(heli.call("inside")):
			_beep.play()
