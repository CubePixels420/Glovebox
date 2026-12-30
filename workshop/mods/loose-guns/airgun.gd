extends "res://addons/tld_items/tld_airgun.gd"
# The game's air rifle, also while it's carried loosely.

const Hold := preload("hold.gd")

static var loose_on := true
var _eye: Camera3D

func _loose() -> RigidBody3D:
	var it := _interactor()
	if not loose_on or it == null or not is_instance_valid(it.held) or it.held_mode != Interactor.CarryMode.PHYSICS or it.held.has_meta(&"climb_hidden"):
		return null
	return it.held if is_gun(it.held) else null

func _held() -> RigidBody3D:
	var b := super()
	return b if b else _loose()

func _process(dt: float) -> void:
	if _loose() == null:
		super(dt)
		return
	_flush_state(dt)
	if _r_down and is_instance_valid(player):
		player.set("look_locked", true)
	var b := _loose()
	if Hold.can(self, b):
		_hands(b, _grip(b, "RHPos", Vector3(0, -0.03, 0.2)))

# The game shoots from the middle of the view, so for this one moment the view is the barrel.
func fire() -> void:
	var b := _loose()
	var cam := get_viewport().get_camera_3d()
	if b == null or cam == null:
		super()
		return
	if _eye == null:
		_eye = Camera3D.new()
		_eye.name = "GloveboxBarrel"
		add_child(_eye)
	_eye.global_transform = Transform3D(b.global_basis.orthonormalized(), b.global_position)
	_eye.make_current()
	super()
	cam.make_current()

const Shield := preload("shield.gd")

# Not through a partition.
func hit_player(o: Node, at: Vector3, dir: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam:
		var wall: Dictionary = Shield.first(get_tree(), cam.global_position, at)
		if not wall.is_empty():
			_hit_fx_all("res://assets/shared/sounds/collide06.ogg", wall.at, -10.0, 0.0, dir)
			_play("res://assets/shared/sounds/collide06.ogg", wall.at, -10.0)
			return true
	return super(o, at, dir)
