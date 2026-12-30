extends Node
# If the host wants it, people without Glovebox wait at the start until they've got it. Where somebody is, his own game decides, but who
# sits where, the host does. So they're put in the back of a parked car, and every time they get out they're back in it. They can leave the
# game like always. Whoever comes back with Glovebox isn't put in there again.

const CAR := "res://addons/tld_items/cars/car05_full.tscn"
const EVERY := 0.25
const REMIND := 45.0

var glovebox: Node
var on := false              # set by share.gd
var _in := {}                # player: { car, since, said }
var _cars: Array = []
var _busy := false
var _t := 0.0

func _net() -> Node:
	return get_node_or_null(^"/root/Net")

func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0 or _busy:
		return
	_t = EVERY
	var net := _net()
	var hosting: bool = net != null and bool(net.call("is_online")) and bool(net.call("is_server"))
	if not hosting:
		_in.clear()
		_cars.clear()
		return
	var share := get_node_or_null(^"../Share")
	var out: Dictionary = share.get("without") if share and on else {}
	for p: int in _in.keys():
		if not out.has(p) or not (net.get("players") as Dictionary).has(p):
			_let_go(p)
	for p: int in out:
		if (net.get("players") as Dictionary).has(p):
			_hold(net, p)
	_tidy(net)

func _hold(net: Node, p: int) -> void:
	var who := net.call("player_node", p) as Node3D
	if who == null:
		return
	if not _in.has(p):
		_in[p] = { car = null, said = -INF }
	var h: Dictionary = _in[p]
	if Time.get_ticks_msec() / 1000.0 - float(h.said) > REMIND:
		h.said = Time.get_ticks_msec() / 1000.0
		var chat := get_node_or_null(^"/root/Chat")
		if chat and chat.has_method("_line"):
			chat.rpc_id(p, &"_line", "This game needs Glovebox (free): github.com/%s. You wait here until you join with it. You can leave any time." % share_repo())
	if is_instance_valid(h.car):
		var s: Variant = who.get("seat")
		if not is_instance_valid(s) or not is_same(s.get("vehicle"), h.car):
			var i := _free(h.car, who)
			if i > 0:
				h.car.call("server_set_seat", who, i)
				return
			if i < 0:
				h.car = null         # full, or its seats are gone
		return
	for c: Variant in _cars:
		if is_instance_valid(c) and _free(c, who) > 0:
			h.car = c
			return
	_new_car(net, who)

func share_repo() -> String:
	return str(get_node(^"../Share").get("REPO"))

# Not the driver's seat.
static func _free(car: Node, who: Node) -> int:
	var seats: Array = car.get("occupants")
	for i in range(1, seats.size()):
		if not is_instance_valid(seats[i]) or is_same(seats[i], who):
			return i
	return -1

func _new_car(net: Node, who: Node3D) -> void:
	if not ResourceLoader.exists(CAR):
		return
	_busy = true
	var side := who.global_basis.x.normalized() * 3.0
	var car: Variant = net.call("spawn", CAR, Transform3D(Basis(Vector3.UP, who.global_rotation.y), who.global_position + side + Vector3.UP * 0.8), 1, {})
	await get_tree().create_timer(1.0).timeout           # so their game has it too
	_busy = false
	if is_instance_valid(car) and car is RigidBody3D:
		car.set("handbrake_on", true)
		car.set("fuel", 0.0)
		_cars.append(car)

func _let_go(p: int) -> void:
	var h: Dictionary = _in[p]
	_in.erase(p)
	var who: Variant = _net().call("player_node", p) if _net() else null
	if is_instance_valid(h.car) and is_instance_valid(who):
		var s: Variant = who.get("seat")
		if is_instance_valid(s) and is_same(s.get("vehicle"), h.car):
			h.car.call("server_set_seat", who, -1)

# An empty one goes away again.
func _tidy(net: Node) -> void:
	for c: Variant in _cars.duplicate():
		if not is_instance_valid(c):
			_cars.erase(c)
		elif not _in.values().any(func(h: Dictionary) -> bool: return is_same(h.car, c)) and not (c.get("occupants") as Array).any(func(o: Variant) -> bool: return is_instance_valid(o)) and _in.values().all(func(h: Dictionary) -> bool: return is_instance_valid(h.car)):
			_cars.erase(c)
			var ent: Variant = net.call("entity_of", c)
			if ent:
				net.call("despawn", int(ent.get("net_id")))
