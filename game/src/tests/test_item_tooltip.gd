extends TestCase
## Item tooltip (12 §9, text rule 2, Q-156): the parts and their order, and
## the bag panel's info box following hover, then selection.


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
