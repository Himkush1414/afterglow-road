extends TestCase
## UI state (18 §10, Q-154): pause opens the menu only in play, one Esc press
## closes one layer, the menu restores the mode under it, the player ignores
## intents outside play, leaving the game resets the state, and the Android
## back gesture pauses in play and is back otherwise (Q-160).

const DIR := "user://tests/ui_state_saves"

var _menu: Control
var _sent: Array = []


func before_each() -> void:
	_wipe(DIR)
	SaveGame.saves_dir = DIR
	await App.start_game("slot_1", true)
	_menu = Game.current.get_node("UI/PauseMenu")
	_sent.clear()
	InputRouter.intent.connect(_record)


func after_each() -> void:
	InputRouter.intent.disconnect(_record)
	tree.paused = false
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	_wipe(DIR)


func test_escape_in_play_opens_the_menu_once() -> void:
	_escape()
	check(_menu.visible and tree.paused, "open after one Esc")
	check_eq(UiState.mode, UiState.Mode.MENU)
	check(not [&"back", &"press"] in _sent, "back of the same press not sent")
	_escape()
	check(not _menu.visible and not tree.paused, "second Esc closes")
	check(UiState.playing(), "back in play")


func test_pause_is_ignored_over_a_panel() -> void:
	UiState.set_mode(UiState.Mode.PANEL, &"inventory")
	InputRouter.intent.emit(&"pause", &"press")
	check(not _menu.visible, "no menu over a panel")
	check_eq(UiState.panel, &"inventory", "panel kept")


func test_menu_over_a_panel_restores_it() -> void:
	UiState.set_mode(UiState.Mode.PANEL, &"inventory")
	tree.paused = true
	_menu.open()  # focus loss
	check_eq(UiState.mode, UiState.Mode.MENU)
	_sent.clear()
	_escape()
	check(not _menu.visible, "menu closed")
	check_eq(UiState.mode, UiState.Mode.PANEL, "panel mode restored")
	check_eq(UiState.panel, &"inventory")
	check(tree.paused, "still paused over the panel")
	check(not [&"back", &"press"] in _sent, "the panel below gets no back")


func test_player_ignores_intents_outside_play() -> void:
	var player := Game.current.player
	if player == null:  # content without body scenes (the sample) spawns no player
		return
	var ids := ContentDB.ids("items")
	if not check(not ids.is_empty(), "content has items"):
		return
	player.release_held()
	player.inventory.slots[0] = ItemStack.of(ContentDB.item(StringName(ids[0])))
	UiState.set_mode(UiState.Mode.PANEL, &"inventory")
	InputRouter.intent.emit(&"belt_1", &"press")
	check_eq(player.held_slot, -1, "belt not selected in a panel")
	UiState.set_mode(UiState.Mode.GAME)
	InputRouter.intent.emit(&"belt_1", &"press")
	check_eq(player.held_slot, 0, "belt selected in play")


func test_back_gesture_pauses_then_closes() -> void:
	check(not tree.quit_on_go_back, "the gesture does not quit")
	tree.root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(_menu.visible, "in play the gesture opens the pause menu")
	check([&"pause", &"press"] in _sent and not [&"back", &"press"] in _sent, "sent as pause")
	_sent.clear()
	tree.root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(not _menu.visible and UiState.playing(), "over the menu it closes it")
	check([&"back", &"press"] in _sent, "sent as back")
	UiState.set_mode(UiState.Mode.PANEL, &"inventory")
	_sent.clear()
	InputRouter.go_back()
	check_eq(_sent, [[&"back", &"press"], [&"back", &"release"]], "over a panel: back")


func test_leaving_the_game_resets() -> void:
	UiState.set_mode(UiState.Mode.PANEL, &"inventory")
	await App.show_title()
	check(UiState.playing(), "reset when the game leaves")
	check_eq(UiState.panel, &"")


func _escape() -> void:
	var e: InputEvent = InputRouter.event_from_id("key:%d" % KEY_ESCAPE)
	InputRouter.handle_event(e)
	var up: InputEvent = e.duplicate()
	up.set("pressed", false)
	InputRouter.handle_event(up)


func _record(name: StringName, kind: StringName) -> void:
	_sent.append([name, kind])


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
