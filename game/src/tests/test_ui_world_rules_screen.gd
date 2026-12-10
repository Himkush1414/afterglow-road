extends TestCase
## World rules screen in the new-game flow (18 §2, 11 §7): one choice per
## preset, the default selected; Begin starts the game with the choice,
## Back returns to the title.

const DIR := "user://tests/rules_saves"


func before_each() -> void:
	_wipe(DIR)
	SaveGame.saves_dir = DIR


func after_each() -> void:
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	_wipe(DIR)


func _open() -> WorldRulesScreen:
	App.start_character("slot_1")
	await App.scene_shown
	await tree.process_frame
	check_eq(App.current_path, WorldRulesScreen.SCENE, "new game opens the world rules")
	return tree.current_scene as WorldRulesScreen


func test_begin_starts_the_game_with_the_choice() -> void:
	var cfg := ContentDB.tuning("world_rules")
	var screen := await _open()
	if screen == null:
		return
	check_eq(screen.choices.size(), (cfg.presets as Dictionary).size(), "one choice per preset")
	check_eq(screen.selected, str(cfg.default), "the default selected")
	var last: String = (cfg.presets as Dictionary).keys()[-1]
	(screen.choices[last] as Button).pressed.emit()
	check_eq(screen.selected, last, "a press selects")
	check((screen.choices[last] as Button).button_pressed, "shown as selected")
	screen.begin_button.pressed.emit()
	await App.scene_shown
	await tree.process_frame
	if DressingRoom.can_open():
		(tree.current_scene as DressingRoom).screen.confirm()
		await App.scene_shown
		await tree.process_frame
	check_eq(App.current_path, Game.SCENE, "into the game")
	check_eq(Game.current.rules.difficulty, last, "the new game has the chosen rules")
	check_eq(SaveGame.read_meta("slot_1").get("difficulty"), last, "saved in the meta")
	check(App.pending_rules.is_empty(), "the pending choice is used up")


func test_back_returns_to_the_title() -> void:
	var screen := await _open()
	if screen == null:
		return
	InputRouter.intent.emit(&"back", &"press")
	await App.scene_shown
	check_eq(App.current_path, App.TITLE_SCENE, "back to the title")


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
