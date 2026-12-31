extends Node
# The Glovebox app has the steering wheel when it can push back, because the game's engine can't do that (see src/Wheel.cs). It says here
# where the wheel stands, and hears how hard to push. Only over 127.0.0.1, so nothing leaves this computer. Nobody uses it, nothing is sent.

const PORT := 47921
const GONE := 700            # ms without a word

var glovebox: Node
var want := false            # the steering wheel mod turns this on
var wheel := ""              # its name, or empty
var axes: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var pov := -1                # where the little cross points in degrees, or -1
var buttons := 0
var push := 0.0              # to the right, -1 to 1
var spring := 0.15           # back to the middle, 0 to 1
var damper := 0.1            # how stiff
var shake := 0.0
var shake_hz := 30.0
var _peer: PacketPeerUDP
var _heard := -100000
var _t := 0.0

func alive() -> bool:
	return want and wheel != "" and Time.get_ticks_msec() - _heard < GONE

func _physics_process(dt: float) -> void:
	if not want:
		if _peer:
			_peer.close()
			_peer = null
			wheel = ""
		return
	if _peer == null:
		_peer = PacketPeerUDP.new()
		if _peer.bind(0, "127.0.0.1") != OK or _peer.set_dest_address("127.0.0.1", PORT) != OK:
			_peer = null
			want = false
			return
	var got := PackedByteArray()
	while _peer.get_available_packet_count() > 0:
		got = _peer.get_packet()
	if not got.is_empty():
		_read(got.get_string_from_ascii())
	_t -= dt
	if alive() or _t <= 0.0:          # with nobody there it only asks now and then
		_t = 1.0
		_peer.put_packet(("GBW1 %d %d %d %d %d" % [roundi(clampf(push, -1.0, 1.0) * 10000.0), roundi(clampf(spring, 0.0, 1.0) * 10000.0), roundi(clampf(damper, 0.0, 1.0) * 10000.0), roundi(clampf(shake, 0.0, 1.0) * 10000.0), clampi(roundi(shake_hz), 1, 200)]).to_ascii_buffer())

func _read(t: String) -> void:
	var p := t.split("|")
	if p.size() != 5 or p[0] != "GBW1":
		return
	var a := p[2].split(" ")
	if a.size() != 8:
		return
	for i in 8:
		axes[i] = clampf(a[i].to_int() / 32767.0, -1.0, 1.0)
	pov = clampi(p[3].to_int(), -1, 359)
	buttons = p[4].hex_to_int()
	wheel = p[1].left(80)
	_heard = Time.get_ticks_msec()
