extends Node
# A switch, off at first: the pee bar never gets lower than halfway, and it doesn't go down while you pee.

const LEAST := 50.0
const MOST := 88.0           # over that it runs out by itself, at 100 you couldn't stop

var glovebox: Node
var on := false
var _keep := LEAST

func _ready() -> void:
	process_priority = 100
	process_physics_priority = 100       # after the game's own
	glovebox.add_switch("infinite_pee", "Infinite pee", "The pee bar stays at least half full and doesn't go down while you pee. Good for filling tanks too, if engines run on pee.", false, func(v: bool) -> void: on = v)

func _process(_dt: float) -> void:
	_fill()

func _physics_process(_dt: float) -> void:
	_fill()

func _fill() -> void:
	if not on:
		return
	var sc := get_tree().current_scene
	var needs := sc.get_node_or_null(^"Needs") if sc else null
	if needs == null or not "pee" in needs:
		return
	var p := float(needs.get("pee"))
	if needs.get("_peeing") == true:
		_keep = clampf(maxf(_keep, p), LEAST, MOST)
		if p < _keep:
			needs.set("pee", _keep)
	else:
		_keep = clampf(p, LEAST, MOST)
		if p < LEAST:
			needs.set("pee", LEAST)
