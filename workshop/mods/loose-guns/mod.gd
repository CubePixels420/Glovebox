extends Node
# Guns work while you carry them, not only in shooting position. The game's own gun scripts do all the work; these only let them.

const GUN := "res://addons/tld_items/tld_firearm.gd"
const AIRGUN := "res://addons/tld_items/tld_airgun.gd"
const BOW := "res://addons/tld_items/tld_exhaustbow.gd"

var glovebox: Node
var guns: Array[GDScript] = []

# The machine pistol's loose magazines are ammo boxes here: four magazines in each.
const MAG_SCENE := "res://assets/items/pickupable/ammo/geppityu_ammo/geppityu_ammo.tscn"
const BOX := Vector3(0.150, 0.070, 0.105)
static var _box_mesh: ArrayMesh

func _ready() -> void:
	var here := (get_script() as Script).resource_path.get_base_dir()
	get_tree().node_added.connect(_boxed)
	for e: Array in [["firearm.gd", GUN], ["airgun.gd", AIRGUN], ["bow.gd", BOW]]:
		var s := load(here.path_join(e[0])) as GDScript if ResourceLoader.exists(e[1]) else null
		if s and s.can_instantiate():
			s.take_over_path(e[1])
			guns.append(s)
		else:
			glovebox.say("%s didn't load, so that gun works the usual way." % e[0])
	glovebox.add_switch("loose_guns", "Shoot guns you carry", "Fire and reload without pressing Tab first. The shot goes where the gun points.", true, func(on: bool) -> void:
		for s in guns:
			if "loose_on" in s:
				s.set("loose_on", on))

func _boxed(n: Node) -> void:
	if n is Node3D and n.scene_file_path == MAG_SCENE:
		_box_up.call_deferred(n)

func _box_up(n: Variant) -> void:
	if not is_instance_valid(n) or not n.is_inside_tree() or n.has_node(^"AmmoBox"):
		return
	for m: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		m.visible = false
		m.set_meta(&"look_hidden", true)
	var b := MeshInstance3D.new()
	b.name = "AmmoBox"
	b.mesh = _make_box()
	b.set_meta(&"tld_no_wear", true)
	n.add_child(b)
	var body := n as Node
	while body and not body is RigidBody3D:
		body = body.get_parent()
	if body == null:
		return
	if not body.has_meta(&"fa_rounds"):
		body.set_meta(&"fa_rounds", 120)
	var first := true
	for c: CollisionShape3D in body.find_children("*", "CollisionShape3D", true, false):
		if not first:
			c.disabled = true
			continue
		first = false
		var s := BoxShape3D.new()
		s.size = BOX
		c.shape = s
		c.global_transform = b.global_transform

static func _make_box() -> ArrayMesh:
	if _box_mesh:
		return _box_mesh
	var card := StandardMaterial3D.new()
	card.albedo_color = Color(0.34, 0.33, 0.22)
	card.roughness = 0.92
	var label := StandardMaterial3D.new()
	label.roughness = 0.85
	var f := "res://glovebox/mods/loose-guns/ammo_box.jpg"
	var im := Image.load_from_file(f) if FileAccess.file_exists(f) else null
	if im:
		im.generate_mipmaps()
		label.albedo_texture = ImageTexture.create_from_image(im)
		label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	else:
		label.albedo_color = card.albedo_color
	var h := BOX * 0.5
	_box_mesh = ArrayMesh.new()
	# [middle, right, up, part of the picture]
	var sides := [[Vector3(0, h.y, 0), Vector3(h.x, 0, 0), Vector3(0, 0, -h.z), Rect2(0, 0, 1, 0.5)], [Vector3(0, 0, h.z), Vector3(h.x, 0, 0), Vector3(0, h.y, 0), Rect2(0, 0.5, 1, 0.34)], [Vector3(0, 0, -h.z), Vector3(-h.x, 0, 0), Vector3(0, h.y, 0), Rect2(0, 0.5, 1, 0.34)],
		[Vector3(h.x, 0, 0), Vector3(0, 0, -h.z), Vector3(0, h.y, 0), Rect2(0, 0.84, 0.5, 0.16)], [Vector3(-h.x, 0, 0), Vector3(0, 0, h.z), Vector3(0, h.y, 0), Rect2(0, 0.84, 0.5, 0.16)], [Vector3(0, -h.y, 0), Vector3(h.x, 0, 0), Vector3(0, 0, h.z), Rect2(0.5, 0.84, 0.5, 0.16)]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for q: Array in sides:
		var mid: Vector3 = q[0]
		var a: Vector3 = q[1]
		var u: Vector3 = q[2]
		var r: Rect2 = q[3]
		var p := [[mid - a + u, r.position], [mid + a + u, Vector2(r.end.x, r.position.y)], [mid + a - u, r.end], [mid - a - u, Vector2(r.position.x, r.end.y)]]
		for i: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(mid.normalized())
			st.set_uv(p[i][1])
			st.add_vertex(p[i][0])
	st.set_material(label)
	st.commit(_box_mesh)
	return _box_mesh
