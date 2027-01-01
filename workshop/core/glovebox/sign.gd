extends Node
# The name of your game in the list others pick from: other letters, a picture on each side, and the two change places. It's set on the
# Host tab of the multiplayer page, right under the game's own field. People without Glovebox see it too.

const NET_UI := "res://addons/alapok_net/net_ui.gd"
const MOST := 60
# [name, A, a, 0, what's different]. 0: those stay as they are.
const LETTERS := [["Normal", 0, 0, 0], ["Bold", 0x1D5D4, 0x1D5EE, 0x1D7EC], ["Bold, slanted", 0x1D63C, 0x1D656, 0x1D7EC], ["Serif", 0x1D400, 0x1D41A, 0x1D7CE], ["Script", 0x1D4D0, 0x1D4EA, 0x1D7CE], ["Gothic", 0x1D56C, 0x1D586, 0x1D7CE],
	["Double", 0x1D538, 0x1D552, 0x1D7D8, { "C": 0x2102, "H": 0x210D, "N": 0x2115, "P": 0x2119, "Q": 0x211A, "R": 0x211D, "Z": 0x2124 }], ["Typewriter", 0x1D670, 0x1D68A, 0x1D7F6], ["Wide", 0xFF21, 0xFF41, 0xFF10],
	["Circles", 0x24B6, 0x24D0, 0, { "0": 0x24EA, "1": 0x2460, "2": 0x2461, "3": 0x2462, "4": 0x2463, "5": 0x2464, "6": 0x2465, "7": 0x2466, "8": 0x2467, "9": 0x2468 }], ["Squares", 0x1F130, 0x1F130, 0]]
const PICTURES := ["🚁", "🌵", "🚗", "🏁", "🔥", "💀", "⭐", "👑", "🚀", "⚡", "🎮", "🍺"]

var glovebox: Node
var how := { "on": false, "letters": 1, "left": "🚁", "right": "🌵", "swap": true, "every": 2.0 }
var _turned := false
var _t := 0.0
var _check := 0.0
var _was := false            # our name is up, so it has to come down again
var _preview: Label
var _field: LineEdit

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var k: Variant = glovebox.kept("server_name", {})
	if k is Dictionary:
		for key: String in how:
			if typeof((k as Dictionary).get(key)) == typeof(how[key]) or how[key] is float and (k as Dictionary).get(key) is int:
				how[key] = k[key]
	how.letters = clampi(int(how.letters), 0, LETTERS.size() - 1)
	get_tree().node_added.connect(_added)
	for p in get_tree().root.find_children("NetPage", "", true, false):
		_add_to(p)

func _added(n: Node) -> void:
	if n.name == &"NetPage":
		_add_to.call_deferred(n)

static func styled(t: String, kind: int) -> String:
	var l: Array = LETTERS[clampi(kind, 0, LETTERS.size() - 1)]
	var out := ""
	for i in t.length():
		var c := t.unicode_at(i)
		if l.size() > 4 and (l[4] as Dictionary).has(t[i]):
			out += String.chr(l[4][t[i]])
		elif l[1] and c >= 65 and c <= 90:
			out += String.chr(int(l[1]) + c - 65)
		elif l[2] and c >= 97 and c <= 122:
			out += String.chr(int(l[2]) + c - 97)
		elif l[3] and c >= 48 and c <= 57:
			out += String.chr(int(l[3]) + c - 48)
		else:
			out += t[i]
	return out

func plain() -> String:
	var st := get_node_or_null(^"/root/Settings")
	var net := get_node_or_null(^"/root/Net")
	var t := str(st.call("get_value", "net/game_name", "")).strip_edges() if st else ""
	return t if t != "" else str(net.call("game_name")) if net else ""

func full(turned := false) -> String:
	var a := str(how.right if turned else how.left).strip_edges()
	var b := str(how.left if turned else how.right).strip_edges()
	return ("%s %s %s" % [a, styled(plain(), int(how.letters)), b]).strip_edges().substr(0, MOST)

func _process(dt: float) -> void:
	_t += dt
	if _t >= maxf(float(how.every), 1.0):
		_t = 0.0
		_turned = not _turned and bool(how.swap) and bool(how.on)
		_check = 0.0
		_show()
	_check -= dt
	if _check > 0.0:
		return
	_check = 1.0
	var net := get_node_or_null(^"/root/Net")
	if net == null or not (bool(how.on) or _was) or not bool(net.call("is_online")) or not bool(net.call("is_server")):
		return
	_put_up(net, full(_turned) if bool(how.on) else str(net.call("game_name")))
	_was = bool(how.on)

func _put_up(net: Node, t: String) -> void:
	var b: Variant = net.get("backend")
	if not b is Object or not is_instance_valid(b):
		return
	match str((b as Object).get("id")):
		"steam":
			var s: Variant = (b as Object).call("steam") if (b as Object).has_method("steam") else null
			var lobby := int((b as Object).get("lobby_id")) if (b as Object).get("lobby_id") != null else 0
			if s is Object and lobby != 0 and str((s as Object).call("getLobbyData", lobby, "name")) != t:
				(s as Object).call("setLobbyData", lobby, "name", t)
		"lan":
			# On the local network the game writes its own name again before every shout, so we do the shouting.
			var d: Variant = (b as Object).get("discovery")
			if d is Object and is_instance_valid(d) and (d as Object).has_method("_announce") and (d as Object).get("announcing") == true and (d as Object).get("_send_t") != null:
				(d as Object).set("_send_t", 3.0 if bool(how.on) else 0.0)
				if bool(how.on):
					(d as Object).set("game_name", t)
					(d as Object).call("_announce")

# ---------- on the page ----------

func _add_to(page: Node) -> void:
	var form: Variant = page.get("host_form") if is_instance_valid(page) else null
	if not form is VBoxContainer or not is_instance_valid(form) or (form as Node).has_node(^"GloveboxName") or not ResourceLoader.exists(NET_UI):
		return
	var all := VBoxContainer.new()
	all.name = "GloveboxName"
	all.add_theme_constant_override("separation", 6)
	(form as Node).add_child(all)
	(form as Node).move_child(all, mini(1, (form as Node).get_child_count() - 1))
	for e in ((form as Node).get_child(0) as Node).find_children("*", "LineEdit", true, false):
		_field = e as LineEdit
		_field.text_changed.connect(func(_x: String) -> void: _show.call_deferred())
	_fill(all)

func _row(to: Node, t: String) -> Control:
	return (load(NET_UI) as GDScript).call("label_row", to, t)

func _fill(all: VBoxContainer) -> void:
	for c in all.get_children():
		all.remove_child(c)
		c.queue_free()
	var row := _row(all, "Fancy name")
	var on := Button.new()
	on.toggle_mode = true
	on.button_pressed = bool(how.on)
	on.text = "On" if how.on else "Off"
	on.tooltip_text = "Other letters and moving pictures for your game's name in the list. Everybody sees it, also without Glovebox."
	on.toggled.connect(func(v: bool) -> void:
		_pick("on", v)
		_fill(all))
	row.add_child(on)
	_preview = Label.new()
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.clip_text = true
	_preview.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	row.add_child(_preview)
	if not bool(how.on):
		_show()
		return
	row = _row(all, "Letters")
	var o := OptionButton.new()
	for l: Array in LETTERS:
		o.add_item(l[0] if l[1] == 0 else styled(l[0], LETTERS.find(l)))
	o.selected = int(how.letters)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.item_selected.connect(func(i: int) -> void: _pick("letters", i))
	row.add_child(o)
	for side: Array in [["Left", "left"], ["Right", "right"]]:
		row = _row(all, side[0])
		var e := LineEdit.new()
		e.text = str(how[side[1]])
		e.max_length = 8
		e.custom_minimum_size.x = 80
		e.placeholder_text = "None"
		e.tooltip_text = "Any picture or letters. Windows key + . opens the list of pictures."
		e.text_changed.connect(func(t: String) -> void: _pick(side[1], t))
		row.add_child(e)
		var flow := HFlowContainer.new()
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(flow)
		for p: String in PICTURES:
			var b := Button.new()
			b.text = p
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(func() -> void:
				e.text = p
				_pick(side[1], p))
			flow.add_child(b)
	row = _row(all, "Change places")
	var s := Button.new()
	s.toggle_mode = true
	s.button_pressed = bool(how.swap)
	s.text = "On" if how.swap else "Off"
	row.add_child(s)
	var n := HSlider.new()
	n.min_value = 1.0
	n.max_value = 30.0
	n.step = 1.0
	n.value = float(how.every)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	n.tooltip_text = "How long until they change places. Others see it when their list refreshes."
	row.add_child(n)
	var l := Label.new()
	l.text = "%d s" % int(how.every)
	l.custom_minimum_size.x = 50
	row.add_child(l)
	s.toggled.connect(func(v: bool) -> void:
		s.text = "On" if v else "Off"
		_pick("swap", v))
	n.value_changed.connect(func(v: float) -> void:
		l.text = "%d s" % int(v)
		_pick("every", v))
	_show()

func _pick(key: String, v: Variant) -> void:
	how[key] = v
	glovebox.keep("server_name", how)
	_check = 0.0
	_show()

func _show() -> void:
	if is_instance_valid(_preview):
		_preview.text = "   " + full(_turned) if bool(how.on) else ""
