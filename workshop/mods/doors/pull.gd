extends RefCounted
# Pulling something with the mouse. The way you pull is worked out once, when you start, and stays the same until you let go.
# Working it out again on every little move is what made doors go a bit, turn around and snap shut.

const FIRST := 0.02      # how far the mouse has to go before it's clear where you're pulling
const STOP := 0.07       # how far back you have to go before it leaves its stop again
const LOOK := 0.3        # how much of the swing decides which way it goes

var dir := Vector2.ZERO  # the mouse direction that opens it
var gain := 1.0
var _acc := Vector2.ZERO
var _against := 0.0      # 1 or -1: it's against the stop at that end
var _back := 0.0
var _of := 0             # what was pulled last, and from where
var _last := Vector2.ZERO
var _from := Vector3.ZERO

func begin() -> void:
	dir = Vector2.ZERO
	_acc = Vector2.ZERO
	_against = 0.0
	_back = 0.0
	_off = Vector3.INF

# look: mouse move in radians, right and down. at: where the grabbed spot is in the world for an amount. turn: how far it swings
# in radians, 0 for something that slides. low: -1 for doors that open both ways. Gives back the new amount.
func move(id: int, look: Vector2, t: float, at: Callable, view: Basis, eye: Vector3, turn := 0.0, low := 0.0) -> float:
	if dir == Vector2.ZERO:
		_acc += look
		if _acc.length() < FIRST:
			return t
		look = _acc
		_start(id, t, at, view, eye, turn, low)
	var step := look.dot(dir) * gain
	if _against != 0.0:
		# At its limit. Pushing on does nothing, and a small slip back doesn't either: it takes a real pull the other way.
		_back = maxf(_back - step * _against, 0.0)
		if _back < STOP:
			return t
		step = -(_back - STOP) * _against
		_against = 0.0
	var to := clampf(t + step, low, 1.0)
	if to != t and (to >= 1.0 or to <= low or to == 0.0 and low < 0.0):
		_against = 1.0 if to > t else -1.0
		_back = 0.0
	return to

func _start(id: int, t: float, at: Callable, view: Basis, eye: Vector3, turn: float, low: float) -> void:
	var a := clampf(t - 0.1, low, 1.0 - LOOK)
	var p0: Vector3 = at.call(a)
	var w: Vector3 = at.call(a + LOOK) as Vector3 - p0
	var back := Vector3(view.z.x, 0, view.z.z).normalized() if absf(view.z.y) < 0.98 else Vector3(view.y.x, 0, view.y.z).normalized() * signf(view.z.y)
	var flat := Vector3(w.x, 0, w.z)
	var way := Vector2(view.x.dot(w), - w.y if absf(w.y) > flat.length() * 0.8 else back.dot(w))
	var plain := way.normalized() if way.length() > 0.004 else Vector2.DOWN
	var hand := _acc.normalized()
	dir = plain
	if low < 0.0 and absf(t) < 0.02:
		# Opens both ways: pull it or push it.
		if absf(plain.dot(hand)) < 0.4:
			dir = hand
	elif t < 0.02:
		# A closed door can only open, so whichever way you pull is the way it opens.
		if plain.dot(hand) < 0.6:
			dir = hand
	elif t > 0.98:
		if plain.dot(hand) > -0.6:
			dir = - hand
	elif _of == id and view.z.dot(_from) > 0.85:
		dir = _last      # grabbed again from the same place
	_of = id
	_last = dir
	_from = view.z
	var swing := turn if turn > 0.0 else (at.call(1.0) as Vector3).distance_to(at.call(0.0)) / maxf(eye.distance_to(p0), 0.35)
	gain = 1.0 / clampf(absf(swing), 0.35, 1.4)

# In VR: the spot you took hold of stays in your hand, as far as the hinges let it.
var _off := Vector3.INF

func follow(t: float, at: Callable, palm: Vector3, low := 0.0) -> float:
	if _off == Vector3.INF:
		_off = ((at.call(t) as Vector3) - palm).limit_length(0.35)
	var to := palm + _off
	var best := t
	var least := (at.call(t) as Vector3).distance_to(to) - 0.002
	for k in range(-12, 13):
		var a := clampf(t + k * 0.02, low, 1.0)
		var d := (at.call(a) as Vector3).distance_to(to)
		if d < least:
			least = d
			best = a
	return best
