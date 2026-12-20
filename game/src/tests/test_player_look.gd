extends TestCase
## Mouse look in a running game (18 §2): motion during play turns the view;
## motion made while a panel is open does not turn it when the panel closes.

const DIR := "user://tests/look_saves"


func before_each() -> void:
	_wipe(DIR)
	SaveGame.saves_dir = DIR


func after_each() -> void:
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	_wipe(DIR)


func _move_mouse(px: float) -> void:
	var m := InputEventMouseMotion.new()
	m.relative = Vector2(px, 0.0)
	Input.parse_input_event(m)
	Input.flush_buffered_events()
	for f in 3:
		await tree.process_frame


func test_the_view_does_not_jump_after_a_panel_closes() -> void:
	await App.start_game("slot_1", true)
	var p := Game.current.player
	if p == null:
		check(true, "skipped: content has no body scenes")
		return
	for f in 3:
		await tree.process_frame
	var y0 := p.cam.yaw
	await _move_mouse(100.0)
	check(absf(p.cam.yaw - y0) > 0.01, "motion during play turns the view")
	InputRouter.intent.emit(&"inventory", &"press")
	for f in 3:
		await tree.process_frame
	if not check_eq(UiState.panel, &"inventory", "inventory open"):
		return
	var y1 := p.cam.yaw
	await _move_mouse(300.0)
	InputRouter.intent.emit(&"inventory", &"press")
	for f in 5:
		await tree.process_frame
	check(UiState.playing(), "inventory closed")
	check(absf(p.cam.yaw - y1) < 0.001, "no turn on closing (%.3f rad)" % (p.cam.yaw - y1))


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
