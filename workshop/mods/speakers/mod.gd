extends Node
# Speakers for the car radio, and flat boxes for two of them. The subwoofer mod plays the sound. This one tells it how many speakers
# that work are in a car, as the car's "glovebox_speakers".

const DIR := "res://glovebox/mods/speakers/"
const Look := preload("look.gd")
const GROUP := &"glovebox_speaker"
const COUNT := &"glovebox_speakers"
const MOST := 8
const RADIO_BUS := &"GloveboxSubRadio"

var glovebox: Node
var _scenes: Array[PackedScene] = []
var _cars := {}              # car: how many
var _live: Array = []        # things whose cones move
var _t := 0.0
var _host_t := 0.0
var _phase := 0.0
var _was := 0.0              # how loud it was
var _thump := 0.0

func _ready() -> void:
	for k: String in ["spk_box_full", "spk_box", "spk"]:
		var b := RigidBody3D.new()
		b.name = k
		b.set_script(load(DIR + "thing.gd"))
		var p := PackedScene.new()
		p.pack(b)
		b.free()
		p.take_over_path(DIR + k + ".tscn")
		_scenes.append(p)
	for i: Array in [["Speaker box, flat", "spk_box_full", "speaker-box", "Two speakers in a flat box. It makes the car's radio louder and clearer, without an amplifier. Press F at an open trunk and it goes in by itself, or put it anywhere in a car with G: behind the seats, on the rear shelf, against a door.", 0.4],
			["Car speaker", "spk", "speaker", "Just one speaker. It plays anywhere in a car, stuck on with G or just lying there. Press F at an open trunk to put it in, or look at a flat speaker box with room in it and press F.", 0.3],
			["Flat speaker box, empty", "spk_box", "speaker-box-empty", "Has room for two car speakers.", 0.15]]:
		glovebox.add_item(i[0], DIR + i[1] + ".tscn", i[3], "Vehicle parts")
		glovebox.items[-1]["picture"] = DIR + i[2] + ".png"
		glovebox.items[-1]["found"] = { chance = i[4] }

func _hands() -> void:
	var sc := get_tree().current_scene
	var a := sc.get_node_or_null(^"Attach") if sc else null
	if a and not a.has_node(^"GloveboxSpeakers"):
		var n := Node.new()
		n.set_script(load(DIR + "put.gd"))
		n.name = "GloveboxSpeakers"
		a.add_child(n)

func _online() -> bool:
	var n := get_node_or_null(^"/root/Net")
	return n != null and bool(n.call("is_online"))

func _host() -> bool:
	return not _online() or bool(get_node(^"/root/Net").call("is_server"))

func _process(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t = 0.5
		_count()
		_hands()
	_host_t -= dt
	if _host_t <= 0.0:
		_host_t = 0.2
		if _host():
			_fill()
	_shiver(dt)

# ---------- how many are in which car ----------

# The car something is in: stuck to it, lying in its trunk, or just inside its shape.
func car_of(b: Node3D) -> Node3D:
	if b.has_meta(&"carried_by") or b.has_meta(&"held_by_other"):
		return null
	var on: Variant = b
	for i in 5:
		var next: Variant = null
		for m: StringName in [&"attached_to", &"parked_in"]:
			if (on as Node).has_meta(m):
				next = (on as Node).get_meta(m)
				break
		if not is_instance_valid(next):
			break
		if (next as Node).is_in_group(&"vehicle"):
			return next as Node3D
		on = next
	for c: Node in get_tree().get_nodes_in_group(&"vehicle"):
		var v := c as Node3D
		if v == null or v.global_position.distance_squared_to(b.global_position) > 150.0 or not c.get("_body_box") is AABB:
			continue
		if (c.get("_body_box") as AABB).grow(0.15).has_point(v.global_transform.affine_inverse() * b.to_global(Vector3(0, 0.05, 0))):
			return v
	return null

func _count() -> void:
	var now := {}
	_live.clear()
	for t: Node in get_tree().get_nodes_in_group(GROUP):
		var box: bool = t.get("kind") == "spk_box"
		# Like the subwoofers: wherever it is in the car, stuck on or just lying there.
		if box and int(t.get("loaded")) == 0 or t.is_queued_for_deletion() or not (t as Node3D).is_visible_in_tree():
			continue
		var c := car_of(t as Node3D)
		if c == null or c.has_method("has_power") and not bool(c.call("has_power")):
			continue
		now[c] = mini(int(now.get(c, 0)) + (int(t.get("loaded")) if box else 1), MOST)
		_live.append([t, c])
	for c: Variant in _cars:
		if is_instance_valid(c) and not now.has(c):
			c.remove_meta(COUNT)
	for c: Node in now:
		c.set_meta(COUNT, now[c])
	_cars = now

# The cones move with the music, and the rubber around them stretches along.
func _shiver(dt: float) -> void:
	if _live.is_empty():
		return
	var i := AudioServer.get_bus_index(RADIO_BUS)
	var peak := clampf(db_to_linear(maxf(AudioServer.get_bus_peak_volume_left_db(i, 0), AudioServer.get_bus_peak_volume_right_db(i, 0))), 0.0, 1.0) if i >= 0 else 0.0
	_thump = clampf(maxf(_thump * exp(-dt * 16.0), (peak - _was) * 1.6), 0.0, 1.0)
	_was = lerpf(_was, peak, 1.0 - exp(-dt * 9.0))
	_phase = fmod(_phase + dt * 61.0 * TAU, TAU * 1000.0)
	var cam := get_viewport().get_camera_3d()
	for q: Array in _live:
		if not is_instance_valid(q[0]) or not is_instance_valid(q[1]) or cam == null or cam.global_position.distance_squared_to((q[0] as Node3D).global_position) > 100.0:
			continue
		var r := (q[1] as Node).get_node_or_null(^"RadioSound")
		var ch: Variant = r.get("_ch") if r else null
		var on: bool = is_instance_valid(ch) and r.get("on") == true and (ch as AudioStreamPlayer3D).playing
		for k in (q[0].get("cones") as Array).size():
			Look.Stretch.put(q[0].get("cones")[k] as MeshInstance3D, (sin(_phase + k * 0.7) * 0.35 * peak + _thump * 0.7) if on else 0.0)

# ---------- the speakers in and out of their box. The host does it ----------

func _fill() -> void:
	for s: Node in get_tree().get_nodes_in_group(GROUP):
		if s.get("kind") != "spk" or not s.has_meta(&"attached_to") or s.is_queued_for_deletion():
			continue
		var b: Variant = s.get_meta(&"attached_to")      # stuck onto a box: that's where it belongs
		if is_instance_valid(b) and (b as Node).is_in_group(GROUP) and b.get("kind") == "spk_box" and int(b.get("loaded")) < 2:
			b.call("set_loaded", int(b.get("loaded")) + 1)
			b.get("share").call("mine")
			noise(b as Node3D)
			var net := get_node_or_null(^"/root/Net")
			var e: Node = net.call("entity_of", s) if net else null
			if _online() and e:
				net.call("despawn", int(e.get("net_id")))
			else:
				s.queue_free()

func take_out(box: Node, which: int) -> void:
	if not _host():
		_take_out.rpc_id(1, str(get_tree().current_scene.get_path_to(box)), which)
		return
	if int(box.get("loaded")) < 1:
		return
	box.call("set_loaded", int(box.get("loaded")) - 1)
	box.get("share").call("mine")
	noise(box as Node3D)
	var at := (box as Node3D).global_transform * Transform3D(Basis(), Vector3(-0.158 if which == 0 else 0.158, 0.17, 0.20))
	if _online():
		get_node(^"/root/Net").call("spawn", DIR + "spk.tscn", at, 1, {})
		return
	var n := (load(DIR + "spk.tscn") as PackedScene).instantiate() as Node3D
	var sc := get_tree().current_scene
	var i := 1
	while sc.has_node("CarSpeaker%d" % i):
		i += 1
	n.name = "CarSpeaker%d" % i
	sc.add_child(n)
	n.name = "CarSpeaker%d" % i
	n.global_transform = at

@rpc("any_peer", "call_remote", "reliable")
func _take_out(path: String, which: int) -> void:
	var b := get_tree().current_scene.get_node_or_null(NodePath(path)) if get_tree().current_scene and _host() else null
	if b and b.is_in_group(GROUP) and b.get("kind") == "spk_box":
		take_out(b, clampi(which, 0, 1))

func noise(at: Node3D) -> void:
	var path := "res://assets/shared/sounds/radiobutton.ogg"
	if ResourceLoader.exists(path):
		var s := AudioStreamPlayer3D.new()
		s.stream = load(path)
		s.pitch_scale = 0.6
		s.unit_size = 4.0
		at.add_child(s)
		s.finished.connect(s.queue_free)
		s.play()
