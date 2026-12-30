extends Node
# Glovebox in other languages. Everything Glovebox and its mods show is written in English. The words for another language are in
# a text file beside this one, English first, then a tab, then the translation. %s and %d stand for anything, and that part gets
# looked up too. What isn't in the file stays English, so a mod needs nothing for this.

const DOMAIN := &"glovebox"
const FILES := { "ru": "ru.txt" }
const HUD := "tld_hud.gd"

var glovebox: Node
var now := ""                # "" is English
var _words := {}             # language: Words
var _hud: Node
var _look := 0.0

static var _self: Node

# For text that's drawn by hand, and for looking for things by their name.
static func say(text: String) -> String:
	return _self.call("read", text) if is_instance_valid(_self) else text

func _enter_tree() -> void:
	_self = self

func _ready() -> void:
	process_priority = 1000      # after the game has put its lines on the screen
	process_mode = Node.PROCESS_MODE_ALWAYS
	glovebox.set_translation_domain(DOMAIN)
	for n: Node in _overlays():
		n.set_translation_domain(DOMAIN)
	get_tree().node_added.connect(_added)
	glovebox.add_choice("language", "Language", "Language of Glovebox and its mods. Auto takes the one of your computer. The game itself stays English.", ["Auto", "English", "Русский"], 0, pick)

func pick(n: int) -> void:
	var want: String = OS.get_locale_language() if n == 0 else ["", "en", "ru"][clampi(n, 0, 2)]
	now = want if FILES.has(want) else ""
	if now != "" and not _words.has(now):
		var w := Words.new()
		w.locale = now
		if not w.read_file((get_script() as Script).resource_path.get_base_dir().path_join(FILES[now])):
			now = ""
		else:
			_words[now] = w
			TranslationServer.get_or_add_domain(DOMAIN).add_translation(w)
	TranslationServer.get_or_add_domain(DOMAIN).set_locale_override(now if now != "" else "en")
	get_tree().root.propagate_notification(NOTIFICATION_TRANSLATION_CHANGED)

func read(text: String) -> String:
	return (_words[now] as Words).find(text) if now != "" and text != "" else text

# ---------- what isn't inside Glovebox's own part of the game ----------

# The lines at the top of the screen: toasts and alerts.
func _overlays() -> Array:
	return get_node(^"/root/Core").find_children("*", "CanvasLayer", true, false) if has_node(^"/root/Core") else []

func _added(n: Node) -> void:
	if n is Label3D:
		n.set_translation_domain(DOMAIN)
	elif n is HBoxContainer and "def" in n and n.get("def") is Object and "key" in n.get("def") and str(n.get("def").key).begins_with("glovebox/"):
		n.set_translation_domain(DOMAIN)
		_heading.call_deferred(n)

# The heading above a setting is made by the game.
func _heading(row: Node) -> void:
	if not is_instance_valid(row) or row.get_parent() == null:
		return
	for i in range(row.get_index() - 1, -1, -1):
		var l := row.get_parent().get_child(i)
		if l is Label:
			l.set_translation_domain(DOMAIN)
			return

# The lines with keys in the corner. The game draws those itself.
func _process(dt: float) -> void:
	if now == "":
		return
	_look -= dt
	if not is_instance_valid(_hud):
		if _look > 0.0:
			return
		_look = 1.0
		var sc := get_tree().current_scene
		for n: Node in (sc.get_children() if sc else []):
			if n.get_script() and (n.get_script() as Script).resource_path.ends_with(HUD) and "_tips" in n and "_view" in n:
				_hud = n
		if not is_instance_valid(_hud):
			return
	var tips: PackedStringArray = _hud.get("_tips")
	var other := false
	for i in tips.size():
		var t := read(tips[i])
		if t != tips[i]:
			tips[i] = t
			other = true
	if other:
		_hud.set("_tips", tips)

# ---------- the words ----------

class Words extends Translation:
	var exact := {}
	var forms: Array = []        # [RegEx, translation], for the ones with %s
	var _seen := {}              # what was looked up before
	static var _key: RegEx
	static var _end: RegEx

	func read_file(path: String) -> bool:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return false
		for line in f.get_as_text().split("\n"):
			line = line.trim_suffix("\r")
			var at := line.find("\t")
			if at < 1 or line.begins_with("#"):
				continue
			var a := line.left(at).replace("\\n", "\n")
			var b := line.substr(at + 1).strip_edges(true, false).replace("\\n", "\n")
			if a.contains("%s") or a.contains("%d"):
				var r := RegEx.create_from_string("(?s)^" + _plain(a).replace("%s", "(.+?)").replace("%d", "(-?[0-9]+)") + "$")
				forms.append([r, b])
				continue
			exact[a] = b
			# Long texts are often put together from sentences, so each one counts by itself as well.
			var x := _sentences(a)
			var y := _sentences(b)
			if x.size() > 1 and x.size() == y.size():
				for i in x.size():
					if not exact.has(x[i]):
						exact[x[i]] = y[i]
		return true

	static func _plain(t: String) -> String:
		for c in "\\.+*?()[]{}|^$":
			t = t.replace(c, "\\" + c)
		return t

	static func _sentences(t: String) -> PackedStringArray:
		if _end == null:
			_end = RegEx.create_from_string("(?<=[.!?])\\s+")
		return _end.sub(t, "\u0001", true).strip_edges().split("\u0001", false)

	func _get_message(text: StringName, _context: StringName) -> StringName:
		return find(text)

	func find(text: String) -> String:
		if exact.has(text):
			return exact[text]
		if _seen.has(text):
			return _seen[text]
		if text.length() < 2 or text.length() > 3000:
			return text
		if _seen.size() > 600:
			_seen.clear()
		var out := _work_out(text)
		_seen[text] = out
		return out

	func _work_out(text: String) -> String:
		if _key == null:
			_key = RegEx.create_from_string("^((?:\\[[^\\]]+\\][ /+]*)+)(.+)$")
		var k := _key.search(text)
		if k and not text.begins_with("[G]"):
			var rest := find(k.get_string(2))
			return k.get_string(1) + rest if rest != k.get_string(2) else text
		for form: Array in forms:
			var m := (form[0] as RegEx).search(text)
			if m == null:
				continue
			var out := str(form[1])
			for i in range(1, m.get_group_count() + 1):
				var at := out.find("%s") if out.find("%d") < 0 else out.find("%d") if out.find("%s") < 0 else mini(out.find("%s"), out.find("%d"))
				if at >= 0:
					out = out.left(at) + find(m.get_string(i)) + out.substr(at + 2)
			return out
		var bare := text.strip_edges()
		if bare != text and bare != "":
			var b := find(bare)
			return text.replace(bare, b) if b != bare else text
		if text.contains("\n"):
			var any := false
			var lines := PackedStringArray()
			for l in text.split("\n"):
				lines.append(find(l) if l != "" else l)
				any = any or lines[-1] != l
			return "\n".join(lines) if any else text
		var parts := _sentences(text)
		if parts.size() < 2:
			return text
		var done := 0
		for i in parts.size():
			var p := find(parts[i])
			done += int(p != parts[i])
			parts[i] = p
		return " ".join(parts) if done * 2 >= parts.size() else text
