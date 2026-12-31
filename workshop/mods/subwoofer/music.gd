extends Node
# Your own songs, and how the others get to hear them. The files stay in your folder. When somebody near a radio doesn't have the song
# that's on, their game asks yours for it piece by piece, over the connection the game already has. It only asks for the next pieces once
# the last ones are there, and slows down as soon as they take longer, so the song never gets in the way of the game. What got lost is
# asked for again. An mp3 starts playing as soon as there's enough of it. It's only kept in memory and gone when they stop playing.

const ASK := "glovebox_song_get"
const PART := "glovebox_song_piece"
const OLD := "glovebox_song_ask"       # how the first version asked, which this one can't answer
const PIECE := 12000         # bytes in one go
const SPEED := 110000.0      # bytes a second at most, and a bit more for every other player who's getting one
const LEAST := 2.0           # pieces on their way to us at once, at least
const WAYS := 7.0             # and at most
const SLOW := 0.35           # seconds longer than usual: the connection is filling up
const BIGGEST := 26 * 1024 * 1024
const KEEP := 7              # songs in memory
const KINDS := ["mp3", "ogg", "wav"]
const READ := "Put your music in this folder: .mp3, .ogg or .wav files.

In the game, sit in a car, turn the radio on, and scroll its tuning knob all the way down. Stop for a moment, then keep scrolling: every step is the next song. Scroll up for the one before, and up past the first one for the normal radio.

Everyone you play with who has Glovebox hears it too. Songs over 25 MB are only for you.
"

var _songs := {}             # id: { stream, kind, meta, bytes, used }
var _paths := {}             # id: file, of our own
var _busy := {}              # id: task
var _done := {}              # id: what a task made
var _coming := {}            # id: what we're getting, see _want
var _out: Array = []         # what the others have asked for: [peer, id, piece]
var _may := 0.0              # bytes we may send now
var _told := {}              # who got what, for the log
var _list: Array = []
var _list_at := -INF

static func folder() -> String:
	if ProjectSettings.get_setting("glovebox/packed", false):      # inside another mod loader it can't write next to itself
		return ProjectSettings.globalize_path("user://glovebox/music")
	var d := OS.get_executable_path().get_base_dir().path_join("glovebox")
	if not DirAccess.dir_exists_absolute(d):
		d = ProjectSettings.globalize_path("res://glovebox")
	return d.path_join("music")

func _ready() -> void:
	if not DirAccess.dir_exists_absolute(folder()):
		DirAccess.make_dir_recursive_absolute(folder())
	var f := folder().path_join("How to use this folder.txt")
	if not FileAccess.file_exists(f) and DirAccess.dir_exists_absolute(folder()):
		var w := FileAccess.open(f, FileAccess.WRITE)
		if w:
			w.store_string(READ)
	var net := _net()
	if net:
		net.connect(&"big_message", _heard)

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func online() -> bool:
	return _net() != null and bool(_net().call("is_online"))

func me() -> int:
	return multiplayer.get_unique_id() if online() else 1

# ---------- our own files ----------

# [id, file, title] of every song in the folder and in the folders in it.
func list() -> Array:
	if Time.get_ticks_msec() / 1000.0 - _list_at < 4.0:
		return _list
	_list_at = Time.get_ticks_msec() / 1000.0
	var files: Array[String] = []
	_gather(folder(), files, 0)
	files.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	_list = files.map(func(f: String) -> Array:
		var id := ("%s|%d" % [f.get_file(), FileAccess.get_modified_time(f)]).md5_text().left(16)
		_paths[id] = f
		return [id, f, f.get_file().get_basename().left(60)])
	return _list

func _gather(d: String, out: Array[String], deep: int) -> void:
	for f in DirAccess.get_files_at(d):
		if f.get_extension().to_lower() in KINDS:
			out.append(d.path_join(f))
	if deep < 5:
		for s in DirAccess.get_directories_at(d):
			_gather(d.path_join(s), out, deep + 1)

# Runs on another thread: reading and packing a long .wav takes a moment.
static func _read(f: String, out: Dictionary) -> void:
	var kind := f.get_extension().to_lower()
	var s: AudioStream = null
	var bytes := PackedByteArray()
	var meta := {}
	if kind == "wav":
		# Packed small, so it can be sent. You hardly hear the difference in a car.
		var w := AudioStreamWAV.load_from_file(f, { "compress/mode": 2, "force/max_rate": true, "force/max_rate_hz": 44100 })
		if w and w.get_length() > 0.1:
			s = w
			bytes = w.data
			meta = { rate = w.mix_rate, stereo = w.stereo, format = w.format }
	else:
		bytes = FileAccess.get_file_as_bytes(f)
		s = _made(kind, bytes, {})
	if s:
		out.merge({ stream = s, kind = kind, meta = meta, bytes = bytes, used = 0 })

static func _made(kind: String, b: PackedByteArray, meta: Dictionary) -> AudioStream:
	if b.size() < 128:
		return null
	var s: AudioStream = null
	match kind:
		"mp3": s = AudioStreamMP3.load_from_buffer(b)
		"ogg": s = AudioStreamOggVorbis.load_from_buffer(b)
		"wav":
			var w := AudioStreamWAV.new()
			w.format = clampi(int(meta.get("format", 0)), 0, 3) as AudioStreamWAV.Format
			w.stereo = bool(meta.get("stereo", false))
			w.mix_rate = clampi(int(meta.get("rate", 44100)), 4000, 96000)
			w.data = b
			s = w
	return s if s and s.get_length() > 0.1 else null

# The song, or null while there isn't enough of it yet. `from` is the player who has it, `at` how far it is.
func song(id: String, from: int, at := 0.0) -> AudioStream:
	if _songs.has(id):
		_songs[id].used = Time.get_ticks_msec()
		return _songs[id].stream
	if _busy.has(id):
		return null
	if _paths.has(id):
		var out := {}
		_done[id] = out
		_busy[id] = WorkerThreadPool.add_task(_read.bind(_paths[id], out))
	elif from != me() and online():
		if not _coming.has(id) or _coming[id].from != from:
			_want(id, from)
		var c: Dictionary = _coming[id]
		c.used = Time.get_ticks_msec()
		# As long as it can, it stays with the piece it's playing.
		if c.use and at < (c.use as AudioStream).get_length() - 1.5:
			return c.use
		c.use = c.early if c.early and at < (c.early as AudioStream).get_length() - 4.0 else null
		return c.use
	return null

func _want(id: String, from: int) -> void:
	_coming[id] = { from = from, n = 0, size = 0, kind = "", meta = {}, bytes = PackedByteArray(), have = 0, parts = {}, asked = {}, ways = LEAST, quick = INF, late = 800.0,
			used = Time.get_ticks_msec(), since = Time.get_ticks_msec(), again = 0, wait = 0, use = null, early = null, built = 0, task = -1, made = {} }

# How far it is, from 0 to 1.
func progress(id: String) -> float:
	return float(_coming[id].have) / maxf(float(_coming[id].n), 1.0) if _coming.has(id) else 0.0

func bad(id: String) -> bool:
	return _songs.has(id) and _songs[id].stream == null

func _keep(id: String, s: Dictionary) -> void:
	s.used = Time.get_ticks_msec()
	_songs[id] = s
	while _songs.size() > KEEP:
		var old := ""
		for k: String in _songs:
			if k != id and (old == "" or int(_songs[k].used) < int(_songs[old].used)):
				old = k
		_songs.erase(old)

func _process(dt: float) -> void:
	for id: String in _busy.keys():
		if WorkerThreadPool.is_task_completed(_busy[id]):
			WorkerThreadPool.wait_for_task_completion(_busy[id])
			_busy.erase(id)
			var d: Dictionary = _done[id]
			_done.erase(id)
			_keep(id, d if d.has("stream") else { stream = null, kind = "", meta = {}, bytes = PackedByteArray(), used = 0 })
	_ask_on()
	_send(dt)

# ---------- getting one ----------

func _ask_on() -> void:
	var ms := Time.get_ticks_msec()
	var busy := false
	for id: String in _coming.keys():
		var c: Dictionary = _coming[id]
		_early(id, c)
		if not _coming.has(id):
			continue
		if ms - int(c.used) > 20000 and c.task < 0 or not online():      # nobody listens to it any more
			_coming.erase(id)
			continue
		if busy or ms - int(c.used) > 1500 or ms < int(c.wait):
			continue
		busy = true                       # one song at a time, the one that's on first
		for i: int in (c.asked as Dictionary).keys():
			if ms - int(c.asked[i]) > clampf(float(c.late) * 2.5, 800.0, 8000.0):
				c.asked.erase(i)          # lost, or very late
				c.again += 1
				c.ways = maxf(LEAST, c.ways * 0.5)
				if c.n == 0 and c.again == 4:
					_say("%s doesn't send the song." % _who(c.from))
					get_node(^"/root/Core").call("toast", "The song from %s doesn't come. One of you has an older Glovebox: close the game and update it." % _who(c.from))
				c.late = minf(c.late * 1.5, 4000.0)
				if c.n == 0:
					c.wait = ms + 1000
		var room := int(c.ways) - (c.asked as Dictionary).size()
		var i: int = c.have
		while room > 0 and (c.n == 0 and i == 0 or i < int(c.n)):
			if not c.asked.has(i) and not c.parts.has(i):
				c.asked[i] = ms
				room -= 1
				_net().call("send_big", c.from, ASK, [id, i])
			i += 1

func _take(sender: int, v: Array) -> void:
	if not (v[0] is String and v[1] is int and v[2] is int and v[3] is String and v[4] is Dictionary and v[5] is PackedByteArray) or not _coming.has(v[0]):
		return
	var id: String = v[0]
	var c: Dictionary = _coming[id]
	var i: int = v[1]
	var n := ceili(v[2] / float(PIECE))
	# Only what we asked for, and never more than a song's worth.
	if c.from != sender or not v[3] in KINDS or v[2] < 1 or v[2] > BIGGEST or i < 0 or i >= n or c.n != 0 and (c.size != v[2] or c.kind != v[3]) or i < c.have or c.parts.has(i) \
			or (v[5] as PackedByteArray).size() != mini(PIECE, v[2] - i * PIECE):
		return
	c.n = n
	c.size = v[2]
	c.kind = v[3]
	c.meta = v[4]
	c.parts[i] = v[5]
	if c.asked.has(i):
		var took := float(Time.get_ticks_msec() - int(c.asked[i]))
		# They come in the order they were asked for, so what was asked for before this one got lost.
		for k: int in (c.asked as Dictionary).keys():
			c.asked.erase(k)
			if k == i:
				break
			c.again += 1
		c.quick = minf(c.quick, maxf(took, 50.0))
		c.late = lerpf(c.late, took, 0.2)
		# As many at once as go through without piling up somewhere on the way.
		c.ways = maxf(LEAST, c.ways * 0.6) if took > float(c.quick) * 1.5 + SLOW * 1000.0 else minf(c.ways + 0.34, WAYS)
	var all: PackedByteArray = c.bytes
	c.bytes = PackedByteArray()
	while c.parts.has(c.have):
		all.append_array(c.parts[c.have])
		c.parts.erase(c.have)
		c.have += 1
	c.bytes = all

# Makes a stream out of what's there, now and then, and out of all of it at the end. On another thread, because that takes a moment.
func _early(id: String, c: Dictionary) -> void:
	if c.task >= 0:
		if not WorkerThreadPool.is_task_completed(c.task):
			return
		WorkerThreadPool.wait_for_task_completion(c.task)
		c.task = -1
		if c.made.get("stream"):
			c.early = c.made.stream
		if c.built == c.n:
			_coming.erase(id)
			_keep(id, { stream = c.made.get("stream"), kind = c.kind, meta = c.meta, bytes = PackedByteArray(), used = 0 })
			_say("Got a song from %s: %.1f MB in %.0f s, %d pieces asked for again." % [_who(c.from), c.size / 1e6, (Time.get_ticks_msec() - int(c.since)) / 1000.0, c.again])
			return
	if c.n == 0 or c.have == c.built:
		return
	if c.have < c.n and (c.kind != "mp3" or c.have < maxi(int(c.built * 1.5), 12)):
		return
	c.built = c.have
	var made := {}
	c.made = made
	c.task = WorkerThreadPool.add_task(_build.bind(c.kind, c.bytes, c.meta, made))

static func _build(kind: String, b: PackedByteArray, meta: Dictionary, out: Dictionary) -> void:
	out["stream"] = _made(kind, b, meta)

# ---------- sending one ----------

func _send(dt: float) -> void:
	var to := {}
	for o: Array in _out:
		to[o[0]] = true
	_may = minf(_may + (SPEED + 50000.0 * clampi(to.size() - 1, 0, 3)) * dt, PIECE * 2.0)
	if _out.is_empty() or _may < PIECE:
		return
	for k in _out.size():
		var o: Array = _out[k]
		if not online() or not (_net().get("players") as Dictionary).has(o[0]):
			_out.remove_at(k)
			return
		var s: Dictionary = _songs.get(o[1], {})
		if s.is_empty():
			song(o[1], me())           # still being read from the disk
			continue
		s.used = Time.get_ticks_msec()
		_out.remove_at(k)
		var b: PackedByteArray = s.bytes
		if s.stream == null or b.size() > BIGGEST or o[2] * PIECE >= b.size():
			return
		_may -= PIECE
		_net().call("send_big", o[0], PART, [o[1], o[2], b.size(), s.kind, s.meta, b.slice(o[2] * PIECE, mini((o[2] + 1) * PIECE, b.size()))])
		var key := "%d %s" % [o[0], o[1]]
		if not _told.has(key):
			_told[key] = true
			_say("Sending a song to %s: %.1f MB." % [_who(o[0]), b.size() / 1e6])
		return

func _heard(sender: int, kind: String, value: Variant) -> void:
	if kind == ASK and value is Array and value.size() == 2 and value[0] is String and value[1] is int:
		if _paths.has(value[0]) and value[1] >= 0 and _out.size() < 64 and not _out.has([sender, value[0], value[1]]):
			_out.append([sender, value[0], value[1]])
	elif kind == OLD and not _told.has("old %d" % sender):
		_told["old %d" % sender] = true
		_say("%s has an older Glovebox and can't hear your songs." % _who(sender))
		get_node(^"/root/Core").call("toast", "%s can't hear your song yet. They need to close the game and update in the Glovebox app." % _who(sender))
	elif kind == PART and value is Array and value.size() == 6:
		_take(sender, value)

func _who(p: int) -> String:
	return str(_net().call("player_name_of", p)) if _net() and _net().has_method("player_name_of") else str(p)

func _say(t: String) -> void:
	var g := get_node_or_null(^"/root/Glovebox")
	if g:
		g.call("say", t)
