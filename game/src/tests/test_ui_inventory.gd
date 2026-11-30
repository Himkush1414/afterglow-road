extends TestCase
## Bag panel (12 §9, 18 §6, Q-154): layout of the centre column, refresh on
## change, opening and closing by intent, and in the game: Esc closes the
## panel without opening the pause menu.

const ITEMS := preload("res://src/tests/test_inventory.gd")
const DIR := "user://tests/inventory_ui_saves"

var _inv: Inventory
var _ui: InventoryUi
var _stick := ITEMS._def("stick", "resource", 20, 0.2, false)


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


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
