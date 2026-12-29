extends Node
# You run faster. Only your own player: everybody's own game moves their own player.

const TIMES := 1.5

var glovebox: Node
var _on := true
var _t := 0.0

func _ready() -> void:
	glovebox.add_switch("running", "Run faster", "One and a half times as fast.", true, func(on: bool) -> void:
		_on = on
		_t = 0.0)

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.3
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") == true or not p.get("sprint_speed") is float or p.get_meta(&"grabbing", false):
			continue
		var now: float = p.get("sprint_speed")
		if not p.has_meta(&"glovebox_run"):
			p.set_meta(&"glovebox_run", now)
		var own: float = p.get_meta(&"glovebox_run")
		var want := own * (TIMES if _on else 1.0)
		# Only between those two: when the game slows you down for dragging something, that's left alone.
		if not is_equal_approx(now, want) and (is_equal_approx(now, own) or is_equal_approx(now, own * TIMES)):
			p.set("sprint_speed", want)
