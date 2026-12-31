extends Node
# So everybody in a game sees the same mods. The host's game tells the names of its extra mods to whoever joins. If you don't
# have one of them, you're asked, and Glovebox gets it from its own list on GitHub, checks it, loads it and joins again.
# Only names come from the host, never files: a mod that isn't in that list can't get onto your computer this way.

const REPO := "CubePixels420/Glovebox"
const SETTING := "get_mods"
const KINDS := ["gd", "txt", "cfg", "md", "glb", "png", "jpg", "ogg", "wav", "json"]
const MOST := 60 * 1024 * 1024
const LEFT_OUT := ["hose-mod"]     # not in the packed one, because the TLD Workshop doesn't take it
const PATIENCE := 15.0       # seconds in the world before somebody counts as not having Glovebox
const TAG := "[G] "          # in front of the name of everybody who has it, for everyone to see

var glovebox: Node
var raw := "https://raw.githubusercontent.com/%s/" % REPO
var refs := "https://github.com/%s.git/info/refs?service=git-upload-pack" % REPO
var _always := false
var _told := {}              # players who have had the list, and when. Zero once they answered.
var _said := {}              # players the host has heard about
var _refused := {}           # what you said no to, until you leave
var _busy := false
var has := {}                # players who have Glovebox
var without := {}            # and players who turned out not to
var _policy := 0
var _ask: CanvasLayer
var _note: Label

func _ready() -> void:
	glovebox.add_switch(SETTING, "Get a game's mods when I join it", "When you join a game with mods you don't have, Glovebox downloads them from its own mods without asking first.", false, func(on: bool) -> void: _always = on)
	glovebox.add_choice("without", "People without Glovebox", "They can play along, but they don't see the mods. Tell them: they get a chat message with the link. Keep them out: they get a pop-up with the link instead. Hold them at the start: they sit in a parked car until they come back with Glovebox.", ["Tell them", "Say nothing", "Keep them out", "Hold them at the start"], 0, func(i: int) -> void:
		_policy = i
		_hold_them.call_deferred())
	var net := _net()
	if net == null:
		return
	net.connect(&"players_changed", _players)
	net.connect(&"session_ended", func(_why: String) -> void:
		_told.clear()
		_said.clear()
		has.clear()
		without.clear()
		_close())

func _hold_them() -> void:
	var h := get_node_or_null(^"../Hold")
	if h:
		h.set("on", _policy == 3)

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _hosting() -> bool:
	return _net() != null and bool(_net().call("is_online")) and bool(_net().call("is_server"))

func _toast(t: String) -> void:
	glovebox.say(t)
	get_node(^"/root/Core").call("toast", t)

# { id: [name, version, whether it's an extra mod] } of what runs here. Glovebox's own features come with Glovebox.
func mine() -> Dictionary:
	var out := {}
	for m: Node in glovebox.mods:
		if is_instance_valid(m):
			var t: Dictionary = glovebox.about(str(glovebox.home).path_join("mods").path_join(m.name))
			out[str(m.name)] = [str(t.get("name", m.name)), str(t.get("version", "")), t.get("part", "") != "yes"]
	return out

# ---------- the host ----------

func _players() -> void:
	if not _hosting():
		return
	var net := _net()
	var here: Dictionary = net.get("players")
	for p: int in _told.keys():
		if not here.has(p):
			for d: Dictionary in [_told, _said, has, without]:
				d.erase(p)
	has[1] = true
	var ready: Dictionary = net.get("_ready_peers")
	for p: int in here:
		if p == 1 or has.has(p) or without.has(p):
			continue
		if not _told.has(p) and ready.has(p):
			_told[p] = Time.get_ticks_msec()
		# Again and again until he answers, because he may still be loading the world.
		_list.rpc_id(p, mine())
		if _told.has(p) and Time.get_ticks_msec() - int(_told[p]) > PATIENCE * (2000.0 if _policy == 2 else 1000.0):
			without[p] = true
			_tell(p)
	_tags()

# Somebody without Glovebox: his game can't get the mods, so he hears where they are.
func _tell(p: int) -> void:
	var net := _net()
	var who := bare(str(net.call("player_name_of", p)))
	if _policy == 2:
		_toast("%s doesn't have Glovebox and was sent to get it." % who)
		net.call("kick", p, "This game needs Glovebox (free): github.com/%s" % REPO)
		return
	if _policy == 3:
		_toast("%s doesn't have Glovebox and is held at the start." % who)
		return
	_toast("%s doesn't have Glovebox, so they can't see your mods." % who)
	var chat := get_node_or_null(^"/root/Chat")
	if _policy == 0 and chat and chat.has_method("_line"):
		chat.rpc_id(p, &"_line", "This game has mods. To see them, get Glovebox (free): github.com/%s" % REPO)
		# Chat lines are gone after a few seconds, so once more a minute later.
		await get_tree().create_timer(60.0, true).timeout
		if without.has(p) and _hosting() and (_net().get("players") as Dictionary).has(p):
			chat.rpc_id(p, &"_line", "Glovebox, to see the mods: github.com/%s" % REPO)

static func bare(n: String) -> String:
	while n.begins_with(TAG.strip_edges()):
		n = n.trim_prefix(TAG.strip_edges()).strip_edges()
	return n

# The names come from the host, so a tag he puts in front of one is there for everybody, with or without Glovebox.
func _tags() -> void:
	var net := _net()
	var here: Dictionary = net.get("players")
	var new := false
	for p: int in here:
		var now := str(here[p].get("name", ""))
		var own := ""
		var plain := bare(now)
		if has_node(^"../Tags"):
			plain = get_node(^"../Tags").call("bare", plain)
			own = get_node(^"../Tags").call("of", p)
		var want := (TAG if has.has(p) else "") + (own + " " if own != "" else "") + plain
		if want != now and plain != "":
			here[p]["name"] = want
			new = true
	if new:
		net.call("_send_players")
		glovebox.get_node("ModMenu").call("_redraw")

@rpc("any_peer", "call_remote", "reliable")
func _answer(all: bool) -> void:
	var p := multiplayer.get_remote_sender_id()
	if not _hosting() or not (_net().get("players") as Dictionary).has(p):
		return
	if without.erase(p):
		glovebox.say("%s does have Glovebox, their game just took longer." % bare(str(_net().call("player_name_of", p))))
	if not has.has(p):
		has[p] = true
		_tags()
	if not all and not _said.has(p):
		_said[p] = true
		_toast("%s doesn't have all of your mods yet. Their game is asking them to get the rest." % bare(str(_net().call("player_name_of", p))))

# ---------- the one who joins ----------

@rpc("authority", "call_remote", "reliable")
func _list(theirs: Dictionary) -> void:
	if _hosting() or multiplayer.get_remote_sender_id() != 1:
		return
	var have := mine()
	var need: Array[String] = []
	var older: Array[String] = []
	for id: Variant in theirs:
		if not id is String or need.size() >= 40 or not _fine(id) or not theirs[id] is Array or (theirs[id] as Array).size() < 2:
			continue
		var extra: bool = (theirs[id] as Array).size() < 3 or theirs[id][2] == true
		if glovebox.packed and not have.has(id) and id in LEFT_OUT:
			continue
		if not have.has(id) and extra:
			need.append(id)
		elif not have.has(id) or _less(have[id][1], str(theirs[id][1])):
			var n := str(have[id][0]) if extra else "Glovebox"
			if not older.has(n):
				older.append(n)
	_answer.rpc_id(1, need.is_empty())
	if not older.is_empty() and not _said.has("old"):
		_said["old"] = true
		_toast(("Your %s is older than the host's. Close the game and update Glovebox in the Workshop." if glovebox.packed else "Your %s is older than the host's. Close the game and open Glovebox to update.") % " and ".join(older))
	need = need.filter(func(id: String) -> bool: return not _refused.has(id))
	if need.is_empty() or _busy or _ask:
		return
	if glovebox.packed:           # all in one file, so single mods can't be added
		for id in need:
			_refused[id] = true
		_toast("The host has mods that your Glovebox doesn't have: %s." % ", ".join(need.map(func(id: String) -> String: return str(theirs[id][0]).left(40))))
		return
	if _always:
		_bring(need)
	else:
		_question(need, need.map(func(id: String) -> String: return str(theirs[id][0]).left(40)))

static func _fine(id: String) -> bool:
	return id.length() <= 40 and RegEx.create_from_string("^[a-z0-9]+(-[a-z0-9]+)*$").search(id) != null

static func _less(a: String, b: String) -> bool:
	var x := a.split(".")
	var y := b.split(".")
	for i in maxi(x.size(), y.size()):
		var p := x[i].to_int() if i < x.size() else 0
		var q := y[i].to_int() if i < y.size() else 0
		if p != q:
			return p < q
	return false

func _box(text: String) -> VBoxContainer:
	_close()
	_ask = CanvasLayer.new()
	_ask.layer = 110
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ask.add_child(mid)
	var p := PanelContainer.new()
	mid.add_child(p)
	var room := MarginContainer.new()
	for s: String in ["left", "right", "top", "bottom"]:
		room.add_theme_constant_override("margin_" + s, 22)
	p.add_child(room)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	room.add_child(v)
	_note = Label.new()
	_note.text = text
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.x = 440
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_note)
	add_child(_ask)
	return v

func _close() -> void:
	if _ask:
		_ask.queue_free()
		_ask = null
	get_node(^"/root/Core").call("release_free_mouse", self)

func _question(need: Array[String], names: Array) -> void:
	var v := _box("This game uses mods you don't have: %s.\n\nGet them from Glovebox? You'll join again by yourself when they're in." % ", ".join(names))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	var yes := Button.new()
	yes.name = "Yes"
	yes.text = "Get them and join again"
	yes.pressed.connect(func() -> void:
		_close()
		_bring(need))
	row.add_child(yes)
	var no := Button.new()
	no.name = "No"
	no.text = "Play without them"
	no.pressed.connect(func() -> void:
		for id in need:
			_refused[id] = true
		_close())
	row.add_child(no)
	get_node(^"/root/Core").call("request_free_mouse", self)
	yes.grab_focus.call_deferred()

# ---------- getting them ----------

func _fetch(url: String) -> PackedByteArray:
	var r := HTTPRequest.new()
	r.timeout = 60.0
	r.body_size_limit = MOST
	r.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(r)
	var out := PackedByteArray()
	if r.request(url) == OK:
		var a: Array = await r.request_completed
		if a[0] == HTTPRequest.RESULT_SUCCESS and a[1] == 200:
			out = a[3]
	r.queue_free()
	return out

static func _sum(b: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	if not b.is_empty():
		h.update(b)
	return h.finish().hex_encode()

# The folder on the disk that res://glovebox is.
func _disk() -> String:
	var d := OS.get_executable_path().get_base_dir().path_join("glovebox")
	return d if FileAccess.file_exists(d.path_join("loader.gd")) else ProjectSettings.globalize_path(glovebox.home)

func _bring(need: Array[String]) -> void:
	if _busy:
		return
	_busy = true
	_box("Getting the mods...")
	var why := await _download(need)
	_busy = false
	if why != "":
		_close()
		for id in need:
			_refused[id] = true
		_toast(why)
		return
	var net := _net()
	for id in need:
		if not glovebox.has_node(NodePath(id)):
			glovebox.add_mod(id)
	_note.text = "Got them. Joining again..."
	if not net.call("is_online") or net.call("is_server"):
		_close()
		return
	var to := str(net.call("joined_address"))
	var by: String = net.get("backend").get("id")
	var word := str(net.get("_join_password"))
	await get_tree().create_timer(0.5, true).timeout
	net.call("leave")
	await get_tree().create_timer(1.5, true).timeout
	_close()
	net.call("join", to, by, word)

# Everything is downloaded and checked before anything is written. Says what went wrong, or nothing.
func _download(need: Array[String]) -> String:
	const NO_NET := "Couldn't get the mods. Check your internet connection and join again."
	var at := "main"
	var found := RegEx.create_from_string("([0-9a-f]{40}) refs/heads/main\\n").search((await _fetch(refs)).get_string_from_ascii())
	if found:
		at = found.get_string(1)
	var list := (await _fetch(raw + at + "/workshop/index.txt")).get_string_from_utf8()
	if not list.begins_with("glovebox-workshop\t1"):
		return NO_NET
	var rows := {}
	for l in list.replace("\r", "").split("\n"):
		var c := l.split("\t")
		if c.size() >= 5 and c[0] == "file" and need.has(c[1]):
			(rows.get_or_add(c[1], []) as Array).append(c)
	var here := _disk()
	var ready := {}
	for id in need:
		var off := here.path_join("off").path_join(id)
		if not rows.has(id):
			return "%s isn't one of the Glovebox mods, so ask the host for that mod." % id
		for c: PackedStringArray in rows[id]:
			var rel := c[2]
			if rel.contains("..") or rel.contains(":") or rel.contains("\\") or rel.begins_with("/") or not KINDS.has(rel.get_extension().to_lower()):
				return "%s has a file that isn't allowed, so nothing was changed." % id
			var b := FileAccess.get_file_as_bytes(off.path_join(rel)) if FileAccess.file_exists(off.path_join(rel)) else PackedByteArray()
			if _sum(b) != c[3].to_lower():
				if is_instance_valid(_note):
					_note.text = "Getting %s: %s" % [id, rel.get_file()]
				b = await _fetch(raw + at + "/workshop/mods/" + id + "/" + rel.uri_encode().replace("%2F", "/"))
			if b.is_empty() and c[4].to_int() > 0:
				return NO_NET
			if _sum(b) != c[3].to_lower():
				return "%s didn't arrive in one piece, so nothing was changed. Join again to retry." % id
			ready[here.path_join("mods").path_join(id).path_join(rel)] = b
	for path: String in ready:
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			return "Couldn't save the mods in the game folder. Get them with the Glovebox app instead."
		f.store_buffer(ready[path])
		f.close()
	return ""
