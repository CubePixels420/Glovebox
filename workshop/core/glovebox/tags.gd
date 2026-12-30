extends Node
# A few people have a tag of their own in front of their name. The host's game puts it there, by the Steam account and not by the name,
# so nobody gets one by calling themselves that. tags.txt has one line for each: the account, scrambled, then the tag and its color.

const ROUNDS := 20000
var glovebox: Node
var _all := {}               # scrambled account: [tag, color]
var _known := {}             # account: tag, or "" for nobody special
var _t := 0.0

func _ready() -> void:
	for l in FileAccess.get_file_as_string("res://glovebox/tags.txt").replace("\r", "").split("\n"):
		var c := l.split("\t")
		if c.size() == 3 and not l.begins_with("#") and Color.html_is_valid(c[2]):
			_all[c[0]] = ["[%s]" % c[1], Color.html(c[2])]
	set_process(not _all.is_empty())

# Slow on purpose: from what's in the file you can't find out whose account it is.
static func scramble(account: String) -> String:
	var b := ("glovebox tag " + account).to_utf8_buffer()
	for i in ROUNDS:
		var h := HashingContext.new()
		h.start(HashingContext.HASH_SHA256)
		h.update(b)
		b = h.finish()
	return b.hex_encode()

func of(peer: int) -> String:
	var net := get_node_or_null(^"/root/Net")
	var by: Object = net.get("backend") if net else null
	if _all.is_empty() or by == null or not by.has_method("steam"):
		return ""
	var s: Object = by.call("steam")
	var account := str(by.call("peer_address", net, peer)) if peer != multiplayer.get_unique_id() else str(s.call("getSteamID")) if s else ""
	if not account.is_valid_int():
		return ""
	if not _known.has(account):
		_known[account] = str((_all.get(scramble(account), [""]) as Array)[0])
	return _known[account]

# Somebody who just calls himself that.
func bare(n: String) -> String:
	for i in 4:
		for v: Array in _all.values():
			n = n.trim_prefix(str(v[0])).strip_edges()
	return n

# Everybody's own Glovebox looks for itself who's really in the Steam lobby. So the tags are there in every game, whoever hosts it, and
# a host who writes one in front of a wrong name gets nowhere with it.
func _real() -> Dictionary:
	var out := {}
	var net := get_node_or_null(^"/root/Net")
	var by: Object = net.get("backend") if net and bool(net.call("is_online")) else null
	var s: Object = by.call("steam") if by and by.has_method("steam") else null
	if s == null or not "lobby_id" in by or int(by.get("lobby_id")) == 0:
		return out
	var lobby := int(by.get("lobby_id"))
	var looked := false
	for i in mini(int(s.call("getNumLobbyMembers", lobby)), 64):
		var id := int(s.call("getLobbyMemberByIndex", lobby, i))
		var account := str(id)
		if not _known.has(account):
			if looked:
				continue          # one at a time, it takes a moment
			looked = true
			_known[account] = str((_all.get(scramble(account), [""]) as Array)[0])
		if _known[account] != "":
			out[bare(str(s.call("getFriendPersonaName", id)).strip_edges())] = _known[account]
	return out

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.5
	var real := _real()
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		var l := p.get_node_or_null(^"NameTag") as Label3D
		if l == null:
			continue
		var g := "[G] " if l.text.begins_with("[G] ") else ""
		var who := bare(l.text.trim_prefix("[G] "))
		var tag := str(real.get(who, ""))
		var c := Color.WHITE
		for v: Array in _all.values():
			if tag != "" and v[0] == tag:
				c = v[1]
		var text := g + (tag + " " if tag != "" else "") + who
		if l.text != text:
			l.text = text
		if l.modulate != c and (tag != "" or l.has_meta(&"glovebox_tag")):
			l.modulate = c
			l.set_meta(&"glovebox_tag", true)
