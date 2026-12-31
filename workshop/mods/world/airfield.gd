extends "res://addons/tld_items/tld_buildings.gd"
# Old airfields, very far apart: a rusty hangar, a dirt strip along the road, and now and then a helicopter. The game puts them up the same
# way as its own buildings, this only says where, and what's there.

const DIR_ := "res://glovebox/mods/world/"
const SCENE := DIR_ + "airfield.tscn"
const HELI := "res://glovebox/mods/heli/heli.tscn"
const PLANE := "res://glovebox/mods/plane/plane.tscn"
const EVERY := 480.0         # hundreds of metres between two of them
const FAR := 62.0            # metres from the middle of the road to the middle of the strip
const LONG := 290.0
const SITE := Vector3(-15, 0, -44)         # where the hangar stands, from the middle of the strip
const PAD := Vector3(22, 0, 9)             # and from the hangar
const STAND := Vector3(-20, 0, 12)         # the plane's
const KEY_AIR := 910000000
const KEY_PLANE := 920000000
const PICK := "res://assets/items/pickupable/"
const MADE_OF := { "h_sheet": "res://assets/items/buildings/buildings_road_desert/turrethaz/rusted_plates_1024_diffuse.tres", "h_wall": "res://assets/items/buildings/buildings_road_desert/turrethaz/rusted_plates_1024_diffuse.tres",
	"h_patch": "res://assets/shared/materials/metal2_3_old.tres", "h_red": "res://assets/shared/materials/metal4_rusty.tres", "h_wall2": "res://assets/shared/materials/metal4_rusty.tres", "h_iron": "res://assets/shared/materials/darkmetal4_rusty.tres",
	"h_slab": "res://assets/items/buildings/buildings_road_desert/_shared/oh_beton.tres", "h_wood": "res://assets/items/buildings/_shared/wood_fa.tres", "h_yellow": "res://assets/items/pickupable/cans/oil_can/yellowrusty111111111.tres", "h_dark": "res://assets/shared/materials/darkrubber.tres" }
const LINEN := "res://assets/items/cars/targonca/targonca_videoblocks-dirty-linen-fabric-closeup-background_s6k2c181_thumbnail-full01.jpg"
# Where things lie, from the hangar: on the bench, under it, on the shelf, on the floor.
const SPOTS := { "Bench0": Vector3(-5.3, 0.98, -6.4), "Bench1": Vector3(-5.35, 0.98, -5.8), "Bench2": Vector3(-5.25, 0.98, -5.1), "Bench3": Vector3(-5.4, 0.98, -4.4), "Under0": Vector3(-5.35, 0.40, -5.9), "Under1": Vector3(-5.35, 0.40, -4.4),
	"Shelf0": Vector3(5.75, 0.13, -7.3), "Shelf1": Vector3(5.75, 0.13, -6.2), "Shelf2": Vector3(5.75, 0.78, -7.2), "Shelf3": Vector3(5.75, 0.78, -6.0), "Shelf4": Vector3(5.75, 1.43, -6.9), "Shelf5": Vector3(5.75, 1.43, -6.1),
	"Floor0": Vector3(-5.6, 0.08, 1.4), "Floor1": Vector3(-5.2, 0.08, 2.5), "Floor2": Vector3(5.6, 0.08, -3.6), "Floor3": Vector3(5.4, 0.08, 4.8), "Can0": Vector3(10.2, 0.03, -0.9), "Can1": Vector3(12.9, 0.03, -1.0), "Can2": Vector3(12.8, 0.03, -4.9), "Stand": Vector3(2.8, 0.75, -6.2) }

static var often := 1.0
static var _scene: PackedScene       # keeps it known to the game under that name

var _plans := {}             # slot: { seg, at } or {} where there's no room

# ---------- the place itself ----------

static func prepare() -> void:
	if _scene != null or not FileAccess.file_exists(DIR_ + "airfield.glb"):
		return
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(FileAccess.get_file_as_bytes(DIR_ + "airfield.glb"), "", st) != OK:
		return
	var got := doc.generate_scene(st) as Node3D
	var top := Node3D.new()
	top.name = "Airfield"
	var site := Node3D.new()
	site.name = "Site"
	site.position = SITE
	top.add_child(site)
	var mats := {}
	for m: MeshInstance3D in got.find_children("*", "MeshInstance3D", true, false):
		var own := ArrayMesh.new()
		for i in m.mesh.get_surface_count():
			var t := SurfaceTool.new()
			t.create_from(m.mesh, i)
			t.generate_tangents()
			t.commit(own)
			own.surface_set_material(i, _same_look(m.mesh.surface_get_material(i), mats))
		var n := str(m.name)
		if n == "Tire":
			_tires(top, own)
			continue
		var c := MeshInstance3D.new()
		c.name = n
		c.mesh = own
		c.position = m.position
		site.add_child(c)
		if n in ["Inner", "Cloth"]:
			continue
		var b := StaticBody3D.new()
		b.name = "Solid"
		var cs := CollisionShape3D.new()
		var sh := own.create_trimesh_shape()
		sh.backface_collision = n == "Shell"      # that one is thin and you walk on both sides of it
		cs.name = "Shape"
		cs.shape = sh
		b.add_child(cs)
		c.add_child(b)
	got.free()
	var spots := Node3D.new()
	spots.name = "Spots"
	site.add_child(spots)
	for k: String in SPOTS:
		var s := Node3D.new()
		s.name = k
		s.position = SPOTS[k]
		spots.add_child(s)
	for n in top.find_children("*", "", true, false):
		n.owner = top
	_scene = PackedScene.new()
	_scene.pack(top)
	top.free()
	_scene.take_over_path(SCENE)

static func _same_look(was: Material, mats: Dictionary) -> Material:
	var n := was.resource_name if was else ""
	if mats.has(n):
		return mats[n]
	var out := was
	var p := str(MADE_OF.get(n, ""))
	if p != "" and ResourceLoader.exists(p):
		out = load(p) as Material
	elif was is StandardMaterial3D:
		(was as StandardMaterial3D).metallic = 0.0
		(was as StandardMaterial3D).roughness = 0.95
		if n in ["h_cloth", "h_white"] and ResourceLoader.exists(LINEN):
			(was as StandardMaterial3D).albedo_texture = load(LINEN)
	mats[n] = out
	return out

# Old tires, half in the ground, show where the strip is.
static func _tires(top: Node3D, mesh: Mesh) -> void:
	var all := Node3D.new()
	all.name = "Edges"
	top.add_child(all)
	for i in 22:
		var x := -125.0 + 25.0 * (i / 2)
		var c := MeshInstance3D.new()
		c.name = "Edge%d" % i
		c.mesh = mesh
		c.position = Vector3(x + sin(i * 2.3) * 0.8, 0.02 + 0.03 * sin(i * 1.7), 9.5 if i % 2 == 0 else -9.5)
		c.basis = Basis(Vector3.UP, i * 1.3) * Basis(Vector3.RIGHT, sin(i * 3.1) * 0.16)
		all.add_child(c)

# ---------- where ----------

func _ready() -> void:
	only = ["airfield"]          # so the game doesn't take it for its row of ordinary buildings
	super()
	only = []

func _rand(j: int, k: int) -> float:
	return float(hash([world_seed, j, k, "glovebox_airfield"]) & 16777215) / float(16777216)

func _kind(_j: int) -> String:
	return "airfield"

func _scene_of(_j: int) -> String:
	return SCENE

func _spacing() -> float:
	return EVERY / clampf(often, 0.1, 5.0)

func _slot_reach() -> float:
	return 5200.0

# Halfway between two ordinary buildings, so it never stands in one.
func _seg_first(j: int) -> int:
	var seg := (float(j) + (_rand(j, 2) - 0.5) * 0.6) * _spacing()
	var b := get_parent().get_node_or_null(^"Buildings") if get_parent() else null
	if b == null:
		return roundi(seg)
	var m := floori(seg / float(b.call("_spacing")))
	return (int(b.call("_seg_first", m)) + int(b.call("_seg_first", m + 1))) / 2

func _seg0(j: int) -> int:
	return _seg_first(j)

func _segment_of(j: int) -> int:
	return int(_plans[j].seg) if _plans.has(j) and not (_plans[j] as Dictionary).is_empty() else _seg_first(j)

func _want(j: int, w: Vector3) -> bool:
	if often <= 0.0 or absi(_seg_first(j) - int(road.call("_nearest", 991177, w))) > 70:
		return false
	return super(j, w)

func _place_ready(j: int) -> bool:
	if j == 0:
		return false
	if _plans.has(j):
		return true
	var s := _seg_first(j)
	if not (_reached(s - 16) and _reached(s + 16)):
		_ahead.append(s - 16)
		_ahead.append(s + 16)
		return false
	if road.get("tunnels") == true and not _want_tunnels(float(s - 16) * ROAD_SEG, float(s + 16) * ROAD_SEG):
		return false
	_plans[j] = _find_place(s)
	return true

# The flattest bit of ground beside a straight bit of road.
func _find_place(s0: int) -> Dictionary:
	var gen: Object = _generator()
	var best := {}
	var least := 60.0
	for n in 17:
		var s := s0 + (n + 1) / 2 * (1 if n % 2 == 0 else -1)
		if road.get("tunnels") == true and not (road.call("_tunnels_in", (float(s) - 2.5) * ROAD_SEG, (float(s) + 3.5) * ROAD_SEG) as Array).is_empty():
			continue
		var l: Array = road.call("_line", s, 0.5)
		var fwd := ((l[1] as Vector3) * Vector3(1, 0, 1)).normalized()
		for side: float in [1.0, -1.0]:
			var out := Vector3(-fwd.z, 0, fwd.x) * side
			var c: Vector3 = (l[0] as Vector3) + out * FAR
			var bad := 0.0
			for q in range(s - 4, s + 6):
				var rel := ((road.call("_frame", q) as Array)[0] as Vector3) - c
				if absf(rel.dot(fwd)) < LONG * 0.5 + 25.0:
					var gap := -rel.dot(out)
					bad += maxf(52.0 - gap, 0.0) * 3.0
			if gen:
				for x: float in [-140.0, -70.0, 0.0, 70.0, 140.0]:
					for z: float in [-15.0, 20.0, 60.0]:
						var p := c + fwd * x + out * z
						bad += absf(float(gen.call("height", p.x, p.z)) - (l[0] as Vector3).y) / 4.0
			for x: float in [-140.0, 0.0, 140.0]:
				for z: float in [0.0, 50.0]:
					if _on_rail(c + fwd * x + out * z, s):
						bad += 100.0
			if bad < least:
				least = bad
				best = { seg = s, at = Transform3D(Basis.looking_at(out, Vector3.UP), Vector3(c.x, (l[0] as Vector3).y - 0.05, c.z)) }
	return best

func _at_junction(j: int) -> bool:
	return often <= 0.0 or j == 0 or (_plans.get(j, {}) as Dictionary).is_empty() or super(j)

func _by_road(_j: int) -> bool:
	return false

func _exact(_j: int) -> bool:
	return true

func _place_of(j: int) -> Transform3D:
	return (_plans[j] as Dictionary).get("at", Transform3D()) if _plans.has(j) else Transform3D()

func _level(b: Node3D, _box: AABB, _road := false) -> void:
	if not ResourceLoader.exists(MODIFIER_SCRIPT) or _generator() == null:
		return
	for q: Array in [["Level", 0, Vector2(LONG, 96), Vector3(0, 0, -19), -1], ["Strip", 3, Vector2(262, 15), Vector3.ZERO, 1], ["Yard", 3, Vector2(46, 22), Vector3(-2, 0, -21), 1]]:
		var m := Node3D.new()
		m.set_script(load(MODIFIER_SCRIPT))
		m.name = q[0]
		m.set("shape", 0)
		m.set("mode", q[1])
		m.set("size", q[2])
		m.set("falloff", 26.0)
		m.set("priority", 15)
		if q[4] >= 0:
			m.set("paint", q[4])
			m.set("paint_falloff", 4.0)
		b.add_child(m)
		m.position = q[3]

# ---------- what's there ----------

func _needs(j: int) -> Array[String]:
	var out: Array[String] = []
	for e: Array in _loot_plan(j):
		if not out.has(str(e[1])):
			out.append(str(e[1]))
	return out

func _loot_plan(j: int) -> Array:
	var out := []
	var things := [["Bench0", "ammo/screwdriver/screwdriver", 0.7], ["Bench1", "cans/oil_can/oil_can", 0.7], ["Bench2", "cleaning/paint_spray/paint_spray", 0.5], ["Bench3", "cleaning/sponge/sponge", 0.4], ["Under0", "cans/vodor/vodor", 0.5],
			["Under1", "melee/crowbar/crowbar", 0.4], ["Shelf0", "cans/benzineskanna/benzineskanna", 0.7], ["Shelf1", "cans/oil_can/oil_can", 0.5], ["Floor0", "cans/barrel/barrel", 0.8], ["Floor1", "cans/barrel/barrel", 0.5], ["Floor3", "melee/shovel/shovel", 0.4],
			["Can0", "cans/benzineskanna/benzineskanna", 0.9], ["Can1", "cans/benzineskanna/benzineskanna", 0.6], ["Can2", "cans/barrel/barrel", 0.7], ["Shelf4", "firearm/revolver/revolver", 0.15], ["Shelf5", "ammo/revolver_ammo/revolver_ammo", 0.3]]
	for i in things.size():
		var t: Array = things[i]
		var p := PICK + str(t[1]) + ".tscn"
		if _rand(j, 100 + i) < float(t[2]) and ResourceLoader.exists(p):
			out.append(["Site/Spots/" + str(t[0]), p, "a%d" % i, { min = 5.0, max = 20.0, kinds = [[0, 1.0]] } if str(t[1]).contains("benzin") else {}])
	for k in ["Shelf2", "Shelf3"]:
		var food := _pick_cat("food", j, 300 + str(k).hash() % 50, 0)
		if food != "" and ResourceLoader.exists(food):
			out.append(["Site/Spots/" + str(k), food, str(k), {}])
	return out

func _workers(_j: int, _b: Node3D) -> void:
	pass

func _stop_car(_j: int, _b: Node3D) -> void:
	pass

func _stop_car_path(_j: int) -> String:
	return ""

func _garage_cars(_j: int, _b: Node3D) -> void:
	pass

func _trailers(_j: int, _b: Node3D) -> void:
	pass

func _battery_loot(_j: int, _b: Node3D) -> void:
	pass

# Often there's no helicopter. When there is, mostly something is missing. Once in a while it's complete, with a full tank. The same goes
# for the old plane on the other side of the hangar.
func _lot_cars(j: int, b: Node3D) -> void:
	_park(j, b, HELI, KEY_AIR, PAD, 700, 0.4, 0.86)
	_park(j, b, PLANE, KEY_PLANE, STAND, 730, 0.45, 0.80)

func _park(j: int, b: Node3D, what: String, key: int, spot: Vector3, dice: int, none: float, whole: float) -> void:
	var net := get_node_or_null(^"/root/Net")
	if net and net.call("is_online") and not net.call("is_server") or _cars_done.has(key + j) or not ResourceLoader.exists(what):
		return
	var r := _rand(j, dice)
	if r < none:
		_cars_done[key + j] = true
		return
	# Not before the ground has got its new shape, or that would throw it over.
	var at := b.global_transform * (SITE + spot)
	var calm := 0
	while calm < 3:
		await get_tree().create_timer(0.5).timeout
		if not is_instance_valid(b) or not b.is_inside_tree() or _cars_done.has(key + j):
			return
		at = b.global_transform * (SITE + spot)
		var land := get_tree().get_first_node_in_group(&"alapok_terrain")
		var ok: bool = land == null or not land.has_method("collision_settled_at") or bool(land.call("collision_settled_at", at, 8.0))
		calm = calm + 1 if ok else 0
	_cars_done[key + j] = true
	var h := _bring(what, b.global_transform * Transform3D(Basis(Vector3.UP, PI + (_rand(j, dice + 1) - 0.5)), SITE + spot + Vector3(0, 0.25, 0)), {})
	if h:
		_leave_out(h, j, r > whole, b, dice, what == HELI)

func _bring(path: String, xf: Transform3D, data: Dictionary) -> Node3D:
	var net := get_node_or_null(^"/root/Net")
	if net and net.call("is_online"):
		return net.call("spawn", path, xf, 1, data) as Node3D
	var n := (load(path) as PackedScene).instantiate() as Node3D
	if not data.is_empty() and n.has_method("setup"):
		n.call("setup", data)
	get_parent().add_child(n, true)
	n.global_transform = xf
	n.reset_physics_interpolation()
	return n

func _leave_out(h: Node3D, j: int, complete: bool, b: Node3D, dice: int, jet: bool) -> void:
	for i in 20:
		await get_tree().physics_frame
	if not is_instance_valid(h) or not h.is_inside_tree():
		return
	h.set("fuel", float(h.get("fuel_cap")) * (0.9 if complete else 0.01 + 0.05 * _rand(j, dice + 10)))
	if complete:
		return
	h.set("coolant", float(h.get("coolant_cap")) * 0.3 * _rand(j, dice + 11))
	h.set("oil", float(h.get("oil_cap")) * 0.4)
	var works: Object = h.get("works")
	var mounts: Array = h.get("mounts")
	if works == null:
		return
	# The engine is out in two of three, and in half of those it lies on the stand in the hangar. The radiator is gone now and then too.
	if _rand(j, dice + 12) < 0.66:
		var e := mounts.find(works.get("engine_mount"))
		if e >= 0:
			var stand := _rand(j, dice + 13) < 0.5
			var P: GDScript = load("res://glovebox/mods/fast-parts/jet.gd") if FileAccess.file_exists("res://glovebox/mods/fast-parts/jet.gd") else null
			h.call("_change_mount", e, false, Color.WHITE)
			if stand and jet and P and is_instance_valid(b) and b.is_inside_tree():
				_bring("res://addons/tld_items/car01_part.tscn", b.global_transform * Transform3D(Basis(), SITE + (SPOTS.Stand as Vector3) + Vector3(0, 0.05, 0)), P.call("data"))
	elif _rand(j, dice + 14) < 0.8:
		var c := mounts.find(works.get("coolant_mount"))
		if c >= 0:
			h.call("_change_mount", c, false, Color.WHITE)
