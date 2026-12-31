extends "res://glovebox/mods/heli/wear.gd"
# How the plane looks: bare metal with a red stripe most of the time, now and then painted. All of it follows from the number that also
# decides the game's own rust, so everybody sees the same.

const METAL := Color(0.56, 0.57, 0.58)
# [everything, the stripe, the end of one wing]
const LOOKS := [[METAL, Color(0.52, 0.04, 0.03), METAL], [METAL, Color(0.52, 0.04, 0.03), METAL], [METAL, Color(0.52, 0.04, 0.03), Color(0.62, 0.50, 0.12)], [METAL, Color(0.05, 0.12, 0.45), METAL], [METAL, Color(0.08, 0.26, 0.12), Color(0.52, 0.10, 0.05)],
	[Color(0.78, 0.76, 0.70), Color(0.50, 0.05, 0.04), METAL], [Color(0.76, 0.56, 0.08), Color(0.05, 0.05, 0.06), Color(0.76, 0.56, 0.08)], [Color(0.36, 0.52, 0.55), Color(0.80, 0.77, 0.68), METAL], [Color(0.30, 0.31, 0.16), Color(0.12, 0.12, 0.12), METAL]]

static func paint(p: Node3D, kept: bool) -> void:
	var cond: Dictionary = p.get("_cond")
	var seed_: int = p.get("paint_seed")
	if cond.is_empty():
		return
	var all: Dictionary = p.get("sprayed")
	if not all.is_empty() and p.has_meta(&"plane_styled") and int(p.get_meta(&"plane_styled")) != seed_ and p.get_meta(&"plane_colours", {}) == all:
		all.clear()                 # those were ours, from before the real number was known
	if not all.is_empty():
		return
	var c: Array = LOOKS[pick(seed_, "look", LOOKS.size())]
	for piece: String in cond:
		var now := {}
		for s: Array in cond[piece]:
			var k := [BODY, BAND, LOW].find(str(s[2]))
			if k >= 0:
				now[str(s[2])] = c[k]
		if not now.is_empty():
			all[piece] = now
	p.set_meta(&"plane_styled", seed_)
	p.set_meta(&"plane_colours", all.duplicate(true))
	(load("res://addons/tld_items/tld_paintwork.gd") as GDScript).call("show_all", p)

func _smoke(_level: int) -> void:
	pass
