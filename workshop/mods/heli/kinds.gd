extends RefCounted
# How another mod adds a kind of helicopter of its own. Flying, the engine, fuel, damage, dust, sounds, lights, gauges, parachutes, saving
# and playing together come from heli.gd. The other mod brings its model and says what's different.
#
# In its mod.gd:
#	(load("res://glovebox/mods/heli/kinds.gd") as GDScript).call("add", self, { ... })
# with
#	dir       its folder, with a slash at the end
#	scene     the name the game knows it by, such as dir + "heli-army.tscn". There is no such file, it's made here
#	script    its ship.gd: extends "res://glovebox/mods/heli/heli.gd" and overrides what stands under "what makes it this one" in there
#	name      the name of its node
#	label, about, picture    for the spawn list
#	files     its models, such as ["ship.glb"]. The names of the nodes in there are the ones heli.glb has
#	borrow    { name: Transform3D }: pieces of the first helicopter's cabin, and how each of them has to be moved. What's in `files` wins
#	found     where it can be found in the world, like glovebox.items[-1]["found"]. Left out: nowhere

const Model := preload("model.gd")

static var made := {}        # scene: PackedScene. It keeps them known to the game

static func add(mod: Node, o: Dictionary) -> void:
	var glovebox: Node = mod.get("glovebox")
	Model.add(o.dir, o.files, o.get("borrow", {}))
	Model.start(o.dir)
	glovebox.call("add_item", o.label, o.scene, o.about, "Vehicles")
	var item: Dictionary = (glovebox.get("items") as Array)[-1]
	item["found"] = o.get("found", { chance = 0.0 })
	if FileAccess.file_exists(str(o.get("picture", ""))):
		item["picture"] = o.picture
	# Other mods change what a car is while they load, so this waits for them.
	_make.call_deferred(o)

static func _make(o: Dictionary) -> void:
	var s := load(o.script) as GDScript
	if s == null or not s.can_instantiate():
		return
	var c := RigidBody3D.new()
	c.name = o.name
	c.set_script(s)
	var p := PackedScene.new()
	p.pack(c)
	c.free()
	p.take_over_path(o.scene)
	made[o.scene] = p
