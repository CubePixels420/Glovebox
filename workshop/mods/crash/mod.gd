extends Node
# Crash damage with the rules of the old Unity multiplayer version: hit something hard and parts come off, hit it harder and there's blood.
# The numbers below are the old game's. The loose parts, the blood and the sound are the new game's own.
# Whoever drives measures the hit. The host takes the parts off, so everyone sees the same thing.

const WRECK := "res://addons/tld_items/tld_car_wreck.gd"
const BLOOD := "res://addons/tld_items/tld_blood.gd"
const SPLAT := "res://assets/shared/sounds/blood01.ogg"
const WINDOW := 0.1        # seconds over which a change of speed counts as one hit
const QUIET := 1.0         # after a hit, bouncing and scraping do not count as more hits
const LEAST := 8.0         # km/h; below this nothing ever happens, however worn the car is
const PARTS := Vector2(15, 40)
const HORN := Vector2(60, 75)
const BLOODY := Vector2(75, 85)
const BLOODY_FOR := 90.0   # seconds, as long as the stains last

# How hard a hit must be before each kind of part can come off (0 = 15 km/h, 1 = 120 km/h). First match wins.
const HOLD := [
	["mirror", 0.2], ["headlight", 0.2], ["visor", 0.2], ["radio", 0.2], ["simli", 0.0], ["plate", 0.0],
	["glovebox", 0.3], ["glovestore", 0.3], ["kesztyutarto", 0.3], ["fedel", 0.3], ["seat", 0.7], ["engine", 0.7],
	["coolant", 0.6], ["tank", 0.01], ["bumper", 0.5], ["hood", 0.3], ["trunk", 0.6], ["door", 0.6], ["ajto", 0.6],
	["kmh", 0.3], ["speedometer", 0.3], ["rpm", 0.3], ["tacho", 0.3], ["temp", 0.3], ["indicators", 0.3],
	["wheel", 0.6], ["kerek", 0.6],
]
const OTHER := 0.5
const CALM := 2.0          # seconds after getting in, out or shutting a door
const SLOW := 12.0         # km/h; faster than this it's driving, and everything counts
const WORN := [1.0, 0.8, 0.6, 0.4, 0.2]

var glovebox: Node
var parts_on := true
var blood_on := true
var wreck: GDScript
var blood: GDScript
var was := {}
var t := 0.0
var witness: Node
var last := []            # the last crash: when, and how hard

func _ready() -> void:
	glovebox.add_switch("crash_parts", "Parts fall off in a crash", "Doors, bumpers, wheels and more, like in the old version. In multiplayer the host's switch counts.", true, func(on: bool) -> void: parts_on = on)
	glovebox.add_switch("crash_blood", "Blood in a crash", "When you hit something at about 80 km/h or more.", true, func(on: bool) -> void: blood_on = on)
	wreck = load(WRECK) if ResourceLoader.exists(WRECK) else null
	blood = load(BLOOD) if ResourceLoader.exists(BLOOD) else null
	var w := preload("witness.gd").new()
	w.name = "Witness"
	w.crash = self
	w.glovebox = glovebox
	add_child(w)
	witness = w
	if wreck == null:
		glovebox.say("tld_car_wreck.gd is missing, so parts stay on in a crash.")

func _physics_process(dt: float) -> void:
	t += dt
	var there := {}
	for n in get_tree().get_nodes_in_group(&"vehicle"):
		var car := n as RigidBody3D
		if car == null or not car.has_meta(&"glovebox") or car.freeze or car.has_meta(&"carried_by") or car.has_meta(&"on_deck") or car.has_meta(&"glovebox_soft") or not _mine(car):
			continue
		there[car.get_instance_id()] = true
		_watch(car)
	for id: int in was.keys():
		if not there.has(id):
			was.erase(id)

func _net() -> Node:
	var n := get_node_or_null(^"/root/Net")
	return n if n and bool(n.call("is_online")) else null

func _mine(car: Node) -> bool:
	var net := _net()
	var ent: Variant = net.call("entity_of", car) if net else null
	return ent == null or int(ent.owner_peer) == int(net.call("my_id"))

func _watch(car: RigidBody3D) -> void:
	var id := car.get_instance_id()
	var v := car.linear_velocity.dot(-car.global_basis.z.normalized()) * 3.6
	var w: Dictionary = was.get(id, {})
	if w.is_empty() or car.global_position.distance_to(w.at) > car.linear_velocity.length() * 0.1 + 2.0:
		was[id] = { at = car.global_position, v = [[t, v]], top = 0.0 }   # new, or moved by loading or towing
		return
	w.at = car.global_position
	_calm(car, w)
	var past: Array = w.v
	past.append([t, v])
	while past.size() > 2 and t - float(past[1][0]) >= WINDOW:
		past.pop_front()
	if t < float(w.get("quiet", 0.0)):
		return
	var hit := absf(v - float(past[0][1]))
	# Wait for the hit to finish so that one crash counts once, at its full strength.
	if hit > float(w.top) + 0.5 and hit >= LEAST:
		w.top = hit
	elif float(w.top) > 0.0:
		var full: float = w.top
		w.top = 0.0
		w["quiet"] = t + QUIET
		past.clear()
		past.append([t, v])
		crashed(car, full)

# Somebody gets in or out of a car that stands still, shuts its door, or it changes hands between two players: whatever that does
# to it for a moment, it's not a crash. Neither for its parts nor for the game's own rule about windows.
func _calm(car: RigidBody3D, w: Dictionary) -> void:
	var now := [car.get("occupants").map(func(o: Variant) -> bool: return is_instance_valid(o)) if car.get("occupants") is Array else []]
	for o: Variant in car.get("openings") if car.get("openings") is Array else []:
		now.append(is_instance_valid(o) and float(o.amount) > 0.02)
	var before: Variant = w.get("state")
	w["state"] = now
	if before != null and before == now:
		if car.linear_velocity.length() * 3.6 > SLOW and t > float(w.get("calm", 0.0)):
			w["rolls"] = t
		return
	if t - float(w.get("rolls", -9.0)) < 1.0:
		return
	w["calm"] = t + CALM
	w["quiet"] = maxf(float(w.get("quiet", 0.0)), t + CALM)
	w["top"] = 0.0
	var glass := get_tree().current_scene.get_node_or_null(^"Glass") if get_tree().current_scene else null
	for c in glass.get_children() if glass else []:
		if c.has_method("struck") and c.get("_was") is Dictionary:
			var g: Dictionary = (c.get("_was") as Dictionary).get(car.get_instance_id(), {})
			if not g.is_empty():
				g.quiet = maxf(float(g.quiet), float(c.get("_t")) + CALM)

func crashed(car: RigidBody3D, kmh: float) -> void:
	last = [witness.get("_now"), kmh]
	var who: Variant = car.call("driver") if car.has_method("driver") else null
	var bloody := false
	if who is Node3D and is_instance_valid(who):
		bloody = kmh > randf_range(BLOODY.x, BLOODY.y)
		if bloody:
			var head := car.to_local(_head(who))
			_bleed(car, head)
			var net := _net()
			var ent: Variant = net.call("entity_of", car) if net else null
			if ent:
				_blood.rpc(int(ent.net_id), head)
		if kmh > randf_range(HORN.x, HORN.y) and randf() < 0.3:
			_honk(car, randf_range(2.0, 5.0) if float(car.get_meta(&"glovebox_bloody", -999.0)) > t - BLOODY_FOR else randf_range(0.3, 1.0))
	var n := _net()
	if n and not bool(n.call("is_server")):
		var e: Variant = n.call("entity_of", car)
		if e:
			_hit.rpc_id(1, int(e.net_id), kmh)
	else:
		break_off(car, kmh)

# Only the host does this. Its own switch decides.
func break_off(car: Node3D, kmh: float) -> int:
	if wreck == null or not parts_on or not is_finite(kmh) or kmh < LEAST:
		return 0
	var wear := clampi(int(car.get("wear")) if "wear" in car else 0, 0, 4)
	if kmh <= randf_range(PARTS.x, PARTS.y) * lerpf(1.0, 0.2, wear / 4.0):
		return 0
	var hard := clampf(inverse_lerp(15.0, 120.0, kmh), 0.0, 1.0)
	var count := roundi(lerpf(1.0, 5.0, hard) if randf() < 0.5 else lerpf(2.0, 6.0, hard))
	var mounts: Array = car.get("mounts")
	var can: Array = []
	for i: int in wreck.call("parts_left", car):
		if str(mounts[i].part_type) != "glovebox_spacer" and holds(str(mounts[i].part_type)) * float(WORN[wear]) < hard:
			can.append(i)
	can.shuffle()
	var off := 0
	for i: int in can.slice(0, count):
		if mounts[i].mounted and wreck.call("knock_off", car, i):
			off += 1
	return off

static func holds(type: String) -> float:
	var s := type.to_lower()
	for h: Array in HOLD:
		if s.contains(h[0]):
			return h[1]
	return OTHER

@rpc("any_peer", "call_remote", "reliable")
func _hit(id: int, kmh: float) -> void:
	var net := _net()
	var ent: Variant = (net.get("entities") as Dictionary).get(id) if net and bool(net.call("is_server")) else null
	if ent == null or not is_instance_valid(ent.body) or int(ent.owner_peer) != multiplayer.get_remote_sender_id() or not ent.body.has_meta(&"glovebox"):
		return
	break_off(ent.body, clampf(kmh, 0.0, 500.0))

@rpc("any_peer", "call_remote", "reliable")
func _blood(id: int, head: Vector3) -> void:
	var net := _net()
	var ent: Variant = (net.get("entities") as Dictionary).get(id) if net else null
	if ent == null or not is_instance_valid(ent.body) or int(ent.owner_peer) != multiplayer.get_remote_sender_id() or not head.is_finite() or head.length() > 20.0 or not ent.body.has_meta(&"glovebox"):
		return
	_bleed(ent.body, head)

func _head(who: Node3D) -> Vector3:
	return who.call("eye_position_physics") if who.has_method("eye_position_physics") else who.global_position + Vector3.UP * 1.1

func _bleed(car: Node3D, head: Vector3) -> int:
	car.set_meta(&"glovebox_bloody", t)
	if blood == null or not blood_on:
		return 0
	var at := car.to_global(head)
	var fwd := -car.global_basis.z.normalized()
	blood.call("burst", car.get_parent(), at + fwd * 0.15, fwd, 1.4)
	if ResourceLoader.exists(SPLAT):
		var p := AudioStreamPlayer3D.new()
		p.stream = load(SPLAT)
		p.unit_size = 5.0
		p.bus = &"Effects" if AudioServer.get_bus_index(&"Effects") >= 0 else &"Master"
		car.add_child(p)
		p.position = head
		p.finished.connect(p.queue_free)
		p.play()
	# Stains on whatever is in front of the driver: the windscreen, the dashboard, the wheel.
	var stains := 0
	for i in 9:
		var dir := (fwd + car.global_basis.x.normalized() * randf_range(-0.7, 0.7) + car.global_basis.y.normalized() * randf_range(-0.7, 0.35)).normalized()
		var hit := _surface(car, at, dir, 2.6)
		if not hit.is_empty():
			blood.call("_spot", car, hit.at, hit.normal, randf_range(0.08, 0.3))
			stains += 1
	return stains

# The nearest visible surface of the car along a line.
func _surface(car: Node3D, from: Vector3, dir: Vector3, far: float) -> Dictionary:
	var out := {}
	for m: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or not m.is_visible_in_tree() or m.name.begins_with("BloodSpot") or absf(m.global_basis.determinant()) < 1e-9:
			continue
		var inv := m.global_transform.affine_inverse()
		var a := inv * from
		var b := inv * (from + dir * far)
		if not m.get_aabb().grow(0.01).intersects_segment(a, b):
			continue
		var tris: TriangleMesh = VehicleMount._tri_mesh(m.mesh)
		if tris == null:
			continue
		# Glass and panels are one-sided, so look at them from both sides.
		var hit := tris.intersect_segment(a, b)
		var back := tris.intersect_segment(b, a)
		if hit.is_empty() or (not back.is_empty() and a.distance_to(back.position) < a.distance_to(hit.position)):
			hit = back
		if hit.is_empty():
			continue
		var p: Vector3 = m.global_transform * (hit.position as Vector3)
		var d := p.distance_to(from)
		if d < far:
			far = d
			var n: Vector3 = (inv.basis.transposed() * (hit.normal as Vector3)).normalized()
			out = { at = p, normal = n if n.dot(dir) < 0.0 else -n }
	return out

func _honk(car: Node, secs: float) -> void:
	if not "horn_on" in car:
		return
	var set_horn := func(on: bool) -> void:
		if is_instance_valid(car):
			if car.has_method("press_horn"):
				car.call("press_horn", on)
			else:
				car.set("horn_on", on)
	set_horn.call(true)
	get_tree().create_timer(secs).timeout.connect(set_horn.bind(false))
