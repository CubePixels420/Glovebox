extends "res://addons/tld_items/tld_fluids.gd"
# The game's own liquids. Only drinking gas is different.

static var gas_on := true
const GAS := ["fuel", "diesel"]

func _needs() -> Node:
	var n := get_parent().get_node_or_null(^"Needs")
	return n if n and n.has_method("take_gas") else null

func swallow(liq: Dictionary, a: float) -> void:
	var needs := _needs()
	if not gas_on or needs == null or a <= 0.0:
		super(liq, a)
		return
	var mix: Dictionary = (liq.mix as Dictionary).duplicate() if liq.has("mix") and (liq.mix as Dictionary).size() > 1 else { str(liq.kind): 1.0 }
	var total := 0.0
	for k: String in mix:
		total += float(mix[k])
	var rest := 0.0
	for k: String in mix.keys():
		if k in GAS:
			needs.call("take_gas", k, a * float(mix[k]) / maxf(total, 0.0001))
			mix.erase(k)
		else:
			rest += float(mix[k])
	if mix.is_empty():
		return
	var kind: String = mix.keys()[0]
	super({ kind = kind, amount = rest, mix = mix }, a * rest / maxf(total, 0.0001))

# With gas in your hand, you're full when there's no room left for it.
func _full_up() -> bool:
	var needs := _needs()
	var it := player.get_node_or_null(^"Interactor") if player and is_instance_valid(player) else null
	var h: Variant = it.get("held") if it else null
	if gas_on and needs and is_instance_valid(h) and (h as Node).has_meta(&"liquid") and str(((h as Node).get_meta(&"liquid") as Dictionary).kind) in GAS:
		return float(needs.get("pee")) >= 99.5
	return super()

# Where a stream of this would go: [what, litres of room, and for a car its filler]. Empty when it's nothing you can fill.
func gas_target(kind: String) -> Array:
	var f := _aimed_filler()
	if not f.is_empty():
		var g: Array = f[1]
		if g[0] == "fuel" and bool(g[2]):
			return [f[0], maxf(float(g[5]) - float(g[4]), 0.0), g[1]]
		return []
	var c: Node = _container_hit()
	if c == null:
		c = _near_aim_container()
	if c == null or not is_instance_valid(c) or not c is Node3D or _cap_shut(c):
		return []
	var liq: Dictionary = c.get_meta(&"liquid")
	if not Swaps.takes(c, { kind = kind, amount = 1.0 }):
		return []
	return [c, maxf(float(liq.get("size", 0.0)) - float(liq.get("amount", 0.0)), 0.0), (c as Node3D).global_position + Vector3.UP * 0.2]

# An open fuel tank you aim at, for pee. The same list as above.
func pee_target() -> Array:
	var f := _aimed_filler()
	if f.is_empty() or not (f[0] as Object).has_method("fill_at"):
		return []
	var g: Array = f[1]
	return [f[0], maxf(float(g[5]) - float(g[4]), 0.0), g[1]] if g[0] == "fuel" and bool(g[2]) else []

# What this engine runs on, so pee does too.
func burns(car: Object) -> String:
	if car.has_method("diesel_engine"):
		return "diesel" if bool(car.call("diesel_engine")) else "fuel"
	return "diesel" if car.get("_burns_diesel") == true else "fuel"

func gas_into(what: Node, kind: String, litres: float) -> void:
	if what.has_method("fill_at"):
		what.call("fill_at", "fuel", kind, litres)
		_fill(what, "fuel", kind, litres)
		return
	var liq: Dictionary = (what.get_meta(&"liquid") as Dictionary).duplicate(true)
	var mix: Dictionary = (liq.mix as Dictionary).duplicate() if liq.has("mix") else ({ str(liq.kind): float(liq.amount) } if float(liq.get("amount", 0.0)) > 0.0 else {})
	mix[kind] = float(mix.get(kind, 0.0)) + litres
	var sum := 0.0
	var most := ""
	for k: String in mix:
		sum += float(mix[k])
		if most == "" or float(mix[k]) > float(mix[most]):
			most = k
	liq.amount = sum
	liq.kind = most
	if mix.size() > 1:
		liq.mix = mix
	else:
		liq.erase("mix")
	what.set_meta(&"liquid", liq)
	if _online():
		_amount_remote.rpc(str(get_parent().get_path_to(what)), liq)
