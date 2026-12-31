extends "res://addons/tld_items/tld_puddles.gd"
# Every liquid that lands somewhere comes by here: pee, a bucket, a can, a tap. On a sandy car it takes the sand along.

func pour(at: Vector3, litres: float, kind: String = "water") -> void:
	var m := get_node_or_null(^"/root/Glovebox/sandy")
	if m:
		m.call("splash", at, litres, kind)
	super(at, litres, kind)
