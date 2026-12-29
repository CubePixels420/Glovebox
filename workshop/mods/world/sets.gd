extends "res://addons/tld_items/tld_buildings.gd"
# The game places buildings along the road in slots. This only changes how far apart the slots are.

static var often := { Buildings = 1.0, Others = 1.0 }
const OTHERS := [&"Towers", &"WaterTowers", &"Shacks"]

func _often() -> float:
	if name == &"Buildings":
		return often.Buildings
	return often.Others if name in OTHERS else 1.0

func _spacing() -> float:
	var k := _often()
	return super() / k if k > 0.0 else super()

func _seg0(j: int) -> int:
	if is_equal_approx(_often(), 1.0):
		return super(j)
	return roundi(float(j) * _spacing()) if name == &"Buildings" else roundi((float(j) + 0.5) * _spacing())

# Slots that are close together may move about less, so they never meet.
func _seg_first(j: int) -> int:
	if _often() <= 1.0:
		return super(j)
	return _seg0(j) + roundi((_rand(j, 2) * 2.0 - 1.0) * minf(JITTER, _spacing() * 0.3))

func _crowded() -> bool:
	return name in OTHERS and (often.Buildings > 1.0 or often.Others > 1.0)

func _near_slots(seg: int) -> Array:
	var b := get_parent().get_node_or_null(^"Buildings") if get_parent() else null
	if b == null or often.Buildings <= 0.0:
		return []
	var j0 := roundi(float(seg) / float(b.call("_spacing")))
	return range(j0 - 1, j0 + 2).filter(func(n: int) -> bool: return n != 0)

func _place_ready(j: int) -> bool:
	if not super(j):
		return false
	if _crowded():
		for n: int in _near_slots(_segment_of(j)):
			if not bool(get_node(^"../Buildings").call("_place_ready", n)):
				return false
	return true

# Slots the game would leave empty. Ours: all of them at 0, and shacks or towers that would stand in a building.
func _at_junction(j: int) -> bool:
	if _often() <= 0.0 or super(j):
		return true
	if _crowded():
		var seg := _segment_of(j)
		for n: int in _near_slots(seg):
			if absi(int(get_node(^"../Buildings").call("_segment_of", n)) - seg) <= 1:
				return true
	return false
