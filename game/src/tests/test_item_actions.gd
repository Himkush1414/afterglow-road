extends TestCase
## Item actions (12 §5, 18 §6, Q-159): which actions each kind of item
## allows, in the written order; and the bag panel's action bar: shown
## only with a handler, the built-in split and empty, right-click.

const TIP := preload("res://src/tests/test_item_tooltip.gd")


static func _of(extra: Dictionary, effect: Dictionary = {}) -> ItemDef:
	var d := TIP._def(extra)
	d.effect = effect
	return d


func test_rules_per_kind_in_order() -> void:
	var heal := _of({"category": "consumable"}, {"kind": "heal", "health": 25})
	check_eq(ItemActions.allowed(ItemStack.of(heal)), [&"use", &"drop"] as Array[StringName])
	var food := _of({"category": "food", "stack": 5}, {"kind": "food", "spoil_gh": 24})
	var meal := ItemStack.of(food, 2, 0.0)
	var fresh := [&"eat", &"split", &"drop"] as Array[StringName]
	check_eq(ItemActions.allowed(meal, 60.0), fresh, "fresh food")
	var spoiled := [&"split", &"drop"] as Array[StringName]
	check_eq(ItemActions.allowed(meal, 60.0 * 24.0), spoiled, "spoiled food is not eaten")
	var bottle := _of({"category": "container"}, {"kind": "container", "liters": 1})
	var s := ItemStack.of(bottle)
	check_eq(ItemActions.allowed(s), [&"drop"] as Array[StringName], "empty container")
	s.liters = 0.5
	var full := [&"drink", &"drop", &"empty"] as Array[StringName]
	check_eq(ItemActions.allowed(s), full, "with water")
	var coat := _of({"category": "clothing"}, {"kind": "clothing"})
	check_eq(ItemActions.allowed(ItemStack.of(coat)), [&"equip", &"drop"] as Array[StringName])
	var bag := _of({"category": "bag"}, {"kind": "bag"})
	check_eq(ItemActions.allowed(ItemStack.of(bag)), [&"equip", &"drop"] as Array[StringName])
	var bundle := _of({"category": "placeable"})
	check_eq(ItemActions.allowed(ItemStack.of(bundle)), [&"place", &"drop"] as Array[StringName])
	var plank := _of({"category": "build_material", "place": {"piece": "p"}})
	check_eq(ItemActions.allowed(ItemStack.of(plank)), [&"place", &"drop"] as Array[StringName])


func before_each() -> void:
	if Game.current != null:  # an earlier test's game
		await App.show_title()
	var frames := 0
	while App.loading.visible and frames < 120:  # a fading loading screen takes the clicks
		await tree.process_frame
		frames += 1


func _panel() -> InventoryUi:
	var inv := Inventory.new()
	check(inv.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), ", ".join(inv.errors))
	var ui := InventoryUi.new()
	tree.root.add_child(ui)
	ui.follow(inv)
	return ui


func _visible_buttons(ui: InventoryUi) -> Array[StringName]:
	var out: Array[StringName] = []
	for a: StringName in ItemActions.ORDER:
		if (ui.action_buttons[a] as Button).visible:
			out.append(a)
	return out


func test_bar_shows_handled_actions_of_the_selection() -> void:
	var ui := _panel()
	var stones := _of({"category": "resource", "stack": 5})
	ui.inventory.slots[6] = ItemStack.of(stones, 3)
	ui.refresh()
	check_eq(_visible_buttons(ui), [] as Array[StringName], "nothing selected")
	ui.press_slot(6)
	check_eq(_visible_buttons(ui), [&"split"] as Array[StringName], "drop has no handler yet")
	var dropped: Array = []
	ui.register_action(&"drop", func(i: int) -> void: dropped.append(i))
	ui.refresh()
	check_eq(_visible_buttons(ui), [&"split", &"drop"] as Array[StringName], "in order")
	(ui.action_buttons[&"drop"] as Button).pressed.emit()
	check_eq(dropped, [6], "the handler gets the slot")
	ui.run_action(&"eat", 6)
	check_eq(dropped, [6], "an action not shown does nothing")
	for i in 6:
		ui.inventory.slots[i] = ItemStack.of(stones)
	ui.inventory.slots[7] = ItemStack.of(stones)
	ui.refresh()
	check_eq(_visible_buttons(ui), [&"drop"] as Array[StringName], "no split without room")
	check_eq((ui.action_buttons[&"empty"] as Button).text, "action.empty", "keyed text")
	ui.free()


func test_split_and_empty_handlers() -> void:
	var ui := _panel()
	ui.inventory.slots[6] = ItemStack.of(_of({"category": "resource", "stack": 5}), 4)
	ui.run_action(&"split", 6)
	check(ui.split_box.visible, "split opens the slider")
	var bottle := _of({"category": "container"}, {"kind": "container", "liters": 1})
	var s := ItemStack.of(bottle)
	s.liters = 1.0
	s.clean = true
	ui.inventory.slots[7] = s
	ui.press_slot(7)
	(ui.action_buttons[&"empty"] as Button).pressed.emit()
	check(s.liters == 0.0 and not s.clean, "poured out")
	check(not (ui.action_buttons[&"empty"] as Button).visible, "nothing left to pour")
	ui.free()


func test_right_click_runs_the_first_action() -> void:
	var ui := _panel()
	ui.inventory.slots[6] = ItemStack.of(_of({"category": "resource", "stack": 5}), 4)
	ui.open()
	await tree.process_frame
	await tree.process_frame
	var at := ui.slot_buttons[6].get_global_rect().get_center()
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = down
		e.position = at
		e.global_position = at
		tree.root.push_input(e, true)
	check(ui.split_box.visible, "right-click ran split, the first shown action")
	check_eq(ui.selected, -1, "and did not select")
	ui.free()
	UiState.reset()
	tree.paused = false
