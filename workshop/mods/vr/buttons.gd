extends RefCounted
# What each button of the controllers does.
# Triggers: use what that hand holds. At the wheel right is gas and left is brake, in the air right is up and left is down.
# Top button: interact, with either hand. Grip: grab. Left stick walks, right stick turns, pressed down it crouches.

const Air := preload("air.gd")
const STEPS := [0.0, 30.0, 45.0, 90.0]

var mod: Node
var turn := 1
var by_hand := false
var left := false
var _turned := false
var _down := false
var _low := [false, false]
var _click := [false, false]
var _menu := false
var _top := [false, false]
var _out := [-1.0, -1.0]
var _x := -1.0               # how long the menu button has been down
var _run := false
var _wheel := 0.0
var _reload := false

func update(dt: float) -> void:
	var a: Object = mod.track.hands[1 if not left else 0]      # turns, jumps
	var b: Object = mod.track.hands[0 if not left else 1]      # walks, menu
	_menus(b, dt)
	var busy: bool = mod.ui.menu() or mod.ui.board_on
	if busy or not mod.running():
		for i in 2:
			var h: Object = mod.track.hands[i]
			if h.get("top") and not _top[i] and not busy:
				mod.keys.tap(&"tld_get_up")
			_top[i] = h.get("top")
		mod.keys.lift(&"tld_hand")
		mod.keys.lift(&"zoom_mouse")
		mod.cockpit.gas = 0.0
		mod.cockpit.brake = 0.0
		return
	var c: Node3D = mod.cockpit.car
	_triggers(c)
	for i in 2:
		var h: Object = mod.track.hands[i]
		if h.get("top") and not _top[i]:
			mod.hands.use(i)
			_out[i] = 0.0
		elif not h.get("top"):
			_out[i] = -1.0
		elif _out[i] >= 0.0 and mod.body.seated():
			# Pointing at nothing and holding it: out of the seat, wherever you look.
			_out[i] = _out[i] + dt if not is_instance_valid(mod.hands.it.get("target")) and mod.hands.it.get("_door") == null else -1.0
			if _out[i] > 0.6:
				_out[i] = -1.0
				mod.hands.get_out()
		_top[i] = h.get("top")
	_left_stick(b, c)
	_right_stick(a, dt)
	_others(a, b, c, dt)

func _menus(b: Object, dt: float) -> void:
	var on: bool = b.get("low") or b.get("menu")
	if on:
		var was := _x
		_x = maxf(_x, 0.0) + dt
		if _x > 0.45 and was <= 0.45 and not mod.ui.menu():
			mod.ui.board(not mod.ui.board_on)
	elif _x >= 0.0:
		if _x <= 0.45:
			if mod.ui.board_on:
				mod.ui.board(false)
			else:
				mod.keys.tap(&"menu")
		_x = -1.0

func _triggers(c: Node3D) -> void:
	var k := [float(mod.track.hands[0].trigger), float(mod.track.hands[1].trigger)]
	var hold: int = mod.hands.holding
	var use := false
	var other := false
	var drives := [0.0, 0.0]
	for i in 2:
		if c and not (hold == i and mod.hands.fixed()):
			drives[i] = k[i]
		elif hold >= 0 and hold != i:
			other = other or k[i] > 0.55
		elif k[i] > 0.55:
			if hold < 0:
				mod.hands.main = i
			use = true
	mod.keys.hold(&"tld_hand", use)
	mod.keys.hold(&"zoom_mouse", other)
	mod.cockpit.gas = 0.0
	mod.cockpit.brake = 0.0
	if c == null:
		return
	if mod.cockpit.flying():
		mod.keys.axis(Vehicle.HANDBRAKE, drives[1])
		mod.keys.axis(Air.DOWN, drives[0])
	else:
		mod.cockpit.gas = drives[1]
		mod.cockpit.brake = drives[0]

func _left_stick(b: Object, c: Node3D) -> void:
	var s: Vector2 = b.get("stick")
	mod.ui.lost = lerpf(mod.ui.lost, 0.0, 0.1)
	if s.length() < 0.15:
		_run = false
		return
	if c == null:
		if mod.body.seated():
			return
		if by_hand:
			var way: float = mod.body.look(mod.body.now(b.get("aim")).basis).x - mod.body.look(mod.body.now(mod.track.head).basis).x
			s = s.rotated(way)
		mod.keys.pair(&"move_left", &"move_right", s.x)
		mod.keys.pair(&"move_back", &"move_forward", s.y)
		if b.get("click"):
			_run = true
		if _run:
			mod.keys.axis(&"sprint", 1.0)
		mod.ui.lost = lerpf(mod.ui.lost, clampf(s.length(), 0.0, 1.0), 0.2)
		return
	# Without a hand on the wheel or the stick you can still steer like this.
	if mod.cockpit.flying():
		var acro: bool = mod.cockpit.plane() or c.has_method("acro") and bool(c.call("acro"))
		if mod.cockpit.has("yoke") or mod.cockpit.has("stick") and acro:
			if mod.cockpit.plane():
				mod.keys.pair(Air.ROLL_LEFT, Air.ROLL_RIGHT, s.x)
			else:
				mod.keys.pair(Vehicle.STEER_LEFT, Vehicle.STEER_RIGHT, s.x)
		elif not mod.cockpit.has("stick"):
			mod.keys.pair(Vehicle.STEER_LEFT, Vehicle.STEER_RIGHT, s.x)
			mod.keys.pair(c.get("action_brake"), c.get("action_throttle"), s.y)
		return
	if not mod.cockpit.has("wheel") and not mod.cockpit.has("bars") and not mod.cockpit.real():
		mod.keys.pair(Vehicle.STEER_LEFT, Vehicle.STEER_RIGHT, s.x)
	mod.keys.pair(c.get("action_brake"), c.get("action_throttle"), s.y if absf(s.y) > 0.3 else 0.0)

func _right_stick(a: Object, dt: float) -> void:
	var s: Vector2 = a.get("stick")
	if turn == 0:
		if absf(s.x) > 0.2:
			mod.body.snap(-(s.x - signf(s.x) * 0.2) * 2.4 * dt)
			mod.ui.lost = lerpf(mod.ui.lost, 1.0, 0.2)
	elif absf(s.x) > 0.7 and absf(s.x) > absf(s.y) and not _turned:
		_turned = true
		mod.body.snap(-signf(s.x) * deg_to_rad(STEPS[turn]))
	elif absf(s.x) < 0.35:
		_turned = false
	_wheel -= dt
	if absf(s.y) < 0.4:
		_down = false
		_wheel = 0.0
	elif absf(s.y) > 0.65 and absf(s.y) > absf(s.x):
		if mod.hands.held() != null:            # what the mouse wheel does with it
			if _wheel <= 0.0:
				_wheel = 0.14
				mod.keys.wheel(s.y > 0.0)
		elif not _down:
			_down = true
			if s.y < 0.0 and not mod.body.seated():
				mod.body.crouch = not mod.body.crouch
			elif s.y > 0.0:
				mod.body.crouch = false
	if mod.body.seated():
		mod.body.crouch = false

func _others(a: Object, b: Object, c: Node3D, _dt: float) -> void:
	var low: bool = a.get("low")
	var gun: bool = mod.hands.fixed() and mod.hands._weapon()
	if low and not _low[0]:
		_reload = gun
		if gun:
			mod.keys.press(&"tld_reload")
		elif c and mod.cockpit.flying():
			mod.keys.tap(&"heli_search")
	elif not low and _low[0]:
		if _reload:
			mod.keys.lift(&"tld_reload")
		_reload = false
	_low[0] = low
	if low and not gun and not _reload:
		if c == null:
			mod.body.crouch = false
		if c == null or not mod.cockpit.flying():
			mod.keys.axis(&"jump" if c == null else Vehicle.HANDBRAKE, 1.0)
	mod.keys.hold(&"jump", low and c == null and not gun and not _reload)
	if low and _reload and mod.hands.holding >= 0:
		# Bending the wrist opens a gun that folds open.
		var h: Object = mod.track.hands[mod.hands.holding]
		var w: Vector3 = mod.track.hands[mod.hands.holding].aim.basis.inverse() * (h.get("turning") as Vector3)
		if w.length() > 0.4:
			mod.body.fake = true
			mod.keys.mouse(Vector2(-w.y - w.z, -w.x) * _dt * 420.0)
	var ck: bool = a.get("click")
	if ck and not _click[0]:
		if c and not mod.cockpit.flying():
			mod.keys.tap(&"vehicle_ignition")
		else:
			mod.keys.tap(&"tld_grab" if mod.hands.held() != null else &"pick_up")
	_click[0] = ck
	mod.keys.hold(&"vehicle_horn", c != null and b.get("click"))
