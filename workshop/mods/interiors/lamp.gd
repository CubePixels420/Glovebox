extends Area3D
# The switch on an inside lamp that has none. The game puts one on the lamp it finds in its usual place, but the convertible's lamp hangs
# on its soft top and the starter car's sits somewhere else, so you only got the door or the seat behind it. It works like the game's own:
# same text, same click, same light, off when the battery is empty.

const NAME := "Spot_interior_light"      # the game saves and shares switches with this name
const CLICK := "res://assets/items/cars/_shared/loff02.ogg"
const SIZE := 0.07
const SUNK := 0.12           # so far the lamp may sit in the roof or the pillar
const AIM := 0.06

var car: Node3D
var glass: MeshInstance3D
var light: OmniLight3D
var button: Usable
var vehicle: Node:           # what you end up aiming at
	get: return button
var _t := 0.0
var _lit := false

static func fit(car_: Node3D) -> int:
	var done := 0
	var have: Array = car_.find_children(NAME + "*", "Area3D", true, false).map(func(a: Node3D) -> Vector3: return _in(a, car_).origin)
	for l: Node3D in car_.find_children("InteriorLight*", "Node3D", true, false):
		if str(l.name).contains("Model") or str(l.name).contains("Collider") or l is Light3D:
			continue
		var at := _in(l, car_).origin
		if have.any(func(p: Vector3) -> bool: return p.distance_to(at) < 0.3):
			continue
		# The piece you see, which has to be where the lamp says it is.
		var best: MeshInstance3D = null
		var mid := Vector3.ZERO
		var near := 0.15
		for m: MeshInstance3D in ([l] if l is MeshInstance3D else []) + l.find_children("*", "MeshInstance3D", true, false):
			if m.mesh == null or not m.visible:
				continue
			var box := _in(m, car_) * m.get_aabb()
			if box.size.length() < 0.02:
				continue
			var c := box.get_center()
			var d := c.distance_to(at)
			if d < near:
				near = d
				best = m
				mid = c
		if best == null:
			continue
		var s: Area3D = (load("res://glovebox/mods/interiors/lamp.gd") as GDScript).new()
		s.set("car", car_)
		s.set("glass", best)
		# A second lamp gets a name of its own, or it would take over what was saved for the first one.
		s.name = NAME if have.is_empty() else StringName(NAME + "_rear")
		s.call("_make", l, _in(l, car_).affine_inverse() * mid)
		have.append(at)
		done += 1
	return done

static func _in(n: Node, to: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	while n and n != to:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t

func _make(on: Node3D, at: Vector3) -> void:
	collision_layer = Layers.INTERACT
	collision_mask = 0
	monitoring = false
	position = at
	var size := maxf(_in(on, car).basis.get_scale().x, 0.01)
	scale = Vector3.ONE / size            # the lamp may be a scaled model
	var cs := CollisionShape3D.new()
	var b := SphereShape3D.new()
	b.radius = SIZE
	cs.shape = b
	add_child(cs)
	button = Usable.new()
	button.mode = Usable.Mode.TOGGLE
	button.saveable = not car.has_method("_toggle_spots")      # that kind of car saves its switches itself
	button.text = "Interior light"
	add_child(button)
	button.toggled.connect(_switched)
	light = OmniLight3D.new()
	light.name = "CabinLight"
	light.light_color = Color(1.0, 0.85, 0.6)
	light.light_energy = 0.7
	light.omni_range = 2.2
	light.shadow_enabled = false
	light.visible = false
	add_child(light)
	add_to_group(&"aim_mesh")
	on.add_child(self)
	# A bit below the glass and towards the middle of the car, so the roof isn't all it shines on.
	var c := _in(on, car) * at
	light.position = _in(self, car).affine_inverse() * (c + Vector3(-signf(c.x) * 0.04 if absf(c.x) > 0.1 else 0.0, -0.05, 0))

func _power() -> bool:
	return not car.has_method("has_power") or bool(car.call("has_power"))

func _switched(on: bool) -> void:
	_show(on and _power())
	if ResourceLoader.exists(CLICK):
		var s := AudioStreamPlayer3D.new()
		s.stream = load(CLICK)
		s.unit_size = 2.0
		s.max_distance = 15.0
		add_child(s)
		s.finished.connect(s.queue_free)
		s.play()

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.25
	if button and is_instance_valid(car) and _lit != (button.on and _power()):
		_show(not _lit)

func _show(lit: bool) -> void:
	_lit = lit
	light.visible = lit
	if is_instance_valid(glass):
		var m: StandardMaterial3D = null
		if lit:
			m = StandardMaterial3D.new()
			m.albedo_color = Color(1.0, 0.9, 0.7)
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 1.5
		glass.material_override = m

# The game asks this last, so a door, a seat or the soft top right behind the lamp can't take it away. Only from inside the car.
func aim_t(from: Vector3, dir: Vector3, most: float) -> float:
	if not is_inside_tree() or not is_visible_in_tree() or not is_instance_valid(car):
		return INF
	var body: Variant = car.get("_body_box")
	if body is AABB and not (body as AABB).has_point(car.global_transform.affine_inverse() * from):
		return INF
	var to := global_position - from
	var along := to.dot(dir)
	if along < 0.0 or along > most + SUNK or along > 1.3 or (to - dir * along).length() > AIM:
		return INF
	return along
