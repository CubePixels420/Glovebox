extends Node
# Counts how many different people use Glovebox: once a day a scrambled code of the Steam account goes to the counter, and nothing else.
# The counter scrambles it again before it keeps it. The first time it only says so, and counts from the next start on. There's a switch.

const URL := ""              # https://... of the counter. Empty: nothing is counted and nothing is sent
const ROUNDS := 5000
const AGAIN := 86400.0

var glovebox: Node
var url := URL
var on := true
var _t := 20.0

func _ready() -> void:
	set_process(url.begins_with("https://"))
	if is_processing():
		glovebox.add_switch("count_me", "Count me as a player", "Glovebox counts how many people use it. Once a day it sends a scrambled code of your Steam account and nothing else. Off: it sends nothing.", true, func(v: bool) -> void: on = v)

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 15.0
	if not on:
		return
	if glovebox.kept("count_told", false) != true:
		glovebox.keep("count_told", true)
		_tell("Glovebox counts its players with a scrambled code. You can switch that off in its settings.")
		set_process(false)
		return
	if Time.get_unix_time_from_system() - float(glovebox.kept("counted", 0.0)) < AGAIN:
		set_process(false)
		return
	var id := account()
	if not id.is_valid_int() or id.length() < 15:
		return
	set_process(false)
	_send(scramble(id))

func account() -> String:
	var s: Object = Engine.get_singleton(&"Steam") if Engine.has_singleton(&"Steam") else null
	return str(s.call("getSteamID")) if s and s.has_method("getSteamID") else ""

static func scramble(id: String) -> String:
	var b := ("glovebox player " + id).to_utf8_buffer()
	for i in ROUNDS:
		var h := HashingContext.new()
		h.start(HashingContext.HASH_SHA256)
		h.update(b)
		b = h.finish()
	return b.hex_encode()

func _tell(t: String) -> void:
	var core := get_node_or_null(^"/root/Core")
	if core:
		core.call("toast", t)

func _send(code: String) -> void:
	var r := HTTPRequest.new()
	r.timeout = 20.0
	r.body_size_limit = 4096
	add_child(r)
	if r.request(url, ["Content-Type: text/plain"], HTTPClient.METHOD_POST, code) == OK:
		var a: Array = await r.request_completed
		if a[0] == HTTPRequest.RESULT_SUCCESS and a[1] == 200:
			glovebox.keep("counted", Time.get_unix_time_from_system())
	r.queue_free()
