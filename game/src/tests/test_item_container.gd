extends TestCase
## Item containers (07 §2.5 rule 4, Q-163): loot on the first open only,
## repeatable per save, capacity, garment variants, save round trip.

const EQ := preload("res://src/tests/test_equipment.gd")

var _stone := EQ._worn("stone", "resource", "", 1.0)
var _coat := EQ._worn("coat", "clothing", "outer", 1.0)
var _seed := 0


func before_each() -> void:
	_stone.stack = 5
	_seed = Rng.save_seed


func after_each() -> void:
	Rng.save_seed = _seed


func _item(id: StringName) -> ItemDef:
	return {&"stone": _stone, &"coat": _coat}.get(id)


func _table(id: StringName) -> LootTable:
	if id != &"t":
		return null
	var entries := [
		{"item": "stone", "weight": 1, "min": 2, "max": 4},
		{"item": "coat", "weight": 1, "min": 1, "max": 1},
	]
	return LootTable.from_dict({"id": "t", "rolls": 6, "entries": entries})


func _contents(c: ItemContainer) -> Array:
	return c.to_save()


func test_rolls_once_then_storage() -> void:
	var c := ItemContainer.new()
	c.setup(1234, 8, &"t")
	check(not c.opened, "closed at first")
	c.open(_item, _table)
	var first := _contents(c)
	check(first.any(func(x: Variant) -> bool: return x != null), "loot rolled")
	c.items.remove(0)
	c.open(_item, _table)
	check(c.items.slots[0] == null, "a second open does not roll again")
	var empty := ItemContainer.new()
	empty.setup(5, 4)
	empty.open(_item, _table)
	check(
		empty.opened and empty.items.slots.all(func(x: Variant) -> bool: return x == null),
		"no table: empty storage"
	)


func test_same_container_same_save_same_loot() -> void:
	Rng.save_seed = 11
	var a := ItemContainer.new()
	a.setup(77, 8, &"t")
	a.open(_item, _table)
	var b := ItemContainer.new()
	b.setup(77, 8, &"t")
	b.open(_item, _table)
	check_eq(_contents(a), _contents(b), "same id and save: same loot")
	Rng.save_seed = 12
	var other_save := ItemContainer.new()
	other_save.setup(77, 8, &"t")
	other_save.open(_item, _table)
	var other_id := ItemContainer.new()
	Rng.save_seed = 11
	other_id.setup(78, 8, &"t")
	other_id.open(_item, _table)
	check(_contents(other_save) != _contents(a) or _contents(other_id) != _contents(a), "varies")


func test_capacity_and_garment_variants() -> void:
	var c := ItemContainer.new()
	c.setup(9, 2, &"t")
	c.open(_item, _table)
	check_eq(c.items.slots.size(), 2, "capacity kept")
	var variants := {}
	for sid in 200:
		var big := ItemContainer.new()
		big.setup(sid, 8, &"t")
		big.open(_item, _table)
		for s: Variant in big.items.slots:
			if s != null and (s as ItemStack).def == _coat:
				variants[(s as ItemStack).variant] = true
	check_eq(variants.keys().size(), 3, "variants 0, 1 and 2 appear")
	check(variants.keys().all(func(v: int) -> bool: return v >= 0 and v <= 2), "within 0-2")


func test_save_round_trip_never_rolls_again() -> void:
	var c := ItemContainer.new()
	c.setup(31, 8, &"t")
	c.open(_item, _table)
	c.items.remove(0)
	var saved := c.to_save()
	var back := ItemContainer.new()
	back.setup(31, 8, &"t")
	back.load_save(saved, _item)
	check(back.opened, "restored as opened")
	back.open(_item, _table)
	check_eq(back.to_save(), saved, "re-open does not re-roll")
