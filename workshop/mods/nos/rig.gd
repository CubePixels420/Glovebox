extends Node3D
# What the bottle does once it's in a car: the valve, the hose to the engine, the purge through the hood, and how much is left.
# While it's blowing it says so on the car, and the fast-parts mod turns that into power and revs.

const Look := preload("look.gd")
const Place := preload("place.gd")
const NOS := &"glovebox_nos"
const LASTS := 300.0         # seconds from one bottle with the valve open: 1 percent every three
const PURGE := 0.012         # what a purge takes
const BURSTS := [[0.02, 0.23], [0.36, 0.57], [0.72, 1.90]]     # when it blows, the same as in the sound
const TURN := "res://assets/shared/sounds/teker.ogg"

var car: Node3D
var mount: VehicleMount
var open := false
var level := 0.0             # how hard it's blowing into the engine
var _wheel: Node3D
var _needle: Node3D
var _look: Variant = null
var _spin := 0.0
var _shown := -1.0
var _knob: Node3D
var _all: Area3D
var _sit := 0.0
var _hose: MeshInstance3D
var _made_for := Vector3.INF
var _nozzle: Node3D
var _jet: CPUParticles3D
var _way := Basis()
var _purge := -1.0
var _hiss: AudioStreamPlayer3D
var _psh: AudioStreamPlayer3D
var _until := 0
var _write := 0.0
var _own := 0.0

func _enter_tree() -> void:
	add_to_group(&"net_sync")
	add_to_group(&"saveable")

func save_data() -> Dictionary:
	return { fill = snappedf(mount.get("fill"), 0.001), open = open } if mount and mount.mounted else {}

func load_data(d: Dictionary) -> void:
	if mount and d.has("fill"):
		mount.set("fill", clampf(float(d.fill), 0.0, 1.0))
		open = bool(d.get("open", false))

func get_net_state() -> Array:
	return [open, snappedf(mount.get("fill"), 0.005)] if mount and mount.mounted else []

func apply_net_state(state: Array, _age := 0.0) -> void:
	if state.size() < 2 or not state[0] is bool or not (state[1] is float or state[1] is int) or Time.get_ticks_msec() < _until:
		return
	mount.set("fill", clampf(float(state[1]), 0.0, 1.0))
	if state[0] != open:
		_set_open(state[0], false)

func fill() -> float:
	return float(mount.get("fill"))

# ---------- the valve ----------

func turn() -> void:
	_until = Time.get_ticks_msec() + 1500
	_set_open(not open, true)
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		_turned.rpc(open)
	if open and fill() <= 0.0:
		get_node(^"/root/Core").call("toast", "The bottle is empty. Fill it with a nitrous refill tank.")

@rpc("any_peer", "call_remote", "reliable")
func _turned(now: bool) -> void:
	if mount and mount.mounted and now != open:
		_until = Time.get_ticks_msec() + 1500
		_set_open(now, true)

func _set_open(now: bool, loud: bool) -> void:
	open = now
	if not loud:
		return
	if ResourceLoader.exists(TURN):
		var a := _speaker(load(TURN), 3.0, -6.0)
		a.pitch_scale = 1.25 if now else 1.05
		a.position = to_local(mount.global_transform * (Look.WHEEL * float(mount.get("small"))))
		a.finished.connect(a.queue_free)
		a.play()
	if now and fill() > 0.0:
		_purge = 0.0
		if car.get("_remote") != true:
			mount.set("fill", maxf(fill() - PURGE, 0.0))

# Somebody holds a refill tank to it.
func pour(much: float) -> void:
	_until = Time.get_ticks_msec() + 600
	_poured(much)
	var net := get_node_or_null(^"/root/Net")
	if net and bool(net.call("is_online")):
		_poured.rpc(much)

@rpc("any_peer", "call_remote", "reliable")
func _poured(much: float) -> void:
	if mount and is_finite(much):
		mount.set("fill", clampf(fill() + clampf(much, 0.0, 0.25), 0.0, 1.0))
		_write = 0.0

# ---------- every frame ----------

func _ready() -> void:
	_knob = Knob.new()
	_knob.name = "NosValve"
	_knob.set("rig", self)
	add_child(_knob)
	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 0
	area.monitoring = false
	area.name = "Area"
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.10, 0.17, 0.13)
	cs.shape = b
	area.add_child(cs)
	_knob.add_child(area)
	# Sitting in the car, all of the bottle works the valve: it's hard to hit that little wheel while you drive.
	_all = Area3D.new()
	_all.collision_layer = 0
	_all.collision_mask = 0
	_all.monitoring = false
	_all.name = "All"
	var c2 := CollisionShape3D.new()
	var b2 := BoxShape3D.new()
	b2.size = Vector3(0.50, 0.22, 0.24)
	c2.shape = b2
	c2.position = Vector3(0.265, -0.03, 0)
	_all.add_child(c2)
	_knob.add_child(_all)

func _off() -> void:
	(_knob.get_node(^"Area") as Area3D).collision_layer = 0
	_all.collision_layer = 0
	open = false
	level = 0.0
	_purge = -1.0
	_tell()
	if is_instance_valid(_hose):
		_hose.queue_free()
	if is_instance_valid(_nozzle):
		_nozzle.queue_free()
	_made_for = Vector3.INF
	for a: Variant in [_hiss, _psh]:
		if is_instance_valid(a):
			a.stop()

func _tell() -> void:
	if level > 0.05:
		car.set_meta(NOS, level)
	elif car.has_meta(NOS):
		car.remove_meta(NOS)

func _process(dt: float) -> void:
	if mount == null or not mount.mounted:
		if _made_for != Vector3.INF or open or car.has_meta(NOS):
			_off()
		return
	if not is_same(mount.get("_look"), _look) or not is_instance_valid(_wheel):
		_look = mount.get("_look")
		_wheel = null
		_needle = null
		if is_instance_valid(_look):
			_wheel = (_look as Node).find_child("Wheel", true, false) as Node3D
			_needle = (_look as Node).find_child("Needle", true, false) as Node3D
			_shown = -1.0
	if _made_for == Vector3.INF:
		_build()
	_sit -= dt
	if _sit <= 0.0:
		_sit = 0.3
		_all.collision_layer = Layers.INTERACT if _inside() else 0
	var turned := 1.0 if open else 0.0
	if _spin != turned and _wheel:
		_spin = move_toward(_spin, turned, dt * 2.6)
	if _wheel:
		_wheel.basis = Basis(Vector3.RIGHT, -_spin * TAU * 1.25)
	if _needle and absf(_shown - fill()) > 0.002:
		_shown = fill()
		_needle.transform = Look.needle(_shown)
	# Into the engine: only with the foot down and the engine turning.
	var gas := 0.0
	var on := open and fill() > 0.0 and bool(car.get("engine_on")) and _engine_in()
	if on:
		gas = absf(float(car.call("pedal_input"))) if car.has_method("pedal_input") else absf(float(car.get("throttle_input")))
	var want := smoothstep(0.55, 0.9, gas) if on else 0.0
	if want > 0.0 and level <= 0.0 and is_instance_valid(_hiss) == false:
		_hiss = _speaker(Look.sound("flow.ogg", true), 4.0, -80.0)
	level = move_toward(level, want, dt * (4.0 if want > level else 7.0))
	_tell()
	if car.get("_remote") != true:
		if open and fill() > 0.0:
			# Whoever drives says how much is left.
			_own -= dt
			if _own <= 0.0:
				_own = 0.4
				for c in get_children():
					if c.has_method("take_control"):
						c.call("take_control")
			var was := fill()
			mount.set("fill", maxf(was - dt / LASTS, 0.0))
			if was > 0.0 and fill() <= 0.0 and _mine():
				get_node(^"/root/Core").call("toast", "The NOS bottle is empty.")
		_write -= dt
		if _write <= 0.0:
			_write = 1.0
			var s: String = Place.src_of(fill())
			if absf(Place.fill_of(mount.look_src) - fill()) > 0.004:
				mount.look_src = s        # so it comes off with what's in it
	if is_instance_valid(_hiss):
		_hiss.global_position = mount.global_position
		_hiss.volume_db = linear_to_db(maxf(level * 0.5, 0.0001))
		if level > 0.01 and not _hiss.playing:
			_hiss.play()
		elif level <= 0.01 and _hiss.playing:
			_hiss.stop()
	_blow(dt)

func _engine_in() -> bool:
	for m: Node in car.get("mounts"):
		if m.has_meta(&"engine"):
			return m.get("mounted") == true
	return true

func _inside() -> bool:
	for p: Variant in car.get("occupants"):
		if is_instance_valid(p) and p is Node and (p as Node).is_in_group(&"player") and p.get("remote") != true:
			return true
	return false

func _mine() -> bool:
	var d: Variant = car.call("driver") if car.has_method("driver") else null
	return d is Node and (d as Node).is_in_group(&"player") and d.get("remote") != true

func _speaker(s: AudioStream, size: float, db: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = s
	a.unit_size = size
	a.volume_db = db
	a.max_distance = 160.0
	if AudioServer.get_bus_index(&"Effects") >= 0:
		a.bus = &"Effects"
	add_child(a)
	return a

# ---------- the purge ----------

func _blow(dt: float) -> void:
	if _purge < 0.0:
		return
	if not is_instance_valid(_nozzle):
		_purge = -1.0
		return
	if _purge == 0.0:
		if not is_instance_valid(_psh):
			_psh = _speaker(Look.sound("purge.ogg"), 11.0, 2.0)
		_psh.pitch_scale = randf_range(0.97, 1.03)
		_psh.play()
	_purge += dt
	var on := false
	for b: Array in BURSTS:
		on = on or _purge >= float(b[0]) and _purge < float(b[1])
	var x := _nozzle.get_global_transform_interpolated()
	_jet.global_transform = Transform3D(car.global_basis.orthonormalized() * _way, x.origin + car.global_basis.y * 0.012)
	_jet.emitting = on
	_psh.global_position = _nozzle.global_position
	if _purge > 2.6:
		_purge = -1.0

static var _puff: StandardMaterial3D
static func _smoke() -> CPUParticles3D:
	if _puff == null:
		_puff = StandardMaterial3D.new()
		_puff.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_puff.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_puff.billboard_keep_scale = true
		_puff.vertex_color_use_as_albedo = true
		_puff.roughness = 1.0
		_puff.albedo_color = Color(0.94, 0.97, 1.0)
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		var n := FastNoiseLite.new()
		n.frequency = 0.05
		n.fractal_octaves = 4
		for y in 64:
			for x in 64:
				var d := Vector2(x - 31.5, y - 31.5).length() / 31.5
				img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d, 0.0, 1.0) * clampf(0.75 + n.get_noise_2d(x, y) * 1.3, 0.0, 1.0)))
		_puff.albedo_texture = ImageTexture.create_from_image(img)
	var p := CPUParticles3D.new()
	p.amount = 170
	p.lifetime = 0.95
	p.local_coords = false
	p.emitting = false
	p.fixed_fps = 60
	p.fract_delta = true
	p.direction = Vector3.UP
	p.spread = 6.0
	p.initial_velocity_min = 6.0
	p.initial_velocity_max = 8.5
	p.damping_min = 5.5
	p.damping_max = 8.0
	p.gravity = Vector3(0, 0.3, 0)
	p.angle_max = 360.0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var grow := Curve.new()
	grow.max_value = 0.95
	grow.add_point(Vector2(0.0, 0.05))
	grow.add_point(Vector2(0.25, 0.30))
	grow.add_point(Vector2(1.0, 0.95))
	p.scale_amount_curve = grow
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.75))
	g.set_color(1, Color(1, 1, 1, 0.0))
	g.add_point(0.35, Color(1, 1, 1, 0.42))
	p.color_ramp = g
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = _puff
	p.mesh = q
	return p

# ---------- the hose and the nozzle ----------

func _build() -> void:
	_made_for = mount.position
	var k := float(mount.get("small"))
	var at := mount.transform
	_knob.transform = at * Transform3D(Basis(), (Look.WHEEL + Vector3(0.03, 0.035, 0)) * k)
	_knob.scale = Vector3.ONE * maxf(k, 0.75)
	(_knob.get_node(^"Area") as Area3D).collision_layer = Layers.INTERACT
	var eng: Node3D = null
	for m: Node in car.get("mounts"):
		if m.has_meta(&"engine"):
			eng = m as Node3D
	var to := eng.position if eng else Vector3(0, at.origin.y + 0.2, float(mount.get("front")) - 0.6)
	var r := 0.0085 * sqrt(k)
	var out := at * (Look.OUTLET * k)
	var ahead := (at.basis * Vector3(0, 0, -1)).normalized()
	var ground := at.origin.y + r + 0.004
	var pts: Array[Vector3] = [out, out + ahead * 0.07 * k]
	if to.z < at.origin.z - 0.25:
		# Forwards, up the wall in front of your feet and through it.
		var wall := minf(float(mount.get("front")), at.origin.z - 0.12 * k - 0.05)
		pts.append(Vector3(pts[1].x, ground, minf(pts[1].z - 0.02, wall + 0.05)))
		pts.append(Vector3(pts[1].x, ground + 0.10, wall - 0.03))
		pts.append(Vector3(lerpf(pts[1].x, to.x, 0.45), lerpf(ground, to.y, 0.6) + 0.12, lerpf(wall, to.z, 0.45)))
		pts.append(Vector3(to.x + signf(pts[1].x - to.x + 0.001) * 0.10, to.y + 0.16, to.z + 0.10))
		pts.append(Vector3(to.x + signf(pts[1].x - to.x + 0.001) * 0.05, to.y + 0.06, to.z + 0.02))
	else:
		# The engine is behind you: back along the floor.
		var side := lerpf(pts[1].x, to.x, 0.5)
		pts.append(Vector3(pts[1].x, ground, pts[1].z))
		pts.append(Vector3(side, ground, pts[1].z + 0.10))
		pts.append(Vector3(side, ground, to.z - 0.05))
		pts.append(to)
	_hose = MeshInstance3D.new()
	_hose.name = "NosHose"
	_hose.mesh = Look.hose(pts, r, 0.05 * k)
	_hose.visibility_range_end = 40.0
	_hose.set_meta(&"tld_no_wear", true)
	add_child(_hose)
	_put_nozzle(to)

# A flat nozzle by the gap between the hood and the fender, on the driver's side near the back. It blows out to that side.
# Cars without a hood get it on whatever is over the engine.
func _put_nozzle(engine: Vector3) -> void:
	var hood: Node3D = null
	for o: Variant in car.get("openings"):
		if is_instance_valid(o) and str(o.name).to_lower().begins_with("hood") and o.get("mounted") != false:
			hood = o
	var box: AABB = car.get("_body_box")
	var z := engine.z if engine.z < box.get_center().z else box.position.z + 0.35
	if float(mount.get("small")) < 1.0:
		z = -0.71        # the Peel: on its nose
	var area := AABB(Vector3(engine.x - 0.4 if float(mount.get("small")) >= 1.0 else -0.4, box.position.y, z - 0.5), Vector3(0.8, box.size.y + 1.5, 1.0))
	if hood:
		var b := AABB()
		var first := true
		var inv := (hood.get("base") as Transform3D) * hood.global_transform.affine_inverse()
		for m: MeshInstance3D in hood.find_children("*", "MeshInstance3D", true, false):
			if m.mesh and m.is_visible_in_tree():
				var q := inv * m.global_transform * m.get_aabb()
				b = q if first else b.merge(q)
				first = false
		if first or b.size.z < 0.2 or b.size.x < 0.4 or absf(b.get_center().x) > 0.4:
			hood = null          # a hatch in the side, like a bus has
		else:
			z = b.end.z - b.size.z * 0.24
			area = b.grow(0.02)
	var tris: Array = mount.call("triangles", area, hood if hood else null)
	var side := -1.0
	var seats: Array = car.get("seats")
	if not seats.is_empty() and is_instance_valid(seats[0]) and car.to_local((seats[0] as Node3D).global_position).x > 0.05:
		side = 1.0
	var mid := area.get_center().x if hood else engine.x if float(mount.get("small")) >= 1.0 else 0.0
	var half := (area.size.x * 0.5 - 0.03) if hood else 0.18 if float(mount.get("small")) < 1.0 else 0.4
	# From the edge inwards until there's something to sit on.
	var cx := mid + side * half
	var top := -INF
	var slope := 0.0
	for i in 14:
		var at := mid + side * (half - i * 0.02)
		var y := _top(tris, at, z)
		var y2 := _top(tris, at - side * 0.03, z)
		if y > -INF and y2 > -INF and absf(y2 - y) < 0.05:
			cx = at
			top = y
			slope = atan2(y - y2, 0.03 * side)
			break
	if top == -INF:
		top = maxf(_top(tris, mid, z), engine.y + 0.3)
		cx = mid
	var n := Look.add(self, "Nozzle")
	var spot := Transform3D(Basis(Vector3.BACK, slope) * Basis.from_scale(Vector3(0.75, 0.20, 1.10)), Vector3(cx, top - 0.0005, z))      # hardly sticks out
	n.name = "NosNozzle"
	n.visibility_range_end = 40.0
	if hood:
		remove_child(n)
		hood.add_child(n)
		n.transform = (hood.get("base") as Transform3D).affine_inverse() * spot
	else:
		n.transform = spot
	_jet = _smoke()
	n.add_child(_jet)
	_jet.top_level = true
	_way = Basis(Vector3.BACK, -side * 1.02)      # out to the side, and up a bit
	_nozzle = n

func _top(tris: Array, x: float, z: float) -> float:
	var y := -INF
	for h: float in Place.heights(tris, x, z):
		y = maxf(y, h)
	return y

class Knob extends Node3D:
	var rig: Node
	func use_press(_by: Node) -> void:
		rig.call("turn")
	func use_release(_by: Node, _tap: bool) -> void:
		pass
	func get_interact_text() -> String:
		return "Close the NOS valve" if rig.get("open") else "Open the NOS valve"
	func get_aim_value() -> String:
		return "NOS: %d%%" % roundi(float(rig.call("fill")) * 100.0)
	func can_interact(_by: Node) -> bool:
		var m: Variant = rig.get("mount")
		return is_instance_valid(m) and m.mounted
