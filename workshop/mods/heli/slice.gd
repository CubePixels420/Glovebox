extends Node3D
# Whoever gets into a turning rotor. Up at the big one that means standing on the roof, or a helicopter that comes down low or lies over;
# the small one at the tail turns at the height of your chest. It takes you apart at the waist, or takes your head if that's all it reaches.
# Every game looks after its own player and says so the way the game does, so it needs nothing of its own over the net.

var HUB := Vector3(0, 3.05, 0)
var REACH := 5.2
const CONE := 0.045
var TAIL := Vector3(0.36, 2.10, 6.30)
var TAIL_REACH := 0.92
const SHARP := 0.25              # slower than this the blades only push
var why := "a helicopter's rotor"
const RAGDOLL := preload("res://addons/tld_items/tld_ragdoll.gd")
const BLOOD := preload("res://addons/tld_items/tld_blood.gd")
const SOUND := preload("res://addons/tld_items/tld_behead_sound.gd")
const LIVING := [&"tld_munkas", &"tld_wheelborg", &"tld_rabbit", &"tld_ratbug", &"tld_scorpion"]
const LEGS := ["pelvis", "thigh_l", "thigh_r", "calf_l", "calf_r"]

var heli: Node3D
var _tick := 0
var _dead := false
var _safe := 0.0                 # seconds after waking up in which the blades leave you alone
var _ask := 0.0                  # seconds in which a seat is asked for
var _seen := {}                  # bodies of other players that were looked at already

func _physics_process(dt: float) -> void:
	_tick += 1
	var needs := get_tree().current_scene.get_node_or_null(^"Needs") if get_tree().current_scene else null
	if needs == null or not is_instance_valid(heli):
		return
	_wakes(needs, dt)
	if float(heli.get("rotor")) < SHARP or heli.get("broken") == true:
		return
	for p: Node in get_tree().get_nodes_in_group(&"player"):
		if _safe <= 0.0 and p is Node3D and p.get("remote") != true and p.get("seat") == null and float(needs.get("_dead_t")) < 0.0:
			_me(p as Node3D, needs)
	if _tick % 4 == 0:
		_others(needs)
	if _tick % 3 == 0 and _host():
		_animals()

# You wake up next to the player who's nearest. If he sits in here that would be on top of the rotor, so you get a seat instead.
func _wakes(needs: Node, dt: float) -> void:
	_safe = maxf(_safe - dt, 0.0)
	var dead := float(needs.get("_dead_t")) >= 0.0
	var woke := _dead and not dead
	_dead = dead
	var me: Variant = needs.get("player")
	if not is_instance_valid(me) or not me is Node3D:
		return
	if woke and heli.global_position.distance_to((me as Node3D).global_position) < 30.0:
		_safe = 5.0
		if _with_mates(me):
			_ask = 3.0
			_tick = 0
	if _ask <= 0.0:
		return
	_ask -= dt
	if me.get("seat") != null:
		_ask = 0.0
		return
	if _tick % 30 != 1 and not woke:
		return
	var who: Array = heli.get("occupants")
	for i: int in range(1, who.size()) + [0]:
		if i < who.size() and not is_instance_valid(who[i]):
			heli.call("request_seat", me, i)
			return
	# Every seat is taken: on the ground beside it then.
	_ask = 0.0
	var at := heli.global_position + heli.global_basis.x.slide(Vector3.UP).normalized() * 7.0
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at + Vector3.DOWN * 600.0, Layers.WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		me.global_position = (hit.position as Vector3) + Vector3.UP * 0.3
		me.set("velocity", Vector3.ZERO)
		(me as Node3D).reset_physics_interpolation()

# Was it somebody in here you woke up next to? Then he's nearer than anybody outside.
func _with_mates(me: Node3D) -> bool:
	var who: Array = heli.get("occupants")
	var best := INF
	var here := false
	var net := get_node_or_null(^"/root/Net")
	if net == null or not net.get("entities") is Dictionary:
		return false
	for e: Variant in (net.get("entities") as Dictionary).values():
		var p: Variant = e.get("body") if is_instance_valid(e) else null
		if not is_instance_valid(p) or not p is Node3D or p == me or int(e.get("player_peer")) == 0:
			continue
		var d := (p as Node3D).global_position.distance_to(me.global_position)
		if d < best:
			best = d
			here = p in who
	return here and best < 12.0

func _host() -> bool:
	var net := get_node_or_null(^"/root/Net")
	return net == null or not bool(net.call("is_online")) or bool(net.call("is_server"))

# How high on a body of this height a blade goes through it, or -1.
func _through(feet: Vector3, tall: float, more := 0.0) -> float:
	if feet.distance_squared_to(heli.global_position) > 120.0:
		return -1.0
	var to := heli.global_transform.orthonormalized().affine_inverse()
	if heli.call("holds_at", to * (feet + Vector3.UP * 0.35)) or heli.call("holds_at", to * (feet + Vector3.UP * 0.8)):
		return -1.0                   # in the cabin, under the roof
	var n := maxi(int(tall / 0.12), 1)
	var best := -1.0
	for i in n + 1:
		var h := 0.08 + (tall - 0.08) * i / n
		var at := to * (feet + Vector3.UP * h)
		var out := Vector2(at.x, at.z).length()
		var up := HUB.y + out * CONE
		var hit := out < REACH + 0.12 + more and out > 0.12 and absf(at.y - up) < 0.10 + more
		if not hit:
			hit = absf(at.x - TAIL.x) < 0.24 + more and Vector2(at.y - TAIL.y, at.z - TAIL.z).length() < TAIL_REACH + 0.10 + more
		if hit and (best < 0.0 or absf(h - tall * 0.58) < absf(best - tall * 0.58)):       # as near the waist as it gets
			best = h
	return best

func _me(p: Node3D, needs: Node) -> void:
	var tall := 1.75
	if p.has_method("eye_position_physics"):
		tall = clampf((p.call("eye_position_physics") as Vector3).y - p.global_position.y + 0.12, 0.5, 2.0)
	var h := _through(p.global_position, tall)
	if h < 0.0:
		return
	var body := p.get_node_or_null(^"HumanModel") as Node3D
	var fling := _fling(p.global_position)
	var head := h > tall * 0.86
	var top: Node3D = null
	if not head and body and not Core.god_mode():
		top = RAGDOLL.make(body, fling + Vector3.UP * 2.2)
	needs.set("_fling", fling * 0.35)
	needs.call("hurt", 1000.0, why, head)
	var low: Variant = needs.get("_corpse")
	if is_instance_valid(top) and is_instance_valid(low) and low is Node3D:
		halve(low as Node3D, top)
	elif is_instance_valid(top):
		top.queue_free()

# The way the blades go there.
func _fling(at: Vector3) -> Vector3:
	var out := (at - heli.global_position) * Vector3(1, 0, 1)
	var v := out.normalized() * 2.5 + out.normalized().cross(Vector3.UP) * 3.5
	var own: Vector3 = heli.get("linear_velocity") if heli.get("linear_velocity") is Vector3 else Vector3.ZERO
	return v + own.limit_length(12.0) * 0.6

# Somebody else died in the rotor: their game sends the body, here it comes apart the same way.
func _others(needs: Node) -> void:
	var limp: Variant = needs.get("_theirs_limp")
	if not limp is Dictionary or (limp as Dictionary).is_empty():
		_seen.clear()
		return
	for peer: Variant in limp:
		var c: Variant = limp[peer]
		if not is_instance_valid(c) or _seen.has((c as Object).get_instance_id()):
			continue
		_seen[(c as Object).get_instance_id()] = true
		var low := c as Node3D
		if low.get_node_or_null(^"Head") != null or low.has_meta(&"halved") or _through(low.global_position, 1.8, 1.1) < 0.0:
			continue
		var who: Variant = needs.call("_player_of", peer)
		var body := (who as Node).get_node_or_null(^"HumanModel") as Node3D if is_instance_valid(who) else null
		var top: Node3D = RAGDOLL.make(body, _fling(low.global_position) + Vector3.UP * 2.2) if body else null
		if top:
			halve(low, top)

func _animals() -> void:
	for g: StringName in LIVING:
		for n: Node in get_tree().get_nodes_in_group(g):
			var a := n as Node3D
			if a == null or a.global_position.distance_squared_to(heli.global_position) > 100.0 or not a.has_method("hurt"):
				continue
			var small: bool = g != &"tld_munkas" and g != &"tld_wheelborg"
			if a is CharacterBody3D and not a.is_visible_in_tree():
				continue
			if _through(a.global_position, 0.3 if small else 1.75) >= 0.0:
				var v := _fling(a.global_position)
				BLOOD.burst(get_tree().current_scene as Node3D, a.global_position + Vector3.UP * (0.2 if small else 1.1), v.normalized(), 1.0)
				a.call("hurt", 2.0, v, 1.0)

# ---- in two

# Two of the same body lie in each other: the first keeps the legs, the second everything above the belt.
static func halve(low: Node3D, top: Node3D) -> void:
	low.set_meta(&"halved", true)
	var a := low.get("skel") as Skeleton3D
	var b := top.get("skel") as Skeleton3D
	var bone := a.find_bone("spine_02") if a else -1
	var hips := a.find_bone("pelvis") if a else -1
	if b == null or bone < 0 or hips < 0:
		top.queue_free()
		return
	var ph := a.get_bone_global_pose(hips)
	var ps := a.get_bone_global_pose(bone)
	var up := (ps.origin - ph.origin).normalized()
	var cut := ph.origin.lerp(ps.origin, 0.8)
	top.name = "TopHalf"
	# It goes when the other half goes. It can't be put under it: a body that's falling already would jump somewhere else.
	low.set_meta(&"top_half", top)
	low.tree_exiting.connect(top.queue_free)
	# The body isn't round and the spine isn't in the middle of it: the edge of the cut says where the lids go.
	var fore := (ph.basis * Vector3.BACK).slide(up).normalized()
	if absf(fore.dot(up)) > 0.5 or fore.length() < 0.5:
		fore = up.cross(Vector3.RIGHT).normalized()
	var on_it := Basis(up.cross(fore).normalized(), up, fore)
	var edges := [_keep(a, cut, on_it, false), _keep(b, cut, on_it, true)]
	_loose(a, false)
	_loose(b, true)
	for q: Array in [[a, hips, 1.0, edges[0]], [b, bone, -1.0, edges[1]]]:
		var sk: Skeleton3D = q[0]
		var att := BoneAttachment3D.new()
		att.bone_name = sk.get_bone_name(q[1])
		sk.add_child(att)
		var cap: MeshInstance3D = RAGDOLL._gore_cap(0.125)
		att.add_child(cap)
		# Where it was cut, seen from the bone it stays on.
		var edge: Rect2 = q[3]
		if edge.size.x < 0.05 or edge.size.y < 0.05:
			edge = Rect2(-0.14, -0.10, 0.28, 0.20)
		var mid_ := edge.get_center()
		var face := on_it if float(q[2]) > 0.0 else on_it * Basis(Vector3.BACK, PI)
		var at := Transform3D(face.scaled_local(Vector3(edge.size.x / 0.25, 1.0, edge.size.y / 0.25) * 0.97), cut + on_it * Vector3(mid_.x, -0.006 * float(q[2]), mid_.y))
		cap.transform = (sk.get_bone_global_pose(q[1])).affine_inverse() * at
		RAGDOLL._bleed(cap)
	var mid := a.global_transform * cut
	var world := low.get_tree().current_scene as Node3D
	for i in 3:
		BLOOD.burst(world, mid, Vector3(randf_range(-1, 1), 0.6, randf_range(-1, 1)).normalized(), 1.0)
	SOUND.play(low, mid)

# The parts of the ragdoll that belong to the other half go.
static func _loose(sk: Skeleton3D, upper: bool) -> void:
	for p: Node in sk.find_children("*", "PhysicalBone3D", true, false):
		var pb := p as PhysicalBone3D
		if (pb.bone_name in LEGS) == upper:
			pb.get_parent().remove_child(pb)
			pb.queue_free()
		elif upper and pb.bone_name == "spine_02":
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE

# Cuts the meshes at the belt. What crosses it is pulled flat onto the cut, and what's left hangs on the bone that's still there.
# Gives back how big the hole is.
static func _keep(sk: Skeleton3D, cut: Vector3, on_it: Basis, upper: bool) -> Rect2:
	var up := on_it.y
	var low := Vector2(INF, INF)
	var high := -low
	var arms := PackedInt32Array()
	var legs := PackedInt32Array()
	for i in sk.get_bone_count():
		var q := i
		while q >= 0:
			var n := sk.get_bone_name(q)
			if n.begins_with("clavicle") or n.begins_with("upperarm"):
				arms.append(i)
				break
			if n.begins_with("thigh"):
				legs.append(i)
				break
			q = sk.get_bone_parent(q)
	# Bones that went with the other half.
	var gone := {}
	for i in sk.get_bone_count():
		if upper:
			gone[i] = legs.has(i) or sk.get_bone_name(i) in ["Root", "pelvis", "spine_01"]
		else:
			gone[i] = not legs.has(i) and not sk.get_bone_name(i) in ["Root", "pelvis"]
	var stay := sk.find_bone("spine_02" if upper else "pelvis")
	for m: MeshInstance3D in sk.find_children("*", "MeshInstance3D", true, false) + sk.get_parent().find_children("*", "MeshInstance3D", true, false):
		if m.has_meta(&"halved") or m.mesh == null or m.skin == null or m.get_parent() is BoneAttachment3D:
			continue
		m.set_meta(&"halved", true)
		var skin := m.skin
		var to: Array[Transform3D] = []
		var who := PackedInt32Array()
		var home := -1
		for i in skin.get_bind_count():
			var bi := skin.get_bind_bone(i)
			if skin.get_bind_name(i) != &"":
				bi = sk.find_bone(skin.get_bind_name(i))
			who.append(bi)
			to.append(sk.get_bone_global_pose(maxi(bi, 0)) * skin.get_bind_pose(i))
			if bi == stay:
				home = i
		if home < 0:
			continue
		var back := to[home].affine_inverse()
		var made := ArrayMesh.new()
		for s in m.mesh.get_surface_count():
			var arr := m.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			if arr[Mesh.ARRAY_BONES] == null or v.is_empty():
				continue
			var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
			var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var each := bones.size() / v.size()
			var above := PackedFloat32Array()         # metres over the cut
			var at := PackedVector3Array()
			above.resize(v.size())
			at.resize(v.size())
			for i in v.size():
				var p := Vector3.ZERO
				var arm := 0.0
				var leg := 0.0
				for k in each:
					var w := weights[i * each + k]
					if w > 0.0:
						var bi := bones[i * each + k]
						p += to[bi] * v[i] * w
						arm += w * float(arms.has(who[bi]))
						leg += w * float(legs.has(who[bi]))
				at[i] = p
				above[i] = 1.0 if arm > 0.5 else -1.0 if leg > 0.5 else (p - cut).dot(up)
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
			var side := 1.0 if upper else -1.0
			var left := PackedInt32Array()
			for t in range(0, idx.size() - 2, 3):
				if maxf(above[idx[t]] * side, maxf(above[idx[t + 1]] * side, above[idx[t + 2]] * side)) > 0.0:
					left.append_array([idx[t], idx[t + 1], idx[t + 2]])
			if left.is_empty():
				continue
			var used := {}
			for i in left:
				used[i] = true
			for i: int in used:
				var over := above[i] * side < 0.0
				var lost := 0.0
				for k in each:
					lost += weights[i * each + k] * float(gone[who[bones[i * each + k]]])
				if not over and lost < 0.02:
					continue                      # it bends like it always did
				var p := at[i]
				if over:
					p -= up * (p - cut).dot(up)
					if used.has(i):
						var f := on_it.inverse() * (p - cut)
						low = low.min(Vector2(f.x, f.z))
						high = high.max(Vector2(f.x, f.z))
				v[i] = back * p
				if not normals.is_empty():
					var nn := Vector3.ZERO
					for k in each:
						nn += (to[bones[i * each + k]].basis * normals[i]) * weights[i * each + k]
					normals[i] = (back.basis * nn).normalized()
				for k in each:
					bones[i * each + k] = home
					weights[i * each + k] = 1.0 if k == 0 else 0.0
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_BONES] = bones
			arr[Mesh.ARRAY_WEIGHTS] = weights
			if not normals.is_empty():
				arr[Mesh.ARRAY_NORMAL] = normals
			arr[Mesh.ARRAY_INDEX] = left
			made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if each == 8 else 0)
			var mat := m.get_active_material(s)
			made.surface_set_material(made.get_surface_count() - 1, mat)
		for s in m.mesh.get_surface_count():
			m.set_surface_override_material(s, null)
		m.mesh = made if made.get_surface_count() > 0 else null
		m.extra_cull_margin = 2.0
	return Rect2(low, high - low) if low.x < high.x else Rect2()
