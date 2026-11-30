extends TestCase
## Loot rolls (04 §1.4): picks by weight, counts within min–max, "nothing"
## yields no item, the same stream gives the same items.


func _table(rolls: int, entries: Array) -> LootTable:
	return LootTable.from_dict({"id": "t", "rolls": rolls, "entries": entries})


func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func test_weights_counts_and_nothing() -> void:
	var t := _table(
		1,
		[
			{"item": "a", "weight": 30, "min": 1, "max": 3},
			{"item": "b", "weight": 10, "min": 2, "max": 2},
			{"item": "nothing", "weight": 60, "min": 1, "max": 1},
		]
	)
	var seen := {&"a": 0, &"b": 0, &"none": 0}
	var rng := _rng(7)
	for i in 10000:
		var got := t.roll(rng)
		if got.is_empty():
			seen[&"none"] += 1
			continue
		check_eq(got.size(), 1, "one roll, one pick")
		var p: Dictionary = got[0]
		seen[p.item] += 1
		if p.item == &"a":
			check(p.n >= 1 and p.n <= 3, "a: 1 to 3")
		else:
			check_eq(p.n, 2, "b: exactly 2")
	check_near(seen[&"a"] / 10000.0, 0.30, 0.02, "a about 30%")
	check_near(seen[&"b"] / 10000.0, 0.10, 0.02, "b about 10%")
	check_near(seen[&"none"] / 10000.0, 0.60, 0.02, "nothing about 60%")


func test_rolls_and_repeatability() -> void:
	var t := _table(3, [{"item": "a", "weight": 1, "min": 1, "max": 5}])
	check_eq(t.roll(_rng(1)).size(), 3, "three rolls, three picks")
	check_eq(t.roll(_rng(42)), t.roll(_rng(42)), "same stream, same items")
	check_eq(_table(2, []).roll(_rng(1)), [] as Array[Dictionary], "an empty table rolls nothing")
