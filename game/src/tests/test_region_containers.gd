extends TestCase
## Containers in the region save (07 §2.5 rule 4, 04 §3.3): an opened
## container comes back with its contents from the change set and never
## rolls again; closed ones are not saved; saved ones not touched are kept.

const EQ := preload("res://src/tests/test_equipment.gd")

var _stone := EQ._worn("stone", "resource", "", 1.0)


func _item(id: StringName) -> ItemDef:
	return _stone if id == &"stone" else null


func _table(_id: StringName) -> LootTable:
	var entries := [{"item": "stone", "weight": 1, "min": 1, "max": 1}]
	return LootTable.from_dict({"id": "t", "rolls": 3, "entries": entries})


func _region(delta: Dictionary) -> Region:
	var r := Region.new(Vector2i(2, 3))
	r.item_lookup = _item
	r.begin_load(delta)
	while not r.load_step():
		pass
	return r


func test_reopen_after_reload_does_not_reroll() -> void:
	var r := _region({})
	var c := r.container(1001, 6, &"t")
	check(r.container(1001, 6, &"t") == c, "the same container while loaded")
	check(not r.delta().has("containers"), "a closed container is not saved")
	c.open(_item, _table)
	c.items.remove(0)  # the player took one
	var kept := c.to_save()
	r.container(1002, 6, &"t")  # never opened
	var d := r.delta()
	r.free()
	check((d["containers"] as Dictionary).keys() == [1001], "only the opened one")
	var again := _region(d)
	var back := again.container(1001, 6, &"t")
	check(back.opened, "restored as opened")
	back.open(_item, _table)
	check_eq(back.to_save(), kept, "same contents: no second roll")
	check(not again.container(1002, 6, &"t").opened, "the other one is still closed")
	var d2 := again.delta()
	again.free()
	check_eq((d2["containers"] as Dictionary)[1001], kept, "saved again unchanged")


func test_saved_containers_not_touched_are_kept() -> void:
	var r := _region({"containers": {7: [null, null]}})
	var d := r.delta()
	r.free()
	check_eq(d.get("containers"), {7: [null, null]}, "kept without being handed out")
