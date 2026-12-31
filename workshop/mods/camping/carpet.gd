extends RigidBody3D
# An outdoor carpet. As a roll it's a thing like any other. Rolled out it lies on the ground, shaped like the ground under it, and
# nothing bumps into it: neither feet nor wheels. Only the hand can feel it, to roll it up again.

const Look := preload("look.gd")
const Hand := preload("hand.gd")
const Far := preload("far.gd")
const Share := preload("share.gd")
const OPEN_TIME := 0.28      # the fold comes apart, then it rolls
const ROLL_TIME := 1.5
const HOLD := 0.45           # how long E has to be held to roll it up
const NX := 14               # pieces across and along
const NZ := 22
const FINE := 2              # it feels the ground twice as finely as it's drawn
const LIFT := 0.008          # above the ground, or the two flicker

var style := "desert"
var laid := false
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
	_draw()

func net_spawned(_d: Dictionary) -> void:
	pass

func get_interact_text() -> String:
	return "Pick up: carpet"

# ---------- what E, F and a click do ----------

func can_use(_by: Node) -> bool:
	return not _to_hands and (_t == 0.0 and not laid or _t == 1.0 and laid)

func use_text() -> String:
	return "Hold to roll it up" if laid else "Roll it out"

func take_text() -> String:
	return "Roll it up and take it" if laid else "Pick up"

func used(by: Node) -> void:
	if laid:
		_press = 0.0
	else:
		var way := (-(by as Node3D).global_basis.z if not by.has_method("aim_ray") else (by.call("aim_ray") as Array)[1] as Vector3) * Vector3(1, 0, 1)
		var skip: Array[RID] = [get_rid()]
		var hit := Hand.ray(self, global_position + Vector3.UP * 0.3, global_position + Vector3.DOWN * 0.8, Layers.WORLD, skip)
		if not hit.is_empty() and way.length() > 0.05:
			lay(hit.position, way.normalized())

func let_go(_by: Node) -> void:
	_press = -1.0

func taken(by: Node) -> void:
	if laid:
		_for = by
		_to_hands = true
		roll_up()
	else:
		Hand.pick_up(self, by)

# With the roll in your hands: E or a click.
func use_held() -> bool:
	if laid or not Hand.holds(self):
		return false
	var a := Hand.aim(self, Layers.WORLD, 0.9)
	if a.is_empty():
		Hand.toast("Look at the ground to roll it out.")
		return true
	lay(a[0], a[1])
	return true

func _input(event: InputEvent) -> void:
	if laid or not event.is_action_pressed(&"throw", false) or not Core.mouse_should_be_captured() or not Hand.holds(self):
		return
	get_viewport().set_input_as_handled()
	use_held()

# From this spot in this direction. False when something's in the way.
func lay(from: Vector3, way: Vector3) -> bool:
	if not _free(from, way):
		Hand.toast("There's no room to roll it out here.")
		return false
	var it := Hand.hands(self)
	if it and is_same(it.get("held"), self):
		it.call("drop")
	_loose()
	var mid := from + way * Look.LONG * 0.5
	var hit := Hand.ray(self, mid + Vector3.UP * 1.6, mid + Vector3.DOWN * 2.5, Layers.WORLD)
	if not hit.is_empty():
		mid.y = (hit.position as Vector3).y
	take([true, FloatingOrigin.to_world_of(self, mid), atan2(-way.x, -way.z)], false)
	share.call("tell")
	return true

func roll_up() -> void:
	_press = -1.0
	take([false, _at, _turn], false)
	share.call("tell")

func _loose() -> void:
	var a := get_node_or_null(^"Attachable")
	if a and a.get("attached") == true and a.has_method("detach"):
		a.call("detach")

# Walks along where it would lie: no wall, no hole.
func _free(from: Vector3, way: Vector3) -> bool:
	var across := way.cross(Vector3.UP)
	for side: float in [-0.9, 0.0, 0.9]:
		var last := from + across * side
		var hit := Hand.ray(self, last + Vector3.UP * 0.7, last + Vector3.DOWN * 1.5, Layers.WORLD)
		if hit.is_empty() or not Hand.ray(self, from + Vector3.UP * 0.35, last + Vector3.UP * 0.35, Layers.WORLD).is_empty():
			return false
		last = hit.position
		for i in range(1, 9):
			var p := from + across * side + way * Look.LONG * i / 8.0
			p.y = last.y
			if not Hand.ray(self, last + Vector3.UP * 0.35, p + Vector3.UP * 0.35, Layers.WORLD).is_empty():
				return false
			hit = Hand.ray(self, p + Vector3.UP * 0.35, p + Vector3.DOWN * 0.5, Layers.WORLD)
			if hit.is_empty():
				return false
			last = hit.position
	return true

func _soft() -> void:
	var m := get_node_or_null(^"/root/Glovebox/camping")
	if m:
		m.call("carpet_laid")

# ---------- the state everybody has ----------

func state() -> Array:
	return [laid, _at, _turn]

func take(s: Array, at_once: bool) -> void:
	var same: bool = s[0] == laid and (not laid or (_at.distance_to(s[1]) < 0.01 and absf(angle_difference(_turn, s[2])) < 0.002))
	if same and not at_once:
		return
	var was := laid
	laid = s[0]
	if laid:
		_at = s[1]
		_turn = s[2]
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
	if not freeze or freeze_mode != FREEZE_MODE_STATIC:
		freeze_mode = FREEZE_MODE_STATIC
		freeze = true
	if _handle:
		_handle.on(false)
	var xf := Transform3D(Basis(Vector3.UP, _turn), FloatingOrigin.to_local_of(self, _at) if is_inside_tree() else _at)
	if not global_transform.is_equal_approx(xf):
		global_transform = xf
		reset_physics_interpolation()

func _be_a_roll() -> void:
	_set_under(false)
	var start := Vector3(0, _high(0.0) + Look.THICK + 0.01, Look.LONG * 0.5)
	global_transform = Transform3D(Basis(Vector3.UP, _turn), to_global(start))
	reset_physics_interpolation()
	_shape.disabled = false
	collision_layer = Layers.PROPS | Layers.INTERACT
	collision_mask = Layers.WORLD | Layers.PROPS | Layers.CHARACTERS | Layers.VEHICLES
	freeze = false
	linear_velocity = Vector3.ZERO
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
				if _t == 1.0 and _seen() and _off():
					_fit()
	else:
		var c := Hand.carried(self) or not visible
		if _handle:
			_handle.on(not c)
		if c and Hand.holds(self):
			Hand.hint("carpet", "{interact} or a click rolls the carpet out where you look.")
	var want := 1.0 if laid else 0.0
	if _t != want:
		_t = move_toward(_t, want, dt / (OPEN_TIME + ROLL_TIME))
		if _t == 1.0:
			_set_under(true)
			_soft()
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
	var e := _part() * Look.LONG
	var r := Look.thick(Look.LONG - e)
	_roll.visible = _t < 1.0
	_straps.visible = _t == 0.0
	_roll.scale = Vector3(lerpf(Look.FOLDED, Look.WIDE, open), r, r)
	if _t > 0.0:
		var z := Look.LONG * 0.5 - e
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
	var k := clampf(e / Look.LONG, 0.0, 1.0) * (a.size() - 1)
	var i := mini(int(k), a.size() - 2)
	return lerpf(a[i], a[i + 1], k - i)

# Has the ground moved under it?
func _off() -> bool:
	for e: float in [0.1, 0.9, 1.7, 2.5, 3.3]:
		var p := to_global(Vector3(0, _high(e), Look.LONG * 0.5 - e))
		var hit := Hand.ray(self, p + Vector3.UP * 0.6, p + Vector3.DOWN * 0.9, Layers.WORLD)
		if not hit.is_empty() and absf((hit.position as Vector3).y - p.y) > 0.02:
			return true
	return false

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
	var mid := Hand.ray(self, xf.origin + Vector3.UP * 1.2, xf.origin + Vector3.DOWN * 1.2, Layers.WORLD)
	if mid.is_empty():
		return
	var y0 := (mid.position as Vector3).y - xf.origin.y
	for half: int in [1, -1]:           # from the middle to both ends
		row.fill(y0)
		var k := fz / 2 if half == 1 else fz / 2 - 1
		while k >= 0 and k <= fz:
			for i in fx + 1:
				var near := row[i]
				var p := xf * Vector3((float(i) / fx - 0.5) * Look.WIDE, near, Look.LONG * (0.5 - float(k) / fz))
				var hit := Hand.ray(self, p + Vector3.UP * 0.45, p + Vector3.DOWN * 0.7, Layers.WORLD)
				if not hit.is_empty():
					near = (hit.position as Vector3).y - xf.origin.y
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
				var up := g[k * (fx + 1) + i] - y
				if up > 0.0005:
					for q: Array in [[c, (1.0 - u) * (1.0 - v)], [c + 1, u * (1.0 - v)], [c + NX + 1, (1.0 - u) * v], [c + NX + 2, u * v]]:
						if q[1] > 0.0:
							h[q[0]] += up
	_row.resize(NZ + 1)
	_lean.resize(NZ + 1)
	for k in NZ + 1:
		var l := h[k * (NX + 1)]
		var r := h[k * (NX + 1) + NX]
		var most := (l + r) * 0.5
		var lean := atan2(r - l, Look.WIDE)
		for i in NX + 1:
			most += maxf(0.0, h[k * (NX + 1) + i] - most - tan(lean) * (float(i) / NX - 0.5) * Look.WIDE)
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
		return Vector3((float(i) / NX - 0.5) * Look.WIDE, h[k * w + i] + LIFT, Look.LONG * (0.5 - float(k) / NZ))
	for k in NZ + 1:
		for i in w:
			v.append(spot.call(k, i))
			var gx: Vector3 = (spot.call(k, mini(i + 1, NX)) as Vector3) - (spot.call(k, maxi(i - 1, 0)) as Vector3)
			var gz: Vector3 = (spot.call(maxi(k - 1, 0), i) as Vector3) - (spot.call(mini(k + 1, NZ), i) as Vector3)
			n.append(gz.cross(gx).normalized())
			uv.append(Vector2(Look.LONG * k / NZ, Look.WIDE * i / NX))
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
	return laid and _t == 1.0 and absf(l.x) < Look.WIDE * 0.5 and absf(l.z) < Look.LONG * 0.5 and absf(l.y - _high(Look.LONG * 0.5 - l.z)) < 0.4
