extends TestCase
## Item tooltip (12 §9, text rule 2, Q-156, Q-157): the parts, their
## conditions and order, and the bag panel's info box following hover,
## then selection.


static func _def(extra: Dictionary) -> ItemDef:
	var d := {
		"id": "x",
		"name_key": "effect.smoke",  # a key with a .desc text in the interface table
		"category": "resource",
		"stack": 1,
		"weight_kg": 0.5,
		"material": "wood",
		"hold": "1h",
		"held_pose": "small_1h",
		"world_scene": "",
		"icon": "",
		"tool": null,
		"fuel": null,
		"effect": null,
		"place": null,
	}
	d.merge(extra, true)
	return ItemDef.from_dict(d)


static func _tool(cls: String, durability: int) -> Dictionary:
	return {
		"class": cls,
		"tier": 1,
		"power": 10,
		"durability": durability,
		"swing_s": 1.0,
		"stamina": 2,
	}


func test_stackable_fuel_in_order() -> void:
	var s := ItemStack.of(_def({"stack": 20, "fuel": {"class": "K", "gmin": 6}}), 4)
	var got := ItemTooltip.lines(s)
	check_eq(got.size(), 6, "name, desc, weight, stack, burns, class")
	check_eq(got[0], "Smoke", "name")
	check(got[1].begins_with("The room is full"), "description")
	check_eq(got[2], "2 kg", "weight of the whole stack")
	check_eq(got[3], "Up to 20 in a stack", "stack size")
	check_eq(got[4], "Burns about 6 min", "burn time")
	check_eq(got[5], "Kindling", "fuel class")


func test_tools_uses_and_igniters_left() -> void:
	var axe := ItemStack.of(_def({"tool": _tool("chop", 120), "weight_kg": 1.25}))
	axe.dur = 37
	var got := ItemTooltip.lines(axe)
	check_eq(got[2], "1.2 kg", "one decimal")
	check_eq(got[3], "37 of 120 uses left", "uses, no stack line for a tool")
	var box := ItemStack.of(_def({"tool": _tool("ignite", 30)}))
	box.dur = 12
	check_eq(ItemTooltip.lines(box)[3], "12 left", "an igniter counts what is left")
	var torch := ItemStack.of(_def({"tool": _tool("light", 0)}))
	check_eq(ItemTooltip.lines(torch).size(), 3, "no uses line without durability")


## Lines after name and weight (no description: "inv.sort" has none).
static func _extra(s: ItemStack, now := 0.0) -> PackedStringArray:
	return ItemTooltip.lines(s, now).slice(2)


static func _food(e: Dictionary) -> ItemDef:
	var base := {"kind": "food", "hunger": 0, "thirst": 0, "health": 0, "illness_chance": 0}
	base.merge(e, true)
	return _def({"name_key": "inv.sort", "category": "food", "effect": base})


func test_tier_only_for_gathering_tools() -> void:
	var axe := ItemStack.of(_def({"name_key": "inv.sort", "tool": _tool("chop", 10)}))
	check_eq(_extra(axe), PackedStringArray(["10 of 10 uses left", "Stone"]), "uses, then tier")
	var box := ItemStack.of(_def({"name_key": "inv.sort", "tool": _tool("ignite", 10)}))
	check_eq(_extra(box), PackedStringArray(["10 left"]), "no tier for an igniter")


func test_water_lines() -> void:
	var tool := _tool("water", 0)
	var bottle := _def({"name_key": "inv.sort", "category": "container", "tool": tool})
	bottle.effect = {"kind": "container", "liters": 2}
	var s := ItemStack.of(bottle)
	check_eq(_extra(s), PackedStringArray(["Holds 2 L", "Empty"]), "empty: capacity and Empty")
	s.liters = 1.5
	check_eq(_extra(s), PackedStringArray(["1.5 of 2 L, unboiled"]), "unboiled water")
	s.clean = true
	check_eq(_extra(s), PackedStringArray(["1.5 of 2 L, clean"]), "clean water")


func test_freshness_and_food_words() -> void:
	var meal := ItemStack.of(_food({"hunger": 10, "spoil_gh": 72}), 1, 600.0)
	check_eq(_extra(meal, 600.0), PackedStringArray(["Keeps 3 days", "A small meal"]))
	check_eq(_extra(meal, 600.0 + 60.0 * 30.5)[0], "Keeps 42 h", "hours under 48 h, rounded up")
	check_eq(_extra(meal, 600.0 + 60.0 * 72.0)[0], "Spoiled", "past its time")
	var dried := ItemStack.of(_food({"hunger": 6, "spoil_gh": 0}))
	check_eq(_extra(dried), PackedStringArray(["Keeps for ever", "A mouthful"]), "6 is a mouthful")
	var feast := ItemStack.of(_food({"hunger": 13, "thirst": 2, "illness_chance": 0.5}))
	check_eq(
		_extra(feast),
		PackedStringArray(["Keeps for ever", "A full meal", "Quenches thirst", "May make you ill"]),
		"full meal, drink, sickness in order"
	)


func test_heal_clothing_bag_and_carry() -> void:
	var bandage := _def({"name_key": "inv.sort", "category": "consumable"})
	bandage.effect = {"kind": "heal", "hunger": 0, "health": 25, "spoil_gh": 0}
	check_eq(_extra(ItemStack.of(bandage)), PackedStringArray(["Mends over a minute"]))
	var coat := _def({"name_key": "inv.sort", "category": "clothing"})
	coat.effect = {"kind": "clothing", "slot": "outer", "warmth_c": 1, "wet_gain_mult": 0.3}
	check_eq(_extra(ItemStack.of(coat)), PackedStringArray(["Warmth +1", "Sheds rain"]))
	var boots := _def({"name_key": "inv.sort", "category": "clothing"})
	boots.effect = {"kind": "clothing", "slot": "feet", "warmth_c": 0, "wet_gain_mult": 0.5}
	check_eq(_extra(ItemStack.of(boots)), PackedStringArray(["Keeps feet dry"]), "feet slot")
	var dry := _def({"name_key": "inv.sort", "category": "clothing"})
	dry.effect = {"kind": "clothing", "slot": "head", "warmth_c": 2, "wet_gain_mult": 1}
	check_eq(_extra(ItemStack.of(dry)), PackedStringArray(["Warmth +2"]), "no rain line at 1")
	var bag := _def({"name_key": "inv.sort", "category": "bag"})
	bag.effect = {"kind": "bag", "slot": "back", "slots_add": 8, "kg_add": 8}
	check_eq(_extra(ItemStack.of(bag)), PackedStringArray(["Carries +8 places, +8 kg"]))
	var log := _def({"name_key": "inv.sort", "hold": "carry"})
	check_eq(_extra(ItemStack.of(log)), PackedStringArray(["Carried on the shoulder"]))


func test_panel_passes_the_game_time() -> void:
	var inv := Inventory.new()
	check(inv.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), ", ".join(inv.errors))
	var ui := InventoryUi.new()
	tree.root.add_child(ui)
	ui.clock_now = func() -> float: return 60.0 * 80.0
	ui.follow(inv)
	inv.slots[6] = ItemStack.of(_food({"hunger": 10, "spoil_gh": 72}), 1, 0.0)
	ui.press_slot(6)
	check(ui.tip_label.text.contains("Spoiled"), "freshness from the clock")
	ui.free()


func test_every_content_item_reads_without_raw_keys() -> void:
	var ids := ContentDB.ids("items")
	check(not ids.is_empty(), "content has items")
	for id: String in ids:
		var s := ItemStack.of(ContentDB.item(StringName(id)))
		for line in ItemTooltip.lines(s):
			for prefix: String in ["tip.", "fmt.", "item.", "{"]:
				check(
					not line.begins_with(prefix) and not line.contains("{"), "%s: %s" % [id, line]
				)


func test_no_description_line_without_its_text() -> void:
	var got := ItemTooltip.lines(ItemStack.of(_def({"name_key": "inv.sort"})))
	check_eq(got, PackedStringArray(["Sort", "0.5 kg"]), "name and weight only")


func test_panel_info_box_follows_hover_then_selection() -> void:
	var inv := Inventory.new()
	check(inv.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), ", ".join(inv.errors))
	var ui := InventoryUi.new()
	tree.root.add_child(ui)
	ui.follow(inv)
	inv.slots[6] = ItemStack.of(_def({}))
	inv.slots[7] = ItemStack.of(_def({"name_key": "inv.sort"}))
	ui.refresh()
	check_eq(ui.tip_label.text, "", "nothing shown")
	ui.press_slot(6)
	check(ui.tip_label.text.begins_with("Smoke\n"), "the selected stack")
	ui.hover_slot(7)
	check_eq(ui.tip_label.text, "Sort\n0.5 kg", "hover wins")
	ui.hover_slot(2)
	check(ui.tip_label.text.begins_with("Smoke\n"), "an empty hovered slot shows the selection")
	ui.hover_slot(-1)
	ui.press_slot(6)
	check_eq(ui.tip_label.text, "", "cleared with the selection")
	ui.free()
