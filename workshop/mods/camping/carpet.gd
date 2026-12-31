extends RigidBody3D
# An outdoor carpet. As a roll it's a thing like any other. Rolled out it lies on the ground, shaped like the ground under it, and
# nothing bumps into it: neither feet nor wheels. Only the hand can feel it, to roll it up again.

const Look := preload("look.gd")
const Hand := preload("hand.gd")
const Far := preload("far.gd")
const Share := preload("share.gd")
const Place := preload("place.gd")
const OPEN_TIME := 0.28      # the fold comes apart, then it rolls
const ROLL_TIME := 1.5
const HOLD := 0.45           # how long E has to be held to roll it up
const NX := 14               # pieces across and along
const NZ := 22
const FINE := 2              # it feels the ground twice as finely as it's drawn
const LIFT := 0.008          # above the ground, or the two flicker

var style := "desert"
var laid := false
var long := Look.LONG        # as big as it was dragged
var wide := Look.WIDE
var on_car := ""             # the car whose floor it's on, from the world down. Then _at and _turn are in the car
var share: Node
var _t := 0.0                # 0: a roll, 1: all of it on the ground
var _at := Vector3.ZERO      # the middle, in the world and not where the game has moved the world to
var _turn := 0.0
var _handle: Hand.Handle
var _under: Hand.Handle     # what the hand feels when it's out
var _roll: MeshInstance3D
var _rug: MeshInstance3D
var _straps: Node3D
var _shape: CollisionShape3D
var _row := PackedFloat32Array()      # height of the ground along the middle, and how it leans
var _lean := PackedFloat32Array()
var _fits := false
var _look := 0.0
var _press := -1.0
var _for: Node               # who wanted it in his hands
var _to_hands := false
var _place: Place
var _car: Node3D
var _felt := 0               # which floor it was shaped on
var _rode := false           # it has been on that car
var _gone := 0.0             # for how long there's been no such car

func _enter_tree() -> void:
	# A scene made in code only keeps the script, so what it is comes from its name.
	if share == null:
		var k := scene_file_path.get_file().get_basename().trim_prefix("carpet_")
		style = k if Look.RUGS.has(k) else "desert"
		mass = 6.0
		_make()

func _make() -> void:
	share = Share.new()
	add_child(share)
	# The save only makes something again that has these two, and only when they say whose they are.
	share.owner = self
	var st := SaveTransform.new()
	add_child(st)
	st.owner = self
	var a: Node = (load("res://addons/tld_items/tld_attachable.gd") as GDScript).new()
	a.name = "Attachable"
	a.set("rigid", true)
	a.set("sits", true)
	add_child(a)
	var c := Carryable.new()
	c.name = "Carryable"
	c.screen_point = Vector2(0.60, 0.86)
	c.depth = 0.95
	c.use_rotation = true
	c.rotation_degrees = Vector3(4, 24, -6)
	add_child(c)
	_shape = CollisionShape3D.new()
	var y := CylinderShape3D.new()
	y.radius = Look.THICK
	y.height = Look.FOLDED
	_shape.shape = y
	_shape.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3.ZERO)
	add_child(_shape)

func _ready() -> void:
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	continuous_cd = true
	angular_damp = 2.5
	process_physics_priority = 60       # after the game has put it where the others see it
	add_to_group(&"glovebox_carpet")
	if has_node(^"Model"):
		return
	var m := Node3D.new()
	m.name = "Model"
	add_child(m)
	_roll = MeshInstance3D.new()
	_roll.name = "Roll"
	_roll.mesh = Look.roll_mesh()
	_roll.material_override = Look.cloth(style, true)
	_roll.visibility_range_end = 110.0
	_roll.set_meta(&"tld_no_wear", true)
	m.add_child(_roll)
	_straps = Look.straps(m)
	_handle = Hand.Handle.new()
	_handle.name = "Handle"
	_handle.thing = self
	var cs := CollisionShape3D.new()
	var y := CylinderShape3D.new()
	y.radius = Look.THICK + 0.02
	y.height = Look.FOLDED + 0.03
	cs.shape = y
	cs.transform = _shape.transform
	_handle.add_child(cs)
	add_child(_handle)
	add_child(Hand.Held.new())
	var f := Far.new()
	f.name = "Far"
	f.carpet = self
	add_child(f)
	_place = Place.new()
	_place.carpet = self
	add_child(_place)
	_draw()

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: carpet"

# ---------- what E, F and a click do ----------

func can_use(_by: Node) -> bool:
	return not _to_hands and (_t == 0.0 and not laid or _t == 1.0 and laid)

func use_text() -> String:
	return "Hold to roll it up" if laid else "Pick up"

func take_text() -> String:
	return "Roll it up and take it" if laid else "Pick up"

func used(by: Node) -> void:
	if laid:
		_press = 0.0
	else:
		Hand.pick_up(self, by)

func let_go(_by: Node) -> void:
	_press = -1.0

func taken(by: Node) -> void:
	if laid:
		_for = by
		_to_hands = true
		roll_up()
	else:
		Hand.pick_up(self, by)

# With the roll in your hands: E or a click, once for each corner.
func use_held() -> bool:
	if laid or not Hand.holds(self):
		return false
	_place.press()
	return true

func _input(event: InputEvent) -> void:
	if laid or not Core.mouse_should_be_captured() or not Hand.holds(self):
		return
	if event.is_action_pressed(&"throw", false):
		use_held()
	elif not _place.going:
		return
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT and event.is_pressed():
		_place.cancel()
	elif InputSetup.scroll(event) != 0:
		_place.turn(InputSetup.scroll(event))
	else:
		return
	get_viewport().set_input_as_handled()

# All of it, from this spot in this direction. False when something's in the way.
func lay(from: Vector3, way: Vector3) -> bool:
	return lay_on(from + way * Look.LONG * 0.5, way, Look.LONG, Look.WIDE, null)

# With its middle here, on the ground or on a car's floor.
func lay_on(mid: Vector3, way: Vector3, l: float, w: float, car: Node3D) -> bool:
	var up := car.global_basis.y.normalized() if car else Vector3.UP
	var most := 0.14 if car else 0.6
	var fr := Hand.moved(car)
	var hit := Hand.ray(self, fr * (mid + up * most), fr * (mid - up * most * 2.0), Hand.floors(car))
	if not hit.is_empty():
		mid += up * (fr.affine_inverse() * (hit.position as Vector3) - mid).dot(up)
	if not free_at(mid, way, l, w, car):
		Hand.toast("There's no room to roll it out here.")
		return false
	var it := Hand.hands(self)
	if it and is_same(it.get("held"), self):
		it.call("drop")
	_loose()
	if car:
		var inv := car.global_transform.affine_inverse()
		var d := car.global_basis.orthonormalized().inverse() * way
		take([true, inv * mid, atan2(-d.x, -d.z), w, l, str(get_tree().current_scene.get_path_to(car))], false)
	else:
		take([true, FloatingOrigin.to_world_of(self, mid), atan2(-way.x, -way.z), w, l, ""], false)
	share.call("tell")
	return true

func roll_up() -> void:
	_press = -1.0
	var s := state()
	s[0] = false
	take(s, false)
	share.call("tell")

func _loose() -> void:
	var a := get_node_or_null(^"Attachable")
	if a and a.get("attached") == true and a.has_method("detach"):
		a.call("detach")

# Is there floor all the way, and no wall across it?
func free_at(mid: Vector3, way: Vector3, l: float, w: float, car: Node3D) -> bool:
	var up := car.global_basis.y.normalized() if car else Vector3.UP
	var across := way.cross(up)
	if car:
		# Seats and boxes may stand on it, but it can't stick out of the car.
		var fr := Hand.moved(car)
		var sides := [0, 0, 0, 0]
		var all := 0
		for i in 5:
			for k in 5:
				var p := mid + across * (i / 4.0 - 0.5) * w * 0.96 + way * (k / 4.0 - 0.5) * l * 0.96
				if not Hand.ray(self, fr * (p + up * 0.16), fr * (p - up * 0.3), Layers.VEHICLE_CARGO).is_empty():
					all += 1
					for q: Array in [[0, i == 0], [1, i == 4], [2, k == 0], [3, k == 4]]:
						sides[q[0]] += int(q[1])
		return all >= 15 and (sides.min() as int) >= 2
	var n := clampi(ceili(l / 0.5), 2, 10)
	for side: float in [-0.47, 0.0, 0.47]:
		for dir: float in [-0.5, 0.5]:
			var last := mid
			for i in n + 1:
				var p := mid + across * side * w + way * dir * l * 0.96 * i / n
				p.y = last.y
				if last.distance_to(p) > 0.01 and not Hand.ray(self, last + up * 0.35, p + up * 0.35, Layers.WORLD).is_empty():
					return false
				var hit := Hand.ray(self, p + up * 0.35, p - up * (0.9 if i == 0 else 0.5), Layers.WORLD)
				if hit.is_empty():
					return false
				last = hit.position
	return true

func _soft() -> void:
	var m := get_node_or_null(^"/root/Glovebox/camping")
	if m:
		m.call("carpet_laid")

# ---------- the state everybody has ----------

# [on, the middle, which way, wide, long, on which car]
func state() -> Array:
	if laid and on_car != "":
		var a := get_node_or_null(^"Attachable")       # it knows when the car has got another name
		if a and a.get("attached") == true and str(a.get("target_path")) != "":
			on_car = str(a.get("target_path"))
	return [laid, _at, _turn, wide, long, on_car if laid else ""]

func take(s: Array, at_once: bool) -> void:
	if s.size() < 6:                  # from before they had a size
		s = [s[0], s[1], s[2], Look.WIDE, Look.LONG, ""]
	var same: bool = s[0] == laid and (not laid or (_at.distance_to(s[1]) < 0.01 and absf(angle_difference(_turn, s[2])) < 0.002 \
			and absf(wide - s[3]) < 0.01 and absf(long - s[4]) < 0.01 and on_car == s[5]))
	if same and not at_once:
		return
	var was := laid
	laid = s[0]
	if laid:
		_at = s[1]
		_turn = s[2]
		wide = s[3]
		long = s[4]
		if on_car != "" and on_car != s[5]:
			_let_go_of_car()
		on_car = s[5]
		_car = null
		_rode = false
		_gone = 0.0
		if _place:
			_place.cancel()
		_sizes()
		_fits = false
		_look = 0.0
		_keep()
		_fit()
	if at_once or was == laid:
		_t = 1.0 if laid else 0.0
		if laid:
			_soft()
	elif is_inside_tree() and _seen():
		Hand.noise(self, "roll", 1.0 if laid else 1.08, 2.0)
		if not laid and _fits:
			_set_under(false)
	if _t == 0.0 and not laid and was:
		_be_a_roll()
	_draw()

func _seen() -> bool:
	var p := Hand.me(self)
	return p != null and p.global_position.distance_to(global_position) < 45.0

# Holds it where it belongs, whatever else has moved it or let it go.
func _keep() -> void:
	if collision_layer != 0:
		collision_layer = 0
		collision_mask = 0
	if not _shape.disabled:
		_shape.disabled = true
	if _handle:
		_handle.on(false)
	if on_car != "":
		_ride()
		return
	if not freeze or freeze_mode != FREEZE_MODE_STATIC:
		freeze_mode = FREEZE_MODE_STATIC
		freeze = true
	var xf := Transform3D(Basis(Vector3.UP, _turn), FloatingOrigin.to_local_of(self, _at) if is_inside_tree() else _at)
	if not global_transform.is_equal_approx(xf):
		global_transform = xf
		reset_physics_interpolation()

# The car it's on, or null while it isn't there.
func car() -> Node3D:
	if on_car == "" or not is_inside_tree():
		return null
	if not is_instance_valid(_car) or not _car.is_inside_tree():
		_car = get_tree().current_scene.get_node_or_null(NodePath(on_car)) as Node3D if get_tree().current_scene else null
	return _car

# On a car's floor. The game already knows how to make one thing stay on another, for everybody.
func _ride() -> void:
	var a := get_node_or_null(^"Attachable")
	if a == null or not is_inside_tree():
		return
	var on: bool = a.get("attached") == true
	if on and str(a.get("target_path")) != on_car and car() == null:
		on_car = str(a.get("target_path"))
	if on:
		a.set("hang_at", Vector3.ZERO)      # it may have come here while it was still a roll, and hang by that
	if on and (car() or not _rode or bool(a.call("_target_away"))):
		_gone = 0.0
		_rode = _rode or car() != null
	elif not on and car():
		_gone = 0.0
		a.call("_attach", on_car, _at, _car.global_basis.orthonormalized() * Basis(Vector3.UP, _turn))
		collision_layer = 0
		collision_mask = 0
	else:
		if not freeze:
			freeze = true
		# The car's gone for good. Somebody has to say so, and that's the host.
		_gone += get_physics_process_delta_time()
		var net := get_node_or_null(^"/root/Net")
		if laid and _gone > (0.6 if _rode else 20.0) and (net == null or not bool(net.call("is_online")) or bool(net.call("is_hosting"))):
			_gone = 0.0
			roll_up()
	if _under and car():
		_under.set_meta(&"attached_to", _car)

func _let_go_of_car() -> void:
	var a := get_node_or_null(^"Attachable")
	if a and a.get("attached") == true:
		a.call("_detach")

func _sizes() -> void:
	for m: MeshInstance3D in [_roll, _rug]:
		if m:
			(m.material_override as ShaderMaterial).set_shader_parameter("size", Vector2(long, wide))

func _be_a_roll() -> void:
	_set_under(false)
	var c := car()
	var start := to_global(Vector3(0, _high(0.0) + Look.THICK + 0.01, long * 0.5 - Look.THICK))
	var b := global_basis.orthonormalized()
	_let_go_of_car()
	on_car = ""
	global_transform = Transform3D(b, start)
	reset_physics_interpolation()
	_shape.disabled = false
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	freeze = false
	linear_velocity = (c as RigidBody3D).linear_velocity + (c as RigidBody3D).angular_velocity.cross(start - c.global_position) if c is RigidBody3D else Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sleeping = false
	_t = 0.0
	_draw()                  # or the roll stays drawn at the far end, where it stopped rolling
	if _to_hands:
		_to_hands = false
		if is_instance_valid(_for) and (_for as Node3D).global_position.distance_to(global_position) < 6.0:
			Hand.pick_up(self, _for)
		_for = null

func _physics_process(dt: float) -> void:
	if laid or _t > 0.0:
		_keep()
		if not _fits:
			_look -= dt
			if _look <= 0.0:
				_look = 0.8
				_fit()
		else:
			# The game makes the ground finer once you're close, and right after loading it isn't all there yet.
			_look -= dt
			if _look <= 0.0:
				_look = 1.7
				if _t == 1.0 and _seen() and (_floor_id() != _felt if on_car != "" else _off()):
					_fit()
	else:
		var c := Hand.carried(self) or not visible
		if _handle:
			_handle.on(not c)
		if c and Hand.holds(self):
			Hand.hint("carpet", "{interact} or a click sets the first corner of the carpet.")
	var want := 1.0 if laid else 0.0
	if _t != want:
		_t = move_toward(_t, want, dt / (OPEN_TIME + ROLL_TIME))
		if _t == 1.0:
			_set_under(true)
			_soft()
			_draw()              # or the last bit of the roll stays there
		elif _t == 0.0:
			_be_a_roll()
	if _press >= 0.0:
		_press += dt
		if _press >= HOLD:
			roll_up()

func _process(_dt: float) -> void:
	if _t > 0.0 and _t < 1.0:
		_draw()

# ---------- its shape ----------

func _part() -> float:           # how much of its length is on the ground
	return smoothstep(0.0, 1.0, clampf((_t * (OPEN_TIME + ROLL_TIME) - OPEN_TIME) / ROLL_TIME, 0.0, 1.0))

func _draw() -> void:
	if _roll == null:
		return
	var open := smoothstep(0.0, 1.0, clampf(_t * (OPEN_TIME + ROLL_TIME) / OPEN_TIME, 0.0, 1.0))
	var e := _part() * long
	var r := Look.thick(lerpf(Look.LONG, long, open) - e)
	_roll.visible = _t < 1.0
	_straps.visible = _t == 0.0
	_roll.scale = Vector3(lerpf(Look.FOLDED, wide, open), r, r)
	if _t > 0.0:
		var z := long * 0.5 - e
		_roll.transform = Transform3D(Basis(Vector3.BACK, _leans(e)) * Basis.from_scale(_roll.scale), Vector3(0, _high(e) + LIFT + r, z))
	else:
		_roll.position = Vector3.ZERO
	var m := _roll.material_override as ShaderMaterial
	m.set_shader_parameter("edge", e)
	m.set_shader_parameter("radius", r)
	m.set_shader_parameter("folded", 1.0 - open)
	if _rug:
		_rug.visible = _fits and e > 0.02
		(_rug.material_override as ShaderMaterial).set_shader_parameter("edge", 99.0 if _t >= 1.0 else e)

func _high(e: float) -> float:
	return _between(_row, e)

func _leans(e: float) -> float:
	return _between(_lean, e)

func _between(a: PackedFloat32Array, e: float) -> float:
	if a.size() < 2:
		return 0.0
	var k := clampf(e / long, 0.0, 1.0) * (a.size() - 1)
	var i := mini(int(k), a.size() - 2)
	return lerpf(a[i], a[i + 1], k - i)

# Has the ground moved under it?
func _off() -> bool:
	for part: float in [0.03, 0.26, 0.5, 0.74, 0.97]:
		var e := part * long
		var p := to_global(Vector3(0, _high(e), long * 0.5 - e))
		var hit := Hand.ray(self, p + Vector3.UP * 0.6, p + Vector3.DOWN * 0.9, Layers.WORLD)
		if not hit.is_empty() and absf((hit.position as Vector3).y - p.y) > 0.02:
			return true
	return false

# A car's floor is worked out on the side, so right after the car appears there's nothing to feel yet.
# A door or a wall of it coming off makes it over again.
func _floor_id() -> int:
	var f := car().get("cargo") as Node if car() else null
	return hash(f.get_children().map(func(n: Node) -> int: return n.get_instance_id())) if f and f.get_child_count() > 0 else _felt

static func _floor_there(c: Node3D) -> bool:
	var f := c.get("cargo") as Node
	return f != null and f.get_child_count() > 0

# Feels the ground and makes the carpet lie on it. Where the ground isn't there yet it tries again later.
func _fit() -> void:
	if not is_inside_tree():
		return
	var fx := NX * FINE
	var fz := NZ * FINE
	var g := PackedFloat32Array()
	g.resize((fx + 1) * (fz + 1))
	var xf := global_transform
	var row := PackedFloat32Array()      # from where it felt the ground last, so it follows a slope
	row.resize(fx + 1)
	var c0 := car()
	if on_car != "" and c0 == null:
		return
	# A moving car's floor is felt where the physics has it, and only up to what a carpet would lie over.
	var up := 0.12 if c0 else 0.3
	var down := 0.3 if c0 else 0.7
	var mask := Hand.floors(c0)
	if c0:
		xf = Hand.moved(c0) * xf
		_felt = _floor_id()
	var inv := xf.affine_inverse()
	var mid := Hand.ray(self, xf * Vector3(0, up, 0), xf * Vector3(0, -down, 0), mask)
	if mid.is_empty() and c0 == null:
		mid = Hand.ray(self, xf * Vector3(0, 1.2, 0), xf * Vector3(0, -1.2, 0), mask)
	if mid.is_empty() and (c0 == null or not _floor_there(c0)):
		return
	var y0 := (inv * (mid.position as Vector3)).y if not mid.is_empty() else 0.0
	for half: int in [1, -1]:           # from the middle to both ends
		row.fill(y0)
		var k := fz / 2 if half == 1 else fz / 2 - 1
		while k >= 0 and k <= fz:
			for i in fx + 1:
				var near := row[i]
				var p := Vector3((float(i) / fx - 0.5) * wide, near, long * (0.5 - float(k) / fz))
				if c0:
					near = Hand.floor_in(self, xf, inv, p, y0, near, mask)
				else:
					var hit := Hand.ray(self, xf * (p + Vector3.UP * up), xf * (p + Vector3.DOWN * down), mask)
					if not hit.is_empty():
						near = (inv * (hit.position as Vector3)).y
				row[i] = near
				g[k * (fx + 1) + i] = near
			k += half
	# What's drawn is coarser, so every bump in between lifts the corners around it until nothing pokes through.
	var h := PackedFloat32Array()
	h.resize((NX + 1) * (NZ + 1))
	for k in NZ + 1:
		for i in NX + 1:
			h[k * (NX + 1) + i] = g[k * FINE * (fx + 1) + i * FINE]
	for again in 4:
		for k in fz + 1:
			for i in fx + 1:
				var ci := mini(i / FINE, NX - 1)
				var ck := mini(k / FINE, NZ - 1)
				var u := float(i - ci * FINE) / FINE
				var v := float(k - ck * FINE) / FINE
				var c := ck * (NX + 1) + ci
				# the lower of both ways to split the square into two triangles
				var a := h[c]; var b := h[c + 1]; var d := h[c + NX + 1]; var e := h[c + NX + 2]
				var y := a + u * (b - a) + v * (e - b) if u > v else a + v * (d - a) + u * (e - d)
				var over := g[k * (fx + 1) + i] - y
				if over > 0.0005:
					for q: Array in [[c, (1.0 - u) * (1.0 - v)], [c + 1, u * (1.0 - v)], [c + NX + 1, (1.0 - u) * v], [c + NX + 2, u * v]]:
						if q[1] > 0.0:
							h[q[0]] += over
	_row.resize(NZ + 1)
	_lean.resize(NZ + 1)
	for k in NZ + 1:
		var l := h[k * (NX + 1)]
		var r := h[k * (NX + 1) + NX]
		var most := (l + r) * 0.5
		var lean := atan2(r - l, wide)
		for i in NX + 1:
			most += maxf(0.0, h[k * (NX + 1) + i] - most - tan(lean) * (float(i) / NX - 0.5) * wide)
		_row[k] = most
		_lean[k] = lean
	_weave(h)
	_fits = true
	_set_under(laid and _t == 1.0)
	_draw()

func _weave(h: PackedFloat32Array) -> void:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var u2 := PackedVector2Array()
	var ix := PackedInt32Array()
	var w := NX + 1
	var spot := func(k: int, i: int) -> Vector3:
		return Vector3((float(i) / NX - 0.5) * wide, h[k * w + i] + LIFT, long * (0.5 - float(k) / NZ))
	for k in NZ + 1:
		for i in w:
			v.append(spot.call(k, i))
			var gx: Vector3 = (spot.call(k, mini(i + 1, NX)) as Vector3) - (spot.call(k, maxi(i - 1, 0)) as Vector3)
			var gz: Vector3 = (spot.call(maxi(k - 1, 0), i) as Vector3) - (spot.call(mini(k + 1, NZ), i) as Vector3)
			n.append(gz.cross(gx).normalized())
			uv.append(Vector2(long * k / NZ, wide * i / NX))
			u2.append(Vector2.ZERO)
	for k in NZ:
		for i in NX:
			var c := k * w + i
			ix.append_array([c, c + w + 1, c + 1, c, c + w, c + w + 1])
	# the edge all around, down to the ground
	var rim := PackedInt32Array()
	for i in w:
		rim.append(i)
	for k in range(1, NZ + 1):
		rim.append(k * w + NX)
	for i in range(NX - 1, -1, -1):
		rim.append(NZ * w + i)
	for k in range(NZ - 1, 0, -1):
		rim.append(k * w)
	for q in rim.size():
		var a := rim[q]
		var b := rim[(q + 1) % rim.size()]
		var s := v.size()
		for e: int in [a, b]:
			for down: float in [0.0, LIFT + 0.006]:
				v.append(v[e] - Vector3(0, down, 0))
				n.append(n[e])
				uv.append(uv[e])
				u2.append(Vector2(2, 0))
		ix.append_array([s, s + 1, s + 2, s + 2, s + 1, s + 3])
	if (Look.RUGS[style][1] as Color).a > 0.0:
		for end: int in [0, NZ]:
			var far := Vector3(0, -LIFT + 0.003, Look.FRINGE * (1.0 if end == 0 else -1.0))
			var s := v.size()
			for i in w:
				var c := end * w + i
				for out in 2:
					v.append(v[c] + far * out - Vector3(0, 0.001, 0))
					n.append(n[c])
					uv.append(uv[c] + Vector2(Look.FRINGE * out * (-1.0 if end == 0 else 1.0), 0))
					u2.append(Vector2(1, 0))
			for i in NX:
				var c := s + i * 2
				ix.append_array([c, c + 2, c + 1, c + 1, c + 2, c + 3])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_TEX_UV2] = u2
	a[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	if _rug == null:
		_rug = MeshInstance3D.new()
		_rug.name = "Rug"
		_rug.material_override = Look.cloth(style, false)
		_rug.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_rug.visibility_range_end = 140.0
		_rug.set_meta(&"tld_no_wear", true)
		$Model.add_child(_rug)
		_sizes()
	_rug.mesh = m
	# the same for the hand
	var f := PackedVector3Array()
	for k in NZ * NX * 6:
		f.append(v[ix[k]])
	if _under == null:
		_under = Hand.Handle.new()
		_under.name = "Under"
		_under.thing = self
		_under.on(false)
		_under.add_child(CollisionShape3D.new())
		add_child(_under)
	var s := ConcavePolygonShape3D.new()
	s.backface_collision = true
	s.set_faces(f)
	(_under.get_child(0) as CollisionShape3D).shape = s

func _set_under(on: bool) -> void:
	if _under:
		_under.on(on)

# Where on the carpet something is: true when it's on it. mod.gd asks for the steps.
func has_on(p: Vector3) -> bool:
	var l := to_local(p)
	return laid and _t == 1.0 and absf(l.x) < wide * 0.5 and absf(l.z) < long * 0.5 and absf(l.y - _high(long * 0.5 - l.z)) < 0.4
