extends "res://addons/tld_items/tld_attachable.gd"
# Holds one welded thing where it was welded, on every player's computer by itself. The table in mod.gd says what's welded where.

var place := Transform3D()   # on the thing it's welded to
var car: PhysicsBody3D = null

func _ready() -> void:
	super()
	name = &"GloveboxWeld"
	remove_from_group(&"saveable")
	var net := get_node_or_null(^"/root/Net")
	if net and net.has_signal(&"player_joined") and net.is_connected(&"player_joined", _on_joined):
		net.disconnect(&"player_joined", _on_joined)

func hold(target: Node3D, at: Transform3D) -> void:
	rigid = true
	sits = true
	place = Transform3D(at.basis.orthonormalized(), at.origin)
	var hang := _underside()
	_attach(str(get_tree().current_scene.get_path_to(target)), place * hang, target.global_basis.orthonormalized() * place.basis)
	_local_basis = place.basis
	body.remove_meta(&"carry_frozen")      # nobody pulls it off by hand
	var n: Node = target
	while n and not n is PhysicsBody3D:
		n = n.get_parent()
	car = n as PhysicsBody3D
	if car and car != target:
		body.add_collision_exception_with(car)
	body.set_meta(&"glovebox_welded", true)

func free_it() -> void:
	if body and is_instance_valid(body):
		body.remove_meta(&"glovebox_welded")
		_unlink()
		if attached:
			_detach()
		if car and is_instance_valid(car) and body.is_inside_tree():
			var b := body
			var c := car
			get_tree().create_timer(1.0).timeout.connect(func() -> void:
				if is_instance_valid(b) and is_instance_valid(c):
					b.remove_collision_exception_with(c))
	queue_free()

# Things welded onto welded things go along in the right order.
func _under() -> Node:
	if attached and is_instance_valid(_target):
		var a := _target.get_node_or_null(^"GloveboxWeld")
		if a and a != self and bool(a.get("attached")):
			return a
	return super()

func detach() -> void:
	pass                     # only the torch does that

func _detach_remote() -> void:
	pass

func _on_joined(_peer: int) -> void:
	pass
