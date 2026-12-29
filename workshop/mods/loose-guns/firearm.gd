extends "res://addons/tld_items/tld_firearm.gd"
# The game's guns, also while they're carried loosely.

const Hold := preload("hold.gd")

static var loose_on := true
const KICK := 1.6        # how hard a shot throws the gun back in your hands, for each kilogram

func _loose() -> RigidBody3D:
	var it := _interactor()
	if not loose_on or it == null or not is_instance_valid(it.held) or it.held_mode != Interactor.CarryMode.PHYSICS or it.held.has_meta(&"climb_hidden"):
		return null
	return it.held if kind_of(it.held) != "" else null

func _held() -> RigidBody3D:
	var b := super()
	return b if b else _loose()

# Where it's carried is up to the player, so it isn't put in shooting position. The hands do go where they belong on it.
func _pose(b: RigidBody3D, dt: float) -> void:
	if b != _loose():
		super(b, dt)
	elif Hold.can(self, b):
		_hands(b, _grip(b, "RHPos", Vector3.ZERO))

# Backwards along the barrel, which is how the game asks for it.
func cam_fwd() -> Vector3:
	var b := _loose()
	return b.global_basis.z.normalized() if b else super()

func _ray(b: RigidBody3D, from: Vector3, dir: Vector3, energy: float, first: bool) -> void:
	var cam := get_viewport().get_camera_3d()
	if b == _loose() and cam:
		dir = (b.global_basis.orthonormalized() * (cam.global_basis.orthonormalized().inverse() * dir)).normalized()
		var g := _root(b)
		var muzzle := g.get_node_or_null(NodePath(str(_w(b).muzzle))) as Node3D if g else null
		from = muzzle.global_position if muzzle else b.global_position
		if first:
			b.apply_impulse(-dir * b.mass * KICK, from - b.global_position)
	super(b, from, dir, energy, first)
