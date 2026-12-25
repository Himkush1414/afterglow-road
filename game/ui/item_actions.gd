class_name ItemActions
extends RefCounted
## Which bag actions an item allows (12 §5, 18 §6, Q-159), in the written
## order. Whether a slot is free for a split and a whetstone is carried is the
## panel's check.

const ORDER: Array[StringName] = [
	&"use", &"eat", &"drink", &"equip", &"place", &"sharpen", &"split", &"drop", &"empty"
]


## Actions `s` allows at game minute `now_gmin`, in ORDER.
static func allowed(s: ItemStack, now_gmin := 0.0) -> Array[StringName]:
	var d := s.def
	var water := ItemStack.holds_water(d) and s.liters > 0.0
	var ok := {
		&"use": d.effect.get("kind", "") == "heal",
		&"eat": d.category == &"food" and s.fresh_left_gmin(now_gmin) > 0.0,
		&"drink": water,
		&"equip": d.category in [&"clothing", &"bag"],
		&"place": d.category == &"placeable" or d.place_piece != &"",
		&"sharpen": ToolCare.is_dull(s, ToolCare.numbers()),
		&"split": s.n >= 2,
		&"drop": true,
		&"empty": water,
	}
	var out: Array[StringName] = []
	for a in ORDER:
		if ok[a]:
			out.append(a)
	return out
