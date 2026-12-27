extends TestCase
## First-use labels (18 §3.5, T-18-10): each at its moment, gone once its
## control was used, never again on that device, clear of everything else.

var _ui: ControlLabels
var _player: Player
var _before: Dictionary


func before_each() -> void:
	if Game.current != null:
		await App.show_title()
	_before = Settings.get_value("controls", "labels_seen")
	Settings.set_value("controls", "labels_seen", {})
	UiState.set_mode(UiState.Mode.GAME)
	_player = Player.new()
	_player.inventory.setup({"base_slots": 12, "belt_slots": 6, "base_kg": 30.0})
	_open()


func after_each() -> void:
	_ui.free()
	_player.free()
	InputRouter.touch_move = Vector2.ZERO
	InputRouter.device = InputRouter.Device.KEYBOARD_MOUSE
	Settings.set_value("controls", "labels_seen", _before)
	Settings.save_file()
	UiState.reset()


func _open() -> void:
	_ui = ControlLabels.add_to(tree.root, _player, null)
	_ui.set_process(false)


func test_moving_is_shown_until_one_moved() -> void:
	_ui.advance(0.1)
	check_eq(_ui.shown, ["move", "look"] as Array[String])
	check(_ui.keys_of("move").contains("W"), "with its keys: %s" % _ui.keys_of("move"))
	InputRouter.touch_move = Vector2.UP
	_ui.advance(1.5)
	check("move" in _ui.shown, "not known yet")
	_ui.advance(1.0)
	check(not "move" in _ui.shown, "known")


func test_a_control_shows_up_when_it_is_of_use() -> void:
	_ui.learn("move")
	_ui.advance(0.1)
	_ui.learn("move")
	_ui.learn("look")
	_ui.advance(0.1)
	check_eq(_ui.shown, [] as Array[String])
	InputRouter.intent.emit(&"inventory", &"press")
	_player.message.emit("msg.gain", {})
	_ui.advance(0.1)
	check_eq(_ui.shown, ["bag"] as Array[String], "after the first thing taken")
	InputRouter.intent.emit(&"inventory", &"press")
	_ui.advance(0.1)
	check_eq(_ui.shown, [] as Array[String], "used")


func test_standing_still_shows_how_to_rest() -> void:
	_ui.advance(0.1)
	_ui.learn("move")
	_ui.learn("look")
	_ui.advance(ControlLabels.STILL_S - 0.5)
	check(not "rest" in _ui.shown, "not at once")
	_ui.advance(1.0)
	check_eq(_ui.shown, ["rest"] as Array[String])
	check(_ui.keys_of("rest") != "", "with its key")
	InputRouter.touch_move = Vector2.UP
	_ui.advance(0.1)
	check(not "rest" in _ui.shown, "gone while walking on")
	InputRouter.touch_move = Vector2.ZERO
	_ui.advance(ControlLabels.STILL_S + 0.1)
	check("rest" in _ui.shown, "comes back")
	_player.rest.pose = PlayerRest.Pose.SIT
	_ui.advance(0.1)
	_ui.advance(0.1)
	check(not "rest" in _ui.shown, "done once: known")


func test_what_was_used_stays_known_on_that_device_only() -> void:
	_ui.advance(0.1)
	_ui.learn("move")
	_ui.learn("look")
	_ui.free()
	_open()
	_ui.advance(0.1)
	check_eq(_ui.shown, [] as Array[String], "in a new game too")
	InputRouter.device = InputRouter.Device.GAMEPAD
	_ui.advance(0.1)
	check_eq(_ui.shown, ["move", "look"] as Array[String], "but not with a gamepad")
	check_eq(_ui.keys_of("move"), InputRouter.glyph_text(&"move_left"), "one stick, one name")


func test_a_panel_hides_them() -> void:
	_ui.advance(0.1)
	check(_ui.visible)
	UiState.set_mode(UiState.Mode.PANEL, &"bag")
	_ui.advance(0.1)
	check(not _ui.visible)


## T-18-10: two labels at once are clear of the reticle, the belt and, on
## touch, the buttons.
func test_t_18_10_labels_are_clear_of_everything() -> void:
	_player.held_slot = -1
	var belt := BeltRow.add_to(tree.root, _player)
	belt.set_process(false)
	for device: int in [InputRouter.Device.KEYBOARD_MOUSE, InputRouter.Device.TOUCH]:
		InputRouter.device = device as InputRouter.Device
		_ui.advance(0.1)
		var screen := _ui.get_viewport_rect().size
		var pairs: Array[Rect2] = []
		for pair: Control in _ui._row.get_children():
			pairs.append(pair.get_rect())
		check_eq(pairs.size(), 2)
		check(not pairs[0].intersects(pairs[1]), "one beside the other")
		for r in pairs:
			check(not r.grow(20.0).has_point(screen * 0.5), "clear of the reticle")
			for i in 6:
				check(not r.intersects(belt.slot_rect(i).grow(8.0)), "clear of the belt")
			if device == InputRouter.Device.TOUCH:
				for intent: StringName in TouchButtons.LAYOUT:
					var b: Vector3 = TouchButtons.LAYOUT[intent]
					var at := screen * Vector2(b.x, b.y)
					var far := at.distance_to(at.clamp(r.position, r.end))
					check(far > b.z * screen.y * 0.5, "clear of %s" % intent)
	belt.free()
