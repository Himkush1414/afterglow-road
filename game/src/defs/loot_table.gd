class_name LootTable
extends RefCounted
## One table of loot.json (04 §1.4), built from checked data. Each roll
## picks one entry by weight; the entry &"nothing" yields no item.

const NOTHING := &"nothing"

var id: StringName
var rolls: int
## [{"item", "weight", "min", "max"}] (read-only).
var entries: Array = []


static func from_dict(d: Dictionary) -> LootTable:
	var t := LootTable.new()
	t.id = d.id
	t.rolls = int(d.rolls)
	t.entries = d.entries
	return t


## The items of one roll of this table with `rng`: [{"item": StringName,
## "n": int}] in pick order; a pick of NOTHING adds nothing.
func roll(rng: RandomNumberGenerator) -> Array[Dictionary]:
	var total := 0.0
	for e: Dictionary in entries:
		total += float(e.weight)
	var out: Array[Dictionary] = []
	if total <= 0.0:
		return out
	for i in rolls:
		var r := rng.randf() * total
		var pick: Dictionary = entries[-1]
		for e: Dictionary in entries:
			r -= float(e.weight)
			if r < 0.0:
				pick = e
				break
		if StringName(pick.item) != NOTHING:
			out.append(
				{"item": StringName(pick.item), "n": rng.randi_range(int(pick.min), int(pick.max))}
			)
	return out
