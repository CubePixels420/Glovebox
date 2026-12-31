extends Node
# VR. Your head and both hands are really there: the arms follow the controllers, for the others too. You grab the steering wheel, the
# gear stick, doors and things with your hands. The picture itself comes from the game (its XR setting); this does everything else.

const Track := preload("track.gd")
const Body := preload("body.gd")
const Hands := preload("hands.gd")
const Cockpit := preload("cockpit.gd")
const Keys := preload("keys.gd")
const Ui := preload("ui.gd")
const Others := preload("others.gd")
const Buttons := preload("buttons.gd")
const Sim := preload("sim.gd")
const View := preload("view.gd")
const PAGE := "VR"

# Everything has its moment in a frame: before the game, after it held things up, after it placed the arms, and at the very end.
class Step extends Node:
	var run: Callable
	var fixed: Callable
	func _init(when: int, what: Callable, solid := Callable()) -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		process_priority = when
		process_physics_priority = when
		run = what
		fixed = solid
		set_physics_process(solid.is_valid())
	func _process(dt: float) -> void:
		run.call(dt)
	func _physics_process(dt: float) -> void:
		if fixed.is_valid():
			fixed.call(dt)

var glovebox: Node
var track := Track.new()
var body := Body.new()
var hands := Hands.new()
var cockpit := Cockpit.new()
var keys := Keys.new()
var ui := Ui.new()
var buttons := Buttons.new()
var view := View.new()
var wheel_turn := 540.0
var show_dot := true
var xr: Node
var on := false              # the picture is in VR
var _run := false            # and you're walking, sitting or swimming in it
var _ear: AudioListener3D
var _told := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for o: Object in [body, hands, cockpit, ui, buttons, view]:
		o.set("mod", self)
	add_child(Step.new(-50, _early, _solid))
	add_child(Step.new(10, _after))
	add_child(Step.new(990, _middle))
	add_child(Step.new(1001, _late))
	add_child(Step.new(10001, _last))
	var o := Others.new()
	o.name = "Others"
	o.set("mod", self)
	add_child(o)
	glovebox.add_tool("Turn VR on or off", _switch, "For a VR headset. Start its software first (SteamVR, or the Meta app), press this, then start the game again.")
	glovebox.add_tool("Try VR without a headset", try_it, "Your head and hands move with the mouse, so you can see how it works. Hold Z for the left hand or X for the right one and move the mouse. Left button: trigger. Right button: close or open the fist. Mouse wheel: nearer or further. Q opens the board with all the other keys. Press this again to stop.")
	glovebox.add_choice("vr_turn", "Turning with the stick", "Turning in steps makes fewer people feel sick than turning smoothly.", ["Smoothly", "In steps of 30°", "In steps of 45°", "In steps of 90°"], 1, func(v: int) -> void: buttons.turn = v, PAGE)
	glovebox.add_choice("vr_walk", "Walk where you", "Which way forward is on the stick.", ["Look", "Point with your left hand"], 0, func(v: int) -> void: buttons.by_hand = v == 1, PAGE)
	glovebox.add_choice("vr_texts", "The game's texts", "Hints, health and messages: floating in front of you, or on your left wrist like a watch.", ["In front of you", "On your left wrist"], 0, func(v: int) -> void: ui.wrist = v == 1, PAGE)
	glovebox.add_switch("vr_keep", "Squeeze once to hold", "On: squeeze once to pick something up and once more to let go. Off: you hold it for as long as you squeeze.", false, func(v: bool) -> void: hands.keep = v, PAGE)
	glovebox.add_slider("vr_wheel", "How far the steering wheel turns", "In degrees, from all the way left to all the way right. With a real steering wheel its own setting counts.", 180.0, 900.0, 10.0, 540.0, func(v: float) -> void: wheel_turn = v, PAGE)
	glovebox.add_switch("vr_level", "Keep the horizon level", "In a car, the plane or the helicopter you don't tilt along. Good if you feel sick.", false, func(v: bool) -> void: body.level = 1.0 if v else 0.0, PAGE)
	glovebox.add_switch("vr_edges", "Dark edges while walking", "Good if you feel sick when you walk with the stick.", false, func(v: bool) -> void: ui.edges = v, PAGE)
	glovebox.add_slider("vr_tall", "Taller or smaller", "In centimeters.", -40.0, 40.0, 1.0, 0.0, func(v: float) -> void: body.tall = v / 100.0, PAGE)
	glovebox.add_switch("vr_left", "Left-handed", "The two sticks and the buttons under them change sides. The triggers stay: right is gas, left is brake.", false, func(v: bool) -> void: buttons.left = v, PAGE)
	glovebox.add_slider("vr_tilt", "Pointer up or down", "In degrees. If your hand points higher or lower than you'd expect in the menus and in the game.", -45.0, 45.0, 1.0, 0.0, func(v: float) -> void: track.tilt = v, PAGE)
	glovebox.add_switch("vr_dot", "Dot where your hand points", "", true, func(v: bool) -> void: show_dot = v, PAGE)
	glovebox.add_switch("vr_self", "See yourself from outside", "While you try VR without a headset: a small picture of yourself in the corner.", true, func(v: bool) -> void: view.outside = v, PAGE)

func _exit_tree() -> void:
	_leave()
	hands.close()

func _find() -> void:
	if is_instance_valid(xr):
		return
	for n in get_tree().root.get_children():
		if n.get_script() is Script and str((n.get_script() as Script).resource_path).ends_with("alapok_xr/xr.gd"):
			xr = n

# The game has hands of its own in a headset since December 31, 2026. Two pairs at once would press everything twice, so then these stay away.
func _game_does_it() -> bool:
	return is_instance_valid(xr.get("_vr"))

func _switch() -> void:
	var st := get_node_or_null(^"/root/Settings")
	if st == null:
		return
	var now := int(st.call("get_value", "video/xr_mode", 0)) == 1
	st.call("set_value", "video/xr_mode", 0 if now else 1)
	Core.toast(tr("VR is off after you restart the game.") if now else tr("VR is on after you restart the game. Start your headset's software first."))

func try_it() -> void:
	_find()
	if xr == null:
		return
	if track.sim:
		_stop_sim()
		return
	if bool(xr.call("is_on")):
		return
	var s := Sim.new()
	s.name = "Sim"
	s.set("mod", self)
	add_child(s)
	track.sim = s
	xr.call("_build", false)
	var m := get_node_or_null(^"/root/Menu")
	if m and m.has_method("close"):
		m.call("close")
	Core.toast(tr("Hold Z or X and move the mouse: that's your left and right hand."))

func _stop_sim() -> void:
	if track.sim:
		track.sim.queue_free()
		track.sim = null
		xr.call("_teardown")

func running() -> bool:
	return _run and is_instance_valid(hands.pl)

# ---------- where things are, also when you're dead or in the main menu ----------

func frame() -> Transform3D:
	if running():
		return body.frame(true)
	var cam := get_tree().root.get_camera_3d()
	if cam == null:
		return Transform3D()
	var x := cam.get_global_transform_interpolated() if cam.is_physics_interpolated_and_enabled() else cam.global_transform
	var f := -x.basis.z * Vector3(1, 0, 1)
	return Transform3D(Basis.looking_at(f.normalized(), Vector3.UP) if f.length() > 0.05 else Basis(), x.origin)

func head() -> Transform3D:
	return frame() * body.now(track.head)

func eye() -> Vector3:
	return head().origin

func aim(i: int) -> Transform3D:
	return frame() * body.now(track.hands[i].aim)

func recenter() -> void:
	if xr:
		xr.call("recenter")
	body.center(track.head)

# For the others: [tilt of the head, then for each hand how it's turned and how the fingers are]
func shape() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if not running():
		return out
	var h: Transform3D = body.now(track.head)
	var side := h.basis.x
	out.append(asin(clampf(side.normalized().y, -1.0, 1.0)))
	var up: Basis = hands.pl.get_global_transform_interpolated().basis.orthonormalized().inverse()
	for i in 2:
		if not hands.alive(i):
			out.append_array(PackedFloat32Array([0, 0, 0, 0, 0, 0]))
			continue
		var q := (up * hands.grip(i).basis).get_rotation_quaternion()
		var full: bool = hands.holding == i or not (cockpit.held[i] as Dictionary).is_empty()
		out.append_array(PackedFloat32Array([q.x, q.y, q.z, q.w, 0.95 if not (cockpit.held[i] as Dictionary).is_empty() else track.hands[i].trigger, 0.9 if full else track.hands[i].squeeze]))
	return out

# The palm that holds a door or a lid. The doors mod asks for it.
func pulling(by: Node) -> Vector3:
	if not running() or by != hands.pl:
		return Vector3.INF
	for i in 2:
		if hands.using[i]:
			return hands.palm(i, true)
	return Vector3.INF

# ---------- the frame ----------

func _early(dt: float) -> void:
	_find()
	var now: bool = xr != null and bool(xr.call("is_on")) and (track.sim != null or int(xr.get("mode")) == 1 and not _game_does_it())
	if now != on:
		on = now
		if on:
			_enter()
		else:
			_leave()
	if not on:
		return
	Core.set("_app_focused", true)      # the headset has the game in front, whatever Windows thinks
	track.read(dt)
	if bool(xr.get("_want_rest")) and not track.head.origin.is_zero_approx():
		body.center(track.head)
	var p := _me()
	var can := p != null
	if can != _run or can and hands.pl != p:
		_run = can
		if can:
			body.pl = p
			cockpit.pl = p
			hands.start(p)
		else:
			hands.stop()
			cockpit.stop()
			keys.all_up()
			body.room = Vector3.ZERO
			body.room_was = Vector3.ZERO
	if _run:
		var rig := _rig()
		if rig and rig.get("third_person") == true:
			rig.call("set_third_person", false)
		body.update(dt)
		hands.update(dt)
		cockpit.update(dt)
	buttons.update(dt)
	keys.flush()
	keys.update(dt)

func _rig() -> Node:
	return NodeUtil.find_child_of(hands.pl, CameraRig) if is_instance_valid(hands.pl) else null

# You, as long as it's your own eyes you look through.
func _me() -> Node3D:
	var cam := get_tree().root.get_camera_3d()
	if cam == null:
		return null
	for p in get_tree().get_nodes_in_group(&"player"):
		if p is CharacterController and p.get("remote") != true and p.is_inside_tree() and (p as Node3D).is_ancestor_of(cam):
			return p if not (p as Node).has_meta(&"ragdoll") else null
	return null

func _solid(_dt: float) -> void:
	if on and running():
		body.step()
		hands.point()
		hands.drag()

func _after(_dt: float) -> void:
	if on and running():
		var i: Object = hands.pl.get("intent")
		if i and int(hands.pl.get("mode")) == CharacterController.Mode.WALK and (body.ducked or body.crouch):
			i.set("crouch", true)

func _middle(_dt: float) -> void:
	if on and running():
		hands.camera()

func _late(_dt: float) -> void:
	if on and running():
		hands.carry()
		hands.arms()

func _last(dt: float) -> void:
	if not on:
		return
	var o := xr.get("_origin") as Node3D
	if o:
		o.global_transform = body.origin() if running() else frame() * body.rest.affine_inverse()
	var h := head()
	_ear.global_transform = h
	if running():
		hands.show_dot()
	ui.update(dt)
	view.update(h)

func _enter() -> void:
	body.rest = Transform3D(Basis(), Vector3(0, 1.65, 0))
	xr.set("_want_rest", true)
	_ear = AudioListener3D.new()
	add_child(_ear)
	_ear.make_current()
	ui.start()
	view.start()
	var vp := xr.get("_vp") as SubViewport
	if vp and track.sim == null:
		vp.msaa_3d = Viewport.MSAA_2X
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)      # the headset sets the pace
	if not _told and track.sim == null:
		_told = true
		glovebox.say("[VR] On, %s." % str(xr.call("runtime_name")))

func _leave() -> void:
	_run = false
	hands.stop()
	cockpit.stop()
	keys.all_up()
	keys.lift(&"interact")
	ui.stop()
	view.stop()
	if is_instance_valid(_ear):
		_ear.queue_free()
	_ear = null
	on = false
