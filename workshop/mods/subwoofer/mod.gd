extends Node
# The subwoofer, its box, the amplifier, and your own music on the car radios.

const DIR := "res://glovebox/mods/subwoofer/"
const RADIO := "res://addons/tld_items/tld_radio.gd"
const Music := preload("music.gd")

var glovebox: Node
var _scenes: Array[PackedScene] = []

func _ready() -> void:
	for k: String in ["box_sub", "box", "sub", "amp"]:
		var b := RigidBody3D.new()
		b.name = k
		b.set_script(load(DIR + "thing.gd"))
		var p := PackedScene.new()
		p.pack(b)
		b.free()
		p.take_over_path(DIR + k + ".tscn")
		_scenes.append(p)
	for i: Array in [["Subwoofer in a ported box", "box_sub", "box", "Press F at an open trunk and it goes in by itself, or put it anywhere in a car with G. It plays the bass of the car's radio, once there's an amplifier in the same car.", 0.45, ["Amplifier"]],
			["Amplifier", "amp", "amp", "Powers the subwoofers in the car it's in. Put it anywhere in there with G. The knob is the gain: how loud the bass is.", 0.35, []],
			["Subwoofer", "sub", "sub", "Just the speaker. Hold it, look at an empty box and press F to put it in.", 0.15, []],
			["Ported sub box, empty", "box", "box", "Needs a subwoofer in it.", 0.1, []]]:
		glovebox.add_item(i[0], DIR + i[1] + ".tscn", i[3], "Vehicle parts")
		glovebox.items[-1]["picture"] = DIR + i[2] + ".png"
		glovebox.items[-1]["found"] = { chance = i[4], with = i[5], big = i[2] == "box" }
	var m := Music.new()
	m.name = "Music"
	add_child(m)
	var s := Node.new()
	s.set_script(load(DIR + "sound.gd"))
	s.name = "Sound"
	add_child(s)
	var k := Node.new()
	k.set_script(load(DIR + "safe.gd"))
	k.name = "Safe"
	add_child(k)
	var r := load(DIR + "radio.gd") as GDScript if ResourceLoader.exists(RADIO) else null
	if r and r.can_instantiate():
		r.take_over_path(RADIO)
	else:
		glovebox.say("Your own music on the radio didn't load. The normal radio still works.")
	var a := load(DIR + "attach.gd") as GDScript if ResourceLoader.exists("res://addons/tld_items/tld_attach.gd") else null
	if a and a.can_instantiate():
		a.take_over_path("res://addons/tld_items/tld_attach.gd")
	else:
		glovebox.say("Putting the subwoofer in with F didn't load. G still works.")
	glovebox.add_switch("bass_view", "Bass shakes the screen", "With three or more subwoofers on full, right next to one, and in front of one, where every beat rolls over you and darkens the edges. Off: only the car shakes.", true, func(v: bool) -> void:
		(load(DIR + "view.gd") as GDScript).set("wanted", v))
	glovebox.add_panel(_panel, "My music")
	set_process(true)

func _panel() -> Control:
	var all := VBoxContainer.new()
	all.name = "MyMusic"
	all.add_theme_constant_override("separation", 14)
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.text = "Put mp3, ogg or wav files in the folder. In a car, turn the radio on and scroll its tuning knob all the way down. Stop for a moment, then keep scrolling: every step is the next song. Everyone you play with hears it."
	all.add_child(l)
	var row := HFlowContainer.new()
	all.add_child(row)
	var b := Button.new()
	b.text = "Open the music folder"
	b.pressed.connect(func() -> void: (load("res://addons/alapok_core/file_util.gd") as GDScript).call("open_folder", Music.folder()))
	row.add_child(b)
	var n := Label.new()
	var count := func() -> void:
		get_node(^"Music").set("_list_at", -INF)
		var c := (get_node(^"Music").call("list") as Array).size()
		n.text = "No songs in it yet." if c == 0 else "1 song in it." if c == 1 else "%d songs in it." % c
	var again := Button.new()
	again.text = "Look again"
	again.pressed.connect(count)
	row.add_child(again)
	all.add_child(n)
	count.call()
	return all

# ---------- the speaker in and out of its box. The host does it ----------

func _online() -> bool:
	var n := get_node_or_null(^"/root/Net")
	return n != null and bool(n.call("is_online"))

func _host() -> bool:
	return not _online() or bool(get_node(^"/root/Net").call("is_server"))

var _t := 0.0
func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or not _host():
		return
	_t = 0.2
	for s: Node in get_tree().get_nodes_in_group(&"glovebox_sub"):
		if s.get("kind") != "sub" or not s.has_meta(&"attached_to") or s.is_queued_for_deletion():
			continue
		var b: Variant = s.get_meta(&"attached_to")      # stuck onto a box: that's where it belongs
		if is_instance_valid(b) and (b as Node).is_in_group(&"glovebox_sub") and b.get("kind") == "box" and b.get("loaded") != true:
			b.call("set_loaded", true)
			b.get("share").call("mine")
			_noise(b as Node3D)
			var net := get_node_or_null(^"/root/Net")
			var e: Node = net.call("entity_of", s) if net else null
			if _online() and e:
				net.call("despawn", int(e.get("net_id")))
			else:
				s.queue_free()

func take_out(box: Node) -> void:
	if not _host():
		_take_out.rpc_id(1, str(get_tree().current_scene.get_path_to(box)))
		return
	if box.get("loaded") != true:
		return
	box.call("set_loaded", false)
	box.get("share").call("mine")
	_noise(box as Node3D)
	var at := (box as Node3D).global_transform * Transform3D(Basis(), Vector3(-0.115, 0.27, 0.42))
	if _online():
		get_node(^"/root/Net").call("spawn", DIR + "sub.tscn", at, 1, {})
		return
	var n := (load(DIR + "sub.tscn") as PackedScene).instantiate() as Node3D
	var sc := get_tree().current_scene
	var i := 1
	while sc.has_node("Subwoofer%d" % i):
		i += 1
	n.name = "Subwoofer%d" % i
	sc.add_child(n)
	n.name = "Subwoofer%d" % i
	n.global_transform = at

@rpc("any_peer", "call_remote", "reliable")
func _take_out(path: String) -> void:
	var b := get_tree().current_scene.get_node_or_null(NodePath(path)) if get_tree().current_scene and _host() else null
	if b and b.is_in_group(&"glovebox_sub") and b.get("kind") == "box":
		take_out(b)

func _noise(at: Node3D) -> void:
	var path := "res://assets/shared/sounds/radiobutton.ogg"
	if ResourceLoader.exists(path):
		var s := AudioStreamPlayer3D.new()
		s.stream = load(path)
		s.pitch_scale = 0.45
		s.unit_size = 4.0
		at.add_child(s)
		s.finished.connect(s.queue_free)
		s.play()
