extends TestCase
## Things left at landmarks: the container, what stays in it and the saving.


func _thing() -> Dictionary:
	return {"id": "t", "capacity": 4, "table": "shed_tools", "name": "n", "look": "satchel"}


func test_a_thing_is_a_container_one_can_find() -> void:
	var look := ItemDef.new()
	var a := LeftThings.make(_thing(), look)
	var b := LeftThings.make(_thing(), look)
	check_eq(a.sid, b.sid, "the same thing rolls the same")
	check_eq(a.item_container().items.slots.size(), 4, "room")
	var shape := a.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D
	check((shape.shape as BoxShape3D).size.x >= LeftThings.LEAST_M, "large enough to aim at")
	a.free()
	b.free()


func test_in_the_game_it_keeps_what_is_left_in_it() -> void:
	await App.start_game("slot_1", true)
	var all := Game.current.get_node_or_null(^"LeftThings") as LeftThings
	if all == null or all._boxes.is_empty():
		check(true, "skipped: no left things")
		return
	check(all.errors.is_empty(), "; ".join(all.errors))
	check_eq((all.to_save() as Dictionary).size(), 0, "nothing opened, nothing saved")
	var id: String = all._boxes.keys()[0]
	var held := (all._boxes[id] as ContainerObject).item_container()
	held.open(ContentDB.item, func(t: StringName) -> LootTable: return ContentDB.loot(t))
	check(held.items.slots.any(func(s: Variant) -> bool: return s != null), "something in it")
	held.items.slots.fill(null)
	var saved: Variant = all.to_save()
	all.load_save({})
	check(not (all._boxes[id] as ContainerObject).item_container().opened, "another game")
	all.load_save(saved)
	var after := (all._boxes[id] as ContainerObject).item_container()
	check(after.opened, "it stays opened")
	check(after.items.slots.all(func(s: Variant) -> bool: return s == null), "and empty")
