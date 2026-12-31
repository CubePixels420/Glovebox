extends Node
# A switch for every kind of creature. The host decides, the others hear it, because wasps' nests and crows are made on every computer.

const DIR := "res://addons/tld_items/"
const KEY := "glovebox_creatures"
# what: [its scripts, the group the living ones are in, the switch's name, what it says]
const KINDS := {
	"wheelborgs": [["tld_wheelborgs.gd"], &"tld_wheelborg", "Wheelborgs", "Off: the ones around are gone and no new ones come. What's left of dead ones stays."],
	"rabbits": [["tld_rabbits.gd"], &"tld_rabbit", "Rabbits", ""],
	"ratbugs": [["tld_ratbugs.gd"], &"tld_ratbug", "Ratbugs", ""],
	"scorpions": [["tld_scorpions.gd", "tld_scorpion_car.gd"], &"tld_scorpion", "Scorpions", ""],
	"wasps": [["tld_wasps.gd"], &"", "Wasps and their nests", ""],
	"crows": [["tld_crows.gd", "tld_desert_crows.gd"], &"", "Crows", ""],
	"tumbleweeds": [["tld_tumbleweeds.gd"], &"tld_tumbleweed", "Tumbleweeds", ""],
}

var glovebox: Node
var mine := {}               # your switches
var theirs: Variant = null   # the host's, in somebody else's game
var _found := {}             # what: the nodes that make them
var _off := {}               # which of those nodes are switched off, and what they did before
var _by := {}                # script: what

func _ready() -> void:
	for k: String in KINDS:
		mine[k] = true
		_found[k] = []
		for s: String in KINDS[k][0]:
			_by[DIR + s] = k
	for k: String in KINDS:
		var a: Array = KINDS[k]
		glovebox.add_switch("creature_" + k, a[2], a[3] if a[3] != "" else "Off: the ones around are gone and no new ones come.", true, func(on: bool) -> void:
			mine[k] = on
			apply.call_deferred(k)
			_send.call_deferred(), "Creatures")
	get_tree().node_added.connect(_added)
	var net := _net()
	if net:
		net.connect(&"big_message", _heard)
		if net.has_signal(&"players_changed"):
			net.connect(&"players_changed", func() -> void:
				if not _guest():
					theirs = null
				_send.call_deferred())

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _online() -> bool:
	var n := _net()
	return n != null and bool(n.call("is_online"))

func _guest() -> bool:
	return _online() and not bool(_net().call("is_server"))

func wanted(k: String) -> bool:
	if _guest():
		return not theirs is Dictionary or (theirs as Dictionary).get(k, true) == true
	return mine[k]

func _send() -> void:
	if not _online() or _guest():
		return
	for p: int in (_net().get("players") as Dictionary):
		if p != 1:
			_net().call("send_big", p, KEY, mine.duplicate())

func _heard(sender: int, kind: String, value: Variant) -> void:
	if kind != KEY or sender != 1 or not _guest() or not value is Dictionary:
		return
	theirs = {}
	for k: String in KINDS:
		theirs[k] = (value as Dictionary).get(k, true) == true
		apply(k)

func _added(n: Node) -> void:
	var s := n.get_script() as Script
	if s == null or not _by.has(s.resource_path):
		return
	var k: String = _by[s.resource_path]
	_found[k].append(n)
	_later.call_deferred(n, k)

func _later(n: Variant, k: String) -> void:
	if is_instance_valid(n) and not wanted(k):
		_switch(n, k, false)

# ---------- on and off ----------

func apply(k: String) -> void:
	var on := wanted(k)
	_found[k] = _found[k].filter(func(n: Variant) -> bool: return is_instance_valid(n))
	for n: Node in _found[k]:
		_switch(n, k, on)
	if on or _guest():
		return
	var g: StringName = KINDS[k][1]
	for c in get_tree().get_nodes_in_group(g) if g != &"" else []:
		if is_instance_valid(c) and not (c as Node).is_queued_for_deletion() and not _dead(c, k):
			_go(c, k)

static func _dead(c: Node, k: String) -> bool:
	match k:
		"wheelborgs":
			return c.get("_dead") == true
		"ratbugs":
			return c.get("doing") is int and int(c.get("doing")) == 9
		"scorpions":
			return c.get("doing") is int and int(c.get("doing")) == 8
	return false

func _go(c: Node, _k: String) -> void:
	if c.has_method("_go"):
		c.call("_go")
		return
	var e := c.get_node_or_null(^"NetEntity")
	if e and _online():
		_net().call("despawn", int(e.get("net_id")))
	else:
		c.queue_free()

func _switch(n: Node, k: String, on: bool) -> void:
	var id := n.get_instance_id()
	if on:
		if _off.has(id):
			n.process_mode = _off[id]
			_off.erase(id)
			if n is Node3D:
				(n as Node3D).visible = true
		return
	if _off.has(id):
		return
	_off[id] = n.process_mode
	n.process_mode = Node.PROCESS_MODE_DISABLED
	if k == "crows" and n is Node3D:
		(n as Node3D).visible = false
		for p in n.find_children("*", "AudioStreamPlayer3D", true, false):
			(p as AudioStreamPlayer3D).stop()
	if k == "wasps":
		_no_wasps(n)

# Loading a game, or the host's list, puts nests up again.
var _t := 0.0
func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 1.0
	for n: Variant in _found.wasps:
		if is_instance_valid(n) and _off.has((n as Node).get_instance_id()):
			_no_wasps(n)

func _no_wasps(n: Node) -> void:
	for w: int in ((n.get("_wasps") as Dictionary).keys() if n.get("_wasps") is Dictionary else []):
		n.call("_drop", w)
	var nests: Variant = n.get("nests")
	for i: Variant in nests if nests is Dictionary else {}:
		var e: Dictionary = nests[i]
		if is_instance_valid(e.get("node")):
			(e.node as Node).queue_free()
			e.node = null
