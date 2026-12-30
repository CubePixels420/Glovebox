extends Node
# Aiming down the sights of the game's guns, and driving with one hand while the other holds a gun.
# The game holds the gun first (tld_firearm.gd, tld_airgun.gd); this moves it and the left hand afterwards, before the arms are drawn.

# The back and front sight of each gun as it's held, from its own middle, in metres, and how far the back one is from your eye.
# On the shotguns you look over the lever that opens them, up the rib to the bead. The sawn-off ones have no bead, only the end of the rib.
const SIGHTS := {
	"revolver": [Vector3(0, 0.0624, 0.078), Vector3(0, 0.0624, -0.139), 0.42],
	"shotgun1": [Vector3(0, 0.0395, 0.015), Vector3(0, 0.0286, -0.581), 0.43],
	"shotgun2": [Vector3(0, 0.0395, 0.015), Vector3(0, 0.0258, -0.350), 0.43],
	"shotgun3": [Vector3(0, 0.0395, 0.015), Vector3(0, 0.0258, -0.234), 0.48],
	"geppityu": [Vector3(0, 0.0765, 0.011), Vector3(0, 0.0756, -0.364), 0.46],
	"bbgun": [Vector3(0, 0.0450, -0.068), Vector3(0, 0.0450, -0.464), 0.55],
}
const RAISE := 0.15       # seconds
const CLOSER := 1.35      # zoom while aiming
const HIDE := """shader_type canvas_item;
uniform float k = 0.0;
void fragment() {
	vec2 size = 1.0 / SCREEN_PIXEL_SIZE;
	if (distance(FRAGCOORD.xy, size * 0.5) < size.y * 0.005 + 2.0) COLOR.a *= 1.0 - k;
}"""

var glovebox: Node
var aim_on := true
var wheel_on := true
var _k := 0.0                # how far the gun is up
var _w := 0.0                # how far the left hand is on the wheel
var _guns: Array = []        # the game's nodes that hold a gun
var _was := []               # the camera's own zoom: [rig, how much, how fast]
var _shade: ShaderMaterial
var _hud: CanvasItem

func _ready() -> void:
	process_priority = 1001      # after the game posed the gun, before the arms follow it
	glovebox.add_switch("iron_sights", "Aim down sights", "Hold the right mouse button with a gun to look down its sights. Off: the right mouse button zooms in like in the normal game. The middle mouse button switches it while you hold a gun.", true, func(on: bool) -> void: aim_on = on)
	glovebox.add_switch("one_hand_wheel", "One hand on the wheel", "At the wheel with a gun in your hand, your left hand stays on the steering wheel.", true, func(on: bool) -> void: wheel_on = on)

# The game loosens your grip on a gun with the middle mouse button. Its nodes hear of a button before Glovebox does, so this one
# stands at the end of the world, where it's asked first.
class Middle extends Node:
	var mod: Node
	func _input(event: InputEvent) -> void:
		if event.is_action_pressed(&"rotate_held", false) and Core.mouse_should_be_captured() and mod.call("_switch"):
			get_viewport().set_input_as_handled()

var _middle: Node

# Sights or dot. Only with a gun that's up in your hands: one you carry loosely is still turned with that button.
func _switch() -> bool:
	var gun := _gun()
	var it: Variant = gun[0].call("_interactor") if not gun.is_empty() else null
	if not is_instance_valid(it) or int(it.get("held_mode")) != Interactor.CarryMode.FIXED:
		return false
	var st := get_node_or_null(^"/root/Settings")
	if st:
		st.call("set_value", "glovebox/iron_sights", not aim_on)      # which comes back through the switch above
	else:
		aim_on = not aim_on
	Core.toast("Right click: sights" if aim_on else "Right click: zoom with the dot")
	return true

func _find() -> void:
	var here := get_tree().current_scene
	if here and not is_instance_valid(_middle):
		_middle = Middle.new()
		_middle.name = "GloveboxMiddle"
		_middle.set("mod", self)
		here.add_child(_middle)
	_guns = _guns.filter(func(g: Variant) -> bool: return is_instance_valid(g) and (g as Node).is_inside_tree())
	if _guns.size() >= 2:
		return
	var sc := get_tree().current_scene
	for n in sc.get_children() if sc else []:
		if n is Node and n.has_method("_hands") and n.has_method("_held") and n.has_method("_grip") and "_r_down" in n and not n in _guns:
			_guns.append(n)

# What you hold: [the game's node for it, the gun, which one it is], or nothing.
func _gun() -> Array:
	for g: Node in _guns:
		var b: Variant = g.call("_held")
		if not is_instance_valid(b):
			continue
		for c in (b as Node).get_children():
			var k := str(c.scene_file_path).get_file().get_basename()
			if SIGHTS.has(k):
				return [g, b, k]
	return []

func _process(dt: float) -> void:
	_find()
	var gun := _gun()
	var me: Variant = gun[0].get("player") if not gun.is_empty() else null
	var cam := get_viewport().get_camera_3d()
	if gun.is_empty() or not is_instance_valid(me) or cam == null:
		_k = 0.0
		_w = 0.0
		# The rocket launcher does its own aiming, also with the sights switched off: it always gets the slight zoom, or you'd look
		# through its sights four times as close and hardly be able to turn.
		var tube := _launcher() if cam else []
		if not tube.is_empty():
			_zoom(tube[0])
			_dot(smoothstep(0.0, 1.0, float((tube[1] as Node).get("_aim"))))
			return
		_zoom(null)
		_dot(0.0)
		return
	var from: Node = gun[0]
	var b := gun[1] as RigidBody3D
	var it: Variant = from.call("_interactor")
	# Carried like any other thing it isn't up to your shoulder.
	var loose: bool = is_instance_valid(it) and int(it.get("held_mode")) == Interactor.CarryMode.PHYSICS
	var own: bool = (me.call("eye_position") as Vector3).distance_to(cam.global_position) < 0.5
	var busy: bool = bool(from.get("_r_down")) or float(from.get("_look")) > 0.4
	var may := aim_on and not loose and own
	var want := may and not busy and Core.mouse_should_be_captured() and Input.is_action_pressed(&"zoom_mouse")
	_k = move_toward(_k, 1.0 if want else 0.0, dt / RAISE) if may else 0.0
	_zoom(me if may else null)
	var up := smoothstep(0.0, 1.0, _k)
	_dot(up)
	if up > 0.0:
		var at := _aimed(cam.global_transform.orthonormalized(), gun[2], float(from.get("_recoil")) if "_recoil" in from else 0.0)
		var xf := b.global_transform.interpolate_with(at, up)
		b.global_transform = xf
		b.set_meta(&"carried_rel", (from.call("_eye_xf", cam.global_transform) as Transform3D).affine_inverse() * xf)
		from.call("_hands", b, from.call("_grip", b, "RHPos", Vector3.ZERO))
	_drive(from, b, me, dt)

func _launcher() -> Array:
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if p.get("remote") == true:
			continue
		var it := p.get_node_or_null(^"Interactor")
		var h: Variant = it.get("held") if it else null
		if is_instance_valid(h) and h.has_method("load_one") and "_aim" in h:
			return [p, h]
	return []

# Where the gun is when both its sights are exactly on the middle of the screen.
static func _aimed(cam: Transform3D, kind: String, recoil: float) -> Transform3D:
	var s: Array = SIGHTS[kind]
	var line := ((s[1] as Vector3) - (s[0] as Vector3)).normalized()
	var turn := Basis(Quaternion(line, Vector3.FORWARD)) if not line.is_equal_approx(Vector3.FORWARD) else Basis()
	turn = Basis(Vector3.RIGHT, recoil * 0.05) * turn
	return cam * Transform3D(turn, Vector3(0, 0, -float(s[2]) + recoil * 0.04) - turn * (s[0] as Vector3))

# ---------- the zoom and the dot ----------

func _zoom(me: Variant) -> void:
	var rig: Variant = _was[0] if not _was.is_empty() else null
	if me == null:
		# Only once it's zoomed out again, or the picture would jump.
		if rig != null and (not is_instance_valid(rig) or float(rig.get("zoom")) <= 0.0 or not aim_on):
			if is_instance_valid(rig):
				rig.set("zoom_magnification", _was[1])
				rig.set("zoom_speed", _was[2])
			_was = []
		return
	if not is_instance_valid(rig):
		_was = []
		for c in (me as Node).get_children():
			if c is CameraRig:
				_was = [c, c.zoom_magnification, c.zoom_speed]
		if _was.is_empty():
			return
		rig = _was[0]
	# The zoom key keeps the whole zoom, the mouse gets a slight one. It only changes over while it's zoomed out, or the picture jumps.
	if float(rig.get("zoom")) <= 0.0:
		var key := Input.is_action_pressed(&"zoom") and not Input.is_action_pressed(&"zoom_mouse")
		rig.set("zoom_magnification", _was[1] if key else CLOSER)
		rig.set("zoom_speed", _was[2] if key else 1.0 / RAISE)

func _dot(hide: float) -> void:
	if not is_instance_valid(_hud):
		if hide <= 0.0:
			return
		var sc := get_tree().current_scene
		for n in sc.get_children() if sc else []:
			if n is CanvasLayer and "slots" in n and n.get("_view") is CanvasItem:
				_hud = n.get("_view")
		if not is_instance_valid(_hud):
			return
	if _shade == null:
		_shade = ShaderMaterial.new()
		_shade.shader = Shader.new()
		_shade.shader.code = HIDE
	if hide > 0.0:
		if _hud.material == null:
			_hud.material = _shade
		_shade.set_shader_parameter(&"k", hide)
	elif _hud.material == _shade:
		_hud.material = null

# ---------- one hand on the wheel ----------

func _drive(from: Node, b: RigidBody3D, me: Node3D, dt: float) -> void:
	var hold := _wheel(me) if wheel_on and not bool(from.call("_left_busy")) and not bool(from.get("_r_down")) and float(from.get("_look")) <= 0.05 else []
	_w = move_toward(_w, 1.0 if not hold.is_empty() else 0.0, dt / 0.2)
	if hold.is_empty():
		return               # to load it he needs both hands
	var wheel := hold[0] as Node3D
	(me.get("hand_anchor") as Array)[0] = wheel
	(me.get("hand_local") as Array)[0] = hold[1]
	for s in me.find_children("*", "CharacterStandIn", true, false):
		var hands: Array = s.get("hands")
		if hands.size() > 0 and is_instance_valid(hands[0]):
			var to: Vector3 = CharacterStandIn._drawn(wheel) * (hold[1] as Vector3)
			hands[0].global_position = (hands[0].global_position as Vector3).lerp(to, smoothstep(0.0, 1.0, _w))
	var grip := from.get_parent().get_node_or_null(^"Grab/Grip")
	if grip and grip.get("poses") is Dictionary:
		(grip.get("poses") as Dictionary).erase("l")

# Where the left hand of whoever drives is: [the steering wheel, the place on it].
static func _wheel(me: Node3D) -> Array:
	var seat: Variant = me.get("seat")
	var car: Variant = seat.get("vehicle") if is_instance_valid(seat) else null
	if not is_instance_valid(car) or not car.has_method("driver") or not is_same(car.call("driver"), me) or not car.has_method("hand_targets"):
		return []
	var t: Array = car.call("hand_targets", me)
	return t[0] if t.size() > 0 and t[0] is Array and (t[0] as Array).size() == 2 and is_instance_valid(t[0][0]) and t[0][0] is Node3D else []
