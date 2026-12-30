extends Node
# Your own songs, and how the others get to hear them. The files stay in your folder. When somebody near a radio doesn't have the song
# that's on, their game asks yours for it, and yours sends it bit by bit over the connection the game already has. It's only kept in
# memory there and gone when they stop playing.

const ASK := "glovebox_song_ask"
const PART := "glovebox_song_part"
const PIECE := 40000         # bytes in one go
const EVERY := 0.2           # seconds between two of them: 200 kB/s for everybody together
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
var _asked := {}             # id: when
var _coming := {}            # id: { from, n, got, kind, meta, parts }
var _out: Array = []         # what still has to be sent: [peer, id, piece]
var _t := 0.0
var _list: Array = []
var _list_at := -INF

static func folder() -> String:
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

# The song, or null while it's still on its way. `from` is the player who has it.
func song(id: String, from: int) -> AudioStream:
	if _songs.has(id):
		_songs[id].used = Time.get_ticks_msec()
		return _songs[id].stream
	if _busy.has(id):
		return null
	if _paths.has(id):
		var out := {}
		_done[id] = out
		_busy[id] = WorkerThreadPool.add_task(_read.bind(_paths[id], out))
	elif from != me() and online() and Time.get_ticks_msec() > int(_asked.get(id, 0)) and (not _coming.has(id) or Time.get_ticks_msec() - int(_coming[id].get("last", 0)) > 15000):
		_asked[id] = Time.get_ticks_msec() + 15000
		_coming.erase(id)
		_net().call("send_big", from, ASK, id)
	return null

# How far it is, from 0 to 1.
func progress(id: String) -> float:
	return float(_coming[id].got) / maxf(float(_coming[id].n), 1.0) if _coming.has(id) else 0.0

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
	_t -= dt
	if _t <= 0.0 and not _out.is_empty():
		_t = EVERY
		var o: Array = _out.pop_front()
		var s: Dictionary = _songs.get(o[1], {})
		if not online() or s.is_empty() or s.stream == null or not (_net().get("players") as Dictionary).has(o[0]):
			return
		var b: PackedByteArray = s.bytes
		var n := ceili(b.size() / float(PIECE))
		_net().call("send_big", o[0], PART, [o[1], o[2], n, s.kind, s.meta, b.slice(o[2] * PIECE, mini((o[2] + 1) * PIECE, b.size()))])
		if o[2] + 1 < n:
			_out.append([o[0], o[1], o[2] + 1])       # at the back, so everybody gets some

# ---------- between players ----------

func _heard(sender: int, kind: String, value: Variant) -> void:
	if kind == ASK and value is String:
		var id := value as String
		if not _paths.has(id) or _out.any(func(o: Array) -> bool: return o[0] == sender and o[1] == id) or _out.size() > 24:
			return
		if not _songs.has(id):
			song(id, me())
			for i in 200:
				await get_tree().create_timer(0.1).timeout
				if _songs.has(id):
					break
		if _songs.has(id) and _songs[id].stream != null and (_songs[id].bytes as PackedByteArray).size() <= BIGGEST:
			_out.append([sender, id, 0])
	elif kind == PART and value is Array and value.size() == 6:
		_take(sender, value)

func _take(sender: int, v: Array) -> void:
	if not (v[0] is String and v[1] is int and v[2] is int and v[3] is String and v[4] is Dictionary and v[5] is PackedByteArray):
		return
	var id: String = v[0]
	# Only what we asked for, only in order, and never more than a song's worth.
	if not _asked.has(id) or _songs.has(id) or not v[3] in KINDS or v[2] < 1 or v[2] * PIECE > BIGGEST + PIECE or v[1] < 0 or v[1] >= v[2] or (v[5] as PackedByteArray).size() > PIECE:
		return
	if not _coming.has(id):
		if v[1] != 0 or _coming.size() > 3:
			return
		_coming[id] = { from = sender, n = v[2], got = 0, kind = v[3], meta = v[4], bytes = PackedByteArray() }
	var c: Dictionary = _coming[id]
	if v[1] == 0 and c.got > 0 and c.from == sender:      # it was cut off and starts again
		c.got = 0
		c.bytes = PackedByteArray()
	if c.from != sender or c.n != v[2] or c.got != v[1]:
		return
	var all: PackedByteArray = c.bytes
	all.append_array(v[5])
	c.bytes = all
	c.got += 1
	_asked[id] = Time.get_ticks_msec() + 15000
	c.last = Time.get_ticks_msec()
	if c.got < c.n:
		return
	_coming.erase(id)
	_keep(id, { stream = _made(c.kind, c.bytes, c.meta), kind = c.kind, meta = c.meta, bytes = PackedByteArray(), used = 0 })
