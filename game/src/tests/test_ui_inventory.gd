extends TestCase
## Bag panel (12 §9, 18 §6, Q-154): layout of the centre column, refresh on
## change, opening and closing by intent, moving by tap and by drag,
## splitting by hold, the equipment column, the phone tabs, and in the
## game: Esc closes the panel without opening the pause menu.

const ITEMS := preload("res://src/tests/test_inventory.gd")
const DIR := "user://tests/inventory_ui_saves"

var _inv: Inventory
var _ui: InventoryUi
var _stick := ITEMS._def("stick", "resource", 20, 0.2, false)
var _stone := ITEMS._def("stone", "resource", 5, 1.0, false)


func before_each() -> void:
	if Game.current != null:  # an earlier test's game: its panel would answer the intents too
		await App.show_title()
	_inv = Inventory.new()
	check(_inv.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), ", ".join(_inv.errors))
	_ui = InventoryUi.new()
	tree.root.add_child(_ui)
	_ui.follow(_inv)


func after_each() -> void:
	if is_instance_valid(_ui):
		_ui.free()
	UiState.reset()
	tree.paused = false


func test_belt_row_bag_grid_and_load() -> void:
	check_eq(_ui.belt_row.get_child_count(), 6, "belt row")
	check_eq(_ui.grid.get_child_count(), 2, "bag grid holds the rest")
	check_eq(_ui.grid.columns, 4, "four columns")
	check(not _ui.tab_row.visible, "the desktop platform has no tabs")
	check_eq(_ui.load_label.text, "0 / 12 kg", "empty load")
	check(_ui.slot_buttons.all(func(b: Button) -> bool: return b.text == ""), "all empty")


func test_refreshes_when_the_inventory_changes() -> void:
	_inv.take(ItemStack.of(_stick, 25), false)
	var name := TranslationServer.translate(&"item.stick")
	check_eq(_ui.slot_buttons[6].text, name + "\n×20", "first stack, name and count")
	check_eq(_ui.slot_buttons[7].text, name + "\n×5", "second stack")
	check_eq(_ui.load_label.text, "5 / 12 kg", "load in kg over capacity")
	check_near(_ui.load_bar.value, 5.0 / 12.0, 1e-6, "bar shows the ratio")
	_inv.remove(7)
	check_eq(_ui.slot_buttons[7].text, "", "emptied slot")


func test_slots_show_the_icon_and_the_count() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var path := DIR + "/icon.res"
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	check_eq(ResourceSaver.save(ImageTexture.create_from_image(image), path), OK, "icon saved")
	var with_icon := ITEMS._def("rope", "resource", 20, 0.2, false)
	with_icon.icon = path
	var missing := ITEMS._def("cord", "resource", 20, 0.2, false)
	missing.icon = DIR + "/no_such_icon.res"
	_inv.slots[0] = ItemStack.of(with_icon, 3)
	_inv.slots[1] = ItemStack.of(with_icon, 1)
	_inv.slots[6] = ItemStack.of(missing, 2)
	_inv.slots[7] = ItemStack.of(_stick, 1)
	_ui.refresh()
	var b := _ui.slot_buttons
	check(b[0].icon != null and b[0].icon.get_size() == Vector2(8, 8), "icon shown")
	check_eq(b[0].text, "×3", "icon and count only")
	check_eq(b[1].text, "", "a single item: icon only")
	check(b[6].icon == null, "missing file: no icon")
	check_eq(
		b[6].text,
		TranslationServer.translate(&"item.cord") + "\n×2",
		"missing file: name and count"
	)
	check(
		b[7].icon == null and b[7].text == TranslationServer.translate(&"item.stick"),
		"no icon: name"
	)
	_inv.slots[0] = null
	_ui.refresh()
	check(b[0].icon == null and b[0].text == "", "emptied slot clears the icon")
	DirAccess.remove_absolute(path)


func test_tap_selects_then_moves() -> void:
	_inv.slots[6] = ItemStack.of(_stick, 5)
	_inv.slots[7] = ItemStack.of(_stone, 2)
	_inv.slots[0] = ItemStack.of(_stick, 3)
	_ui.refresh()
	_ui.press_slot(2)
	check_eq(_ui.selected, -1, "an empty slot is not selected")
	_ui.press_slot(6)
	check_eq(_ui.selected, 6, "stack selected")
	check(_ui.slot_buttons[6].get_theme_stylebox(&"normal") == _ui._selected_style, "accent")
	_ui.press_slot(6)
	check_eq(_ui.selected, -1, "tap again clears")
	_ui.press_slot(6)
	_ui.press_slot(2)
	check(_inv.slots[6] == null and _inv.slots[2].n == 5, "moved into an empty slot")
	check_eq(_ui.selected, -1, "selection cleared after the move")
	check(_ui.slot_buttons[2].get_theme_stylebox(&"normal") == _ui._slot_style, "plain again")
	_ui.press_slot(2)
	_ui.press_slot(0)
	check(_inv.slots[2] == null and _inv.slots[0].n == 8, "merged into the same item")
	_ui.press_slot(0)
	_ui.press_slot(7)
	check(_inv.slots[0].def == _stone and _inv.slots[7].def == _stick, "swapped")


func test_drag_and_drop_moves() -> void:
	_inv.slots[6] = ItemStack.of(_stone, 2)
	_ui.refresh()
	check(_ui._drag_from(Vector2.ZERO, 3) == null, "nothing to drag from an empty slot")
	var data: Variant = _ui._drag_from(Vector2.ZERO, 6)
	check_eq(data, {"slot": 6}, "drag data")
	check(not _ui._can_drop_on(Vector2.ZERO, data, 6), "not onto itself")
	check(not _ui._can_drop_on(Vector2.ZERO, "other", 1), "foreign data refused")
	check(_ui._can_drop_on(Vector2.ZERO, data, 1), "onto another slot")
	_ui._drop_on(Vector2.ZERO, data, 1)
	check(_inv.slots[6] == null and _inv.slots[1].def == _stone, "dropped onto the belt")


func test_mouse_click_and_drag_through_the_viewport() -> void:
	_inv.slots[6] = ItemStack.of(_stone, 2)
	_ui.open()
	await tree.process_frame
	await tree.process_frame  # layout
	var at6 := _ui.slot_buttons[6].get_global_rect().get_center()
	var at1 := _ui.slot_buttons[1].get_global_rect().get_center()
	_motion(at6, Vector2.ZERO)
	check_eq(_ui.hovered, 6, "the pointer hovers the slot")
	_mouse(at6, true)
	_mouse(at6, false)
	check_eq(_ui.selected, 6, "a click selects")
	_ui.press_slot(6)
	_mouse(at6, true)
	for k in 6:
		_motion(at6.lerp(at1, (k + 1) / 6.0), (at1 - at6) / 6.0)
	_mouse(at1, false)
	check(_inv.slots[6] == null and _inv.slots[1] != null, "a drag moves the stack")
	check_eq(_ui.selected, -1, "a drag does not select")


func _mouse(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	e.position = at
	e.global_position = at
	tree.root.push_input(e, true)  # viewport coordinates (the window is stretched)


func _motion(at: Vector2, step: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	e.relative = step  # the drag threshold counts relative motion
	e.position = at
	e.global_position = at
	tree.root.push_input(e, true)  # viewport coordinates (the window is stretched)


func test_sort_button_sorts_by_the_shown_name() -> void:
	var a := ITEMS._def("aa_a", "resource", 5, 1.0, false)
	var b := ITEMS._def("zz_b", "resource", 5, 1.0, false)
	a.name_key = "inv.sort"  # shown "Sort"
	b.name_key = "inv.load"  # shown "Load": first by shown name, last by id
	_inv.slots[6] = ItemStack.of(a)
	_inv.slots[7] = ItemStack.of(b)
	_ui.press_slot(6)
	_ui.sort_button.pressed.emit()
	check(_inv.slots[6].def == b and _inv.slots[7].def == a, "ordered by the shown name")
	check_eq(_ui.selected, -1, "selection cleared")
	check_eq(_ui.sort_button.text, "inv.sort", "keyed text")


func test_hold_opens_the_split_and_ok_splits() -> void:
	_inv.slots[6] = ItemStack.of(_stick, 5)
	_ui.open()
	_ui._on_slot_down(6)
	_ui.advance_hold(InputRouter.HOLD_SECONDS * 0.5)
	check(not _ui.split_box.visible, "not before the hold time")
	_ui.advance_hold(InputRouter.HOLD_SECONDS * 0.6)
	check(_ui.split_box.visible, "open after the hold time")
	check_eq(_ui.split_box.slider.max_value, 4.0, "up to n - 1")
	check_eq(_ui.split_box.slider.value, 2.0, "starts at half")
	check_eq(_ui.split_box.count_label.text, "×2", "count shown")
	_ui._on_slot_pressed(6)
	check_eq(_ui.selected, -1, "the release after a hold is not a tap")
	_ui.split_box.slider.value = 3
	_ui.split_box.ok_button.pressed.emit()
	check(_inv.slots[6].n == 2 and _inv.slots[7].n == 3, "3 moved to the free slot")
	check(not _ui.split_box.visible and _ui.split_slot == -1, "closed")


func test_split_not_offered_and_drag_cancels() -> void:
	_inv.slots[6] = ItemStack.of(_stone, 1)
	check(not _ui.begin_split(6), "not for a single item")
	_inv.slots[7] = ItemStack.of(_stick, 4)
	_ui._on_slot_down(7)
	_ui._drag_from(Vector2.ZERO, 7)
	_ui.advance_hold(1.0)
	check(not _ui.split_box.visible, "a drag cancels the hold")
	for i in 6:
		_inv.slots[i] = ItemStack.of(_stone)
	_ui._on_slot_down(7)
	_ui.advance_hold(1.0)
	check(not _ui.split_box.visible, "not offered without a free slot")
	_ui._on_slot_pressed(7)
	check_eq(_ui.selected, 7, "then the release is a tap")


func test_back_closes_the_slider_first() -> void:
	_inv.slots[6] = ItemStack.of(_stick, 4)
	_ui.open()
	_ui.begin_split(6)
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.split_box.visible and _ui.visible, "slider closed, panel open")
	check_eq(_inv.slots[6].n, 4, "nothing split")
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.visible, "second back closes the panel")


func test_mouse_hold_through_the_viewport() -> void:
	_inv.slots[6] = ItemStack.of(_stick, 4)
	_ui.open()
	await tree.process_frame
	await tree.process_frame
	var at6 := _ui.slot_buttons[6].get_global_rect().get_center()
	_mouse(at6, true)
	_ui.advance_hold(InputRouter.HOLD_SECONDS)
	_mouse(at6, false)
	check(_ui.split_box.visible, "a held press opens the slider")
	check_eq(_ui.selected, -1, "and does not select")


func test_gear_column_selects_and_takes_off() -> void:
	var eq := Equipment.new()
	_ui.follow(_inv, eq)
	var hat_def := preload("res://src/tests/test_equipment.gd")._worn("hat", "clothing", "head")
	hat_def.name_key = "inv.sort"  # shown "Sort"
	var head: Button = _ui.gear.buttons[&"head"]
	check_eq(_ui.gear.buttons.size(), 7, "seven worn slots")
	check_eq(head.text, "Head", "slot name only while nothing is worn")
	eq.equip(ItemStack.of(hat_def))
	check_eq(head.text, "Head\nSort", "refreshed on an equipment change")
	_inv.slots[6] = ItemStack.of(_stone)
	_ui.press_slot(6)
	_ui.press_worn(&"feet")
	check_eq(_ui.selected_worn, &"", "an empty worn slot is not selected")
	check_eq(_ui.selected, -1, "the bag selection clears")
	_ui.press_worn(&"head")
	check_eq(_ui.selected_worn, &"head", "worn slot selected")
	check(_ui.tip_label.text.begins_with("Sort\n"), "its tooltip")
	check(head.get_theme_stylebox(&"normal") == _ui._selected_style, "drawn selected")
	check(not _ui.unequip_button.visible, "no Take off without a handler")
	var taken: Array = []
	_ui.register_action(&"unequip", func(slot: StringName) -> void: taken.append(slot))
	_ui.refresh()
	check(_ui.unequip_button.visible, "Take off offered")
	check_eq(_ui.unequip_button.text, "action.unequip", "keyed text")
	_ui.unequip_button.pressed.emit()
	check_eq(taken, [&"head"], "the handler gets the slot")
	check_eq(_ui.selected_worn, &"", "selection cleared")
	_ui.press_worn(&"head")
	_ui.press_slot(6)
	check_eq(_ui.selected_worn, &"", "a bag tap clears the worn selection")


func test_desktop_columns_and_phone_tabs() -> void:
	_ui.set_phone(false)
	check(not _ui.tab_row.visible, "desktop: no tabs")
	check(_ui.gear.visible and _ui.grid.visible, "desktop: both columns")
	_ui.set_phone(true)
	check(_ui.tab_row.visible, "phone: tabs")
	check(_ui.grid.visible and not _ui.gear.visible, "the bag tab first")
	(_ui.tab_buttons[&"gear"] as Button).pressed.emit()
	check(_ui.gear.visible and not _ui.grid.visible, "gear tab")
	check(not _ui.load_bar.get_parent().visible, "no load row on the gear tab")
	check(_ui.belt_row.visible, "the belt stays visible")
	check(_ui.tab_buttons[&"gear"].get_theme_stylebox(&"normal") == _ui._selected_style, "marked")
	(_ui.tab_buttons[&"bag"] as Button).pressed.emit()
	check(_ui.grid.visible and not _ui.gear.visible, "back to the bag")
	check_eq((_ui.tab_buttons[&"gear"] as Button).text, "inv.tab.gear", "keyed text")


func test_closing_clears_the_selection() -> void:
	_inv.slots[6] = ItemStack.of(_stone, 1)
	_ui.open()
	_ui.press_slot(6)
	_ui.close()
	check_eq(_ui.selected, -1, "cleared")


func test_inventory_intent_opens_and_closes() -> void:
	InputRouter.intent.emit(&"inventory", &"press")
	check(_ui.visible and tree.paused, "open and paused")
	check_eq(UiState.mode, UiState.Mode.PANEL)
	check_eq(UiState.panel, InventoryUi.KIND)
	InputRouter.intent.emit(&"inventory", &"press")
	check(not _ui.visible and not tree.paused, "closed by inventory")
	check(UiState.playing(), "back in play")
	InputRouter.intent.emit(&"inventory", &"press")
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.visible and UiState.playing(), "closed by back")


func test_does_not_open_outside_play() -> void:
	UiState.set_mode(UiState.Mode.MENU)
	InputRouter.intent.emit(&"inventory", &"press")
	check(not _ui.visible, "no panel over the menu")
	check_eq(UiState.mode, UiState.Mode.MENU, "menu kept")


func test_in_game_escape_closes_only_the_panel() -> void:
	_ui.free()
	_wipe(DIR)
	SaveGame.saves_dir = DIR
	await App.start_game("slot_1", true)
	var ui: InventoryUi = Game.current.inventory_ui
	if Game.current.player == null:  # content without body scenes (the sample)
		check(ui == null, "no panel without a player")
	else:
		var menu: Control = Game.current.get_node("UI/PauseMenu")
		check(ui.get_index() < menu.get_index(), "drawn under the pause menu")
		check(ui.inventory == Game.current.player.inventory, "shows the player's bag")
		check(ui.handlers.has(&"drop"), "the game handles Drop")
		check(ui.craft.crafting == Game.current.crafting.rules, "lists what can be made")
		check(ui.craft.visible, "beside the bag")
		check(ui.handlers.has(&"unequip"), "the game handles Take off")
		check(ui.equipment == Game.current.player.equipment, "shows what the player wears")
		var bag: BagButton = Game.current.touch_controls.bag_button
		check(bag.get_index() < ui.get_index(), "the bag button is under the panel")
		bag.pressed.emit()
		check(ui.visible, "the bag button opens the panel")
		InputRouter.intent.emit(&"back", &"press")
		check(not ui.visible, "back closes it")
		InputRouter.intent.emit(&"inventory", &"press")
		check(ui.visible, "opened")
		var e: InputEvent = InputRouter.event_from_id("key:%d" % KEY_ESCAPE)
		InputRouter.handle_event(e)
		check(not ui.visible and not menu.visible, "Esc closes the panel only")
		check(UiState.playing() and not tree.paused, "play resumes")
		var up: InputEvent = e.duplicate()
		up.set("pressed", false)
		InputRouter.handle_event(up)
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	_wipe(DIR)


## T-18-2 (inventory part): the panel opens and closes with keyboard only,
## gamepad only and touch only, from real input events.
func test_t_18_2_every_device_alone() -> void:
	_ui.free()
	_wipe(DIR)
	SaveGame.saves_dir = DIR
	await App.start_game("slot_1", true)
	var ui: InventoryUi = Game.current.inventory_ui
	if Game.current.player != null:  # content without body scenes (the sample) has no panel
		for pair: Array in [
			["key:%d" % KEY_TAB, "key:%d" % KEY_ESCAPE],
			["pad:%d" % JOY_BUTTON_BACK, "pad:%d" % JOY_BUTTON_B],
		]:
			_tap_id(pair[0])
			check(ui.visible, "%s opens" % pair[0])
			_tap_id(pair[1])
			check(not ui.visible and UiState.playing(), "%s closes" % pair[1])
		var frames := 0
		while App.loading.visible and frames < 120:  # the fading loading screen takes touches
			await tree.process_frame
			frames += 1
		var bag: BagButton = Game.current.touch_controls.bag_button
		var at := tree.root.get_final_transform() * bag.get_global_rect().get_center()
		for down: bool in [true, false]:
			var t := InputEventScreenTouch.new()
			t.pressed = down
			t.position = at
			Input.parse_input_event(t)
			Input.flush_buffered_events()
		check_eq(InputRouter.device, InputRouter.Device.TOUCH, "touch is the device")
		check(bag.visible, "the bag button shows on touch")
		check(ui.visible, "a touch on the bag button opens")
		tree.root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		check(not ui.visible and UiState.playing(), "the back gesture closes")
		InputRouter.device = InputRouter.Device.KEYBOARD_MOUSE
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	_wipe(DIR)


func _tap_id(id: String) -> void:
	var e: InputEvent = InputRouter.event_from_id(id)
	InputRouter.handle_event(e)
	var up: InputEvent = e.duplicate()
	up.set("pressed", false)
	InputRouter.handle_event(up)


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
