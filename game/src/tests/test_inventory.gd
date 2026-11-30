extends TestCase
## Inventory (12 §3, §5): T-12-1, T-12-2, T-12-3, T-12-4 (load ratio and
## speed factor), remove, move, save, sort, split, resize for a bag.

var _inv: Inventory
var _stick := _def("stick", "resource", 20, 0.2, false)
var _stone := _def("stone", "resource", 5, 1.0, false)
var _axe := _def("axe", "tool", 1, 1.2, true)


static func _def(id: String, cat: String, stack: int, kg: float, tool: bool) -> ItemDef:
	return (
		ItemDef
		. from_dict(
			{
				"id": id,
				"name_key": "item." + id,
				"category": cat,
				"stack": stack,
				"weight_kg": kg,
				"material": "wood",
				"hold": "1h",
				"held_pose": "small_1h",
				"world_scene": "",
				"icon": "",
				"tool":
				(
					{
						"class": "chop",
						"tier": 1,
						"power": 10,
						"durability": 100,
						"swing_s": 1.1,
						"stamina": 4
					}
					if tool
					else null
				),
				"fuel": null,
				"effect": null,
				"place": null,
			}
		)
	)


func before_each() -> void:
	_inv = Inventory.new()
	check(_inv.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), ", ".join(_inv.errors))


func _lookup(id: StringName) -> ItemDef:
	for d: ItemDef in [_stick, _stone, _axe]:
		if d.id == id:
			return d
	return null


func test_setup_names_missing_keys() -> void:
	check(not Inventory.new().setup({}), "empty config refused")


func test_t_12_1_twenty_five_sticks_fill_twenty_and_five() -> void:
	var s := ItemStack.of(_stick, 25)
	check_eq(_inv.take(s, false), Inventory.Take.STORED, "stored")
	var counts: Array = (
		_inv
		. slots
		. filter(func(x: Variant) -> bool: return x != null)
		. map(func(x: ItemStack) -> int: return x.n)
	)
	check_eq(counts, [20, 5], "one stack of 20 and one of 5")
	check_eq(_inv.count_of(&"stick"), 25, "count")


func test_t_12_2_tool_on_the_belt_resource_off_it() -> void:
	_inv.take(ItemStack.of(_stone, 1), false)
	check(
		_inv.slots[6] != null and _inv.slots[6].def == _stone, "resource in the first non-belt slot"
	)
	_inv.take(ItemStack.of(_axe), false)
	check(_inv.slots[0] != null and _inv.slots[0].def == _axe, "tool in the first belt slot")
	_inv.take(ItemStack.of(_stone, 5), false)
	check_eq(_inv.slots[6].n, 5, "existing stack filled first")
	check(_inv.slots[7] != null and _inv.slots[7].n == 1, "rest to the next non-belt slot")


func test_t_12_3_full_slots_hands_or_no_room() -> void:
	for i in 8:
		_inv.slots[i] = ItemStack.of(_axe)
	var s := ItemStack.of(_stone, 3)
	check_eq(_inv.take(s, true), Inventory.Take.IN_HANDS, "empty hands hold it")
	check_eq(s.n, 3, "all of it left for the hands")
	var t := ItemStack.of(_stone, 3)
	check_eq(_inv.take(t, false), Inventory.Take.NO_ROOM, "full hands: no room")
	check_eq(t.n, 3, "nothing taken")
	_inv.slots[7] = ItemStack.of(_stone, 4)
	var u := ItemStack.of(_stone, 3)
	check_eq(_inv.take(u, false), Inventory.Take.NO_ROOM, "partial fit with full hands: nothing")
	check_eq(_inv.slots[7].n, 4, "slot unchanged")
	check_eq(_inv.take(u, true), Inventory.Take.IN_HANDS, "partial fit with empty hands")
	check_eq([_inv.slots[7].n, u.n], [5, 2], "one stored, two for the hands")


func test_t_12_4_load_ratio_and_speed() -> void:
	_inv.take(ItemStack.of(_stone, 5), false)
	_inv.take(ItemStack.of(_stone, 5), false)
	_inv.take(ItemStack.of(_stone, 5), false)
	check_near(_inv.weight_kg(), 15.0, 1e-6, "15 kg")
	check_near(_inv.load_ratio(), 1.25, 1e-6, "r = 1.25")
	var motor := PlayerMotor.new()
	if check(motor.setup(ContentDB.tuning("movement")), ", ".join(motor.errors)):
		motor.load_ratio = _inv.load_ratio()
		check_near(motor.load_speed_factor(), 0.6, 1e-6, "speed 60%")
		check(motor.can_pick_up(), "taking allowed below 1.5")
		motor.load_ratio = 1.5
		check(not motor.can_pick_up(), "refused at r >= 1.5")
	motor.free()


func test_sort_orders_the_bag_and_keeps_the_belt() -> void:
	var inv := Inventory.new()
	check(inv.setup({"base_slots": 10, "belt_slots": 2, "base_kg": 12}), ", ".join(inv.errors))
	var berry := _def("berry", "food", 10, 0.05, false)
	var axe_a := ItemStack.of(_axe)
	var axe_b := ItemStack.of(_axe)
	var belt_stick := ItemStack.of(_stick, 3)
	inv.slots = [belt_stick, null, ItemStack.of(_stone), null, ItemStack.of(berry)]
	inv.slots += [axe_a, ItemStack.of(_stick, 2), axe_b, null, null]
	var changes := [0]
	inv.changed.connect(func() -> void: changes[0] += 1)
	inv.sort(func(d: ItemDef) -> String: return String(d.id))
	check(inv.slots[0] == belt_stick and inv.slots[1] == null, "belt untouched")
	var ids: Array = inv.slots.slice(2).map(
		func(x: Variant) -> String: return String((x as ItemStack).def.id) if x != null else ""
	)
	check_eq(ids, ["axe", "axe", "berry", "stick", "stone", "", "", ""], "category, then name")
	check(inv.slots[2] == axe_a and inv.slots[3] == axe_b, "equals keep their order")
	check_eq(inv.slots[5].n, 2, "stacks not merged")
	check_eq(changes[0], 1, "one change")


func test_sort_is_stable_for_many_equals() -> void:
	var inv := Inventory.new()
	check(inv.setup({"base_slots": 64, "belt_slots": 0, "base_kg": 12}), ", ".join(inv.errors))
	var axes: Array = []
	for i in 64:
		var s := ItemStack.of(_axe if i % 2 == 0 else _stone)
		inv.slots[i] = s
		if i % 2 == 0:
			axes.append(s)
	inv.sort(func(d: ItemDef) -> String: return String(d.id))
	check(inv.slots.slice(0, 32) == axes, "equal stacks keep their previous order")


func test_split_off_to_the_first_free_slot() -> void:
	_inv.slots[6] = ItemStack.of(_stick, 5)
	check_eq(_inv.split_off(6, 2), 7, "into the free bag slot")
	check(_inv.slots[6].n == 3 and _inv.slots[7].n == 2, "3 and 2")
	check_eq(_inv.split_off(6, 0), -1, "nothing for 0")
	check_eq(_inv.split_off(6, 3), -1, "not the whole stack")
	check_eq(_inv.split_off(0, 1), -1, "nothing from an empty slot")
	check_eq(_inv.split_off(6, 1), 0, "bag full: the belt next")
	for i in 6:
		_inv.slots[i] = ItemStack.of(_stone)
	check(not _inv.has_free_slot(), "all slots used")
	check_eq(_inv.split_off(7, 1), -1, "no free slot")
	check_eq(_inv.slots[7].n, 2, "unchanged")


func test_resize_grows_and_shrinks_into_free_slots() -> void:
	check(_inv.resize(16, 18.0).is_empty(), "growing drops nothing")
	check_eq(_inv.slots.size(), 24, "8 + 16 slots")
	check_near(_inv.capacity_kg, 30.0, 1e-6, "12 + 18 kg")
	_inv.slots[20] = ItemStack.of(_stone)
	_inv.slots[21] = ItemStack.of(_axe)
	_inv.slots[6] = ItemStack.of(_stick)
	var over := _inv.resize(0, 0.0)
	check(over.is_empty(), "room below: nothing over")
	check_eq(_inv.slots.size(), 8, "back to 8")
	check_near(_inv.capacity_kg, 12.0, 1e-6, "back to 12 kg")
	check(_inv.slots[0].def == _axe, "a tool moves to the belt")
	check(_inv.slots[7].def == _stone, "the rest to the free bag slot")
	_inv.resize(16, 18.0)
	for i in 24:
		_inv.slots[i] = ItemStack.of(_stone)
	check_eq(_inv.resize(0, 0.0).size(), 16, "no room: 16 over")


func test_remove_move_and_save() -> void:
	_inv.take(ItemStack.of(_stick, 12), false)
	var part := _inv.remove(6, 4)
	check(part != null and part.n == 4 and _inv.slots[6].n == 8, "4 removed, 8 left")
	_inv.slots[7] = ItemStack.of(_stick, 15)
	_inv.move(7, 6)
	check_eq([_inv.slots[6].n, _inv.slots[7].n], [20, 3], "merged up to 20")
	_inv.take(ItemStack.of(_axe), false)
	_inv.move(0, 7)
	check(_inv.slots[7].def == _axe and _inv.slots[0].def == _stick, "different items swap")
	var saved := _inv.to_save()
	var back := Inventory.new()
	back.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12})
	back.load_save(saved, _lookup)
	check_eq(back.to_save(), saved, "save round trip")
	check(_inv.remove(5) == null, "empty slot gives nothing")
