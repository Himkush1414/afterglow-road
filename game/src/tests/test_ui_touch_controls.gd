extends TestCase
## The controls on a touch screen (18 §3.4): the stick, looking, several
## fingers at once, and nothing held on behind a panel.

var _ui: TouchControls
var _screen: Vector2


func before_each() -> void:
	if Game.current != null:
		await App.show_title()
	UiState.set_mode(UiState.Mode.GAME)
	InputRouter.device = InputRouter.Device.TOUCH
	_ui = TouchControls.new()
	_ui.set_process(false)
	tree.root.add_child(_ui)
	_screen = _ui.get_viewport_rect().size
	InputRouter.consume_look_delta()


func after_each() -> void:
	_ui.free()
	InputRouter.device = InputRouter.Device.KEYBOARD_MOUSE
	UiState.reset()


## A point at shares `x`, `y` of the screen.
func _at(x: float, y: float) -> Vector2:
	return _screen * Vector2(x, y)


## The way that pushes the stick by `share`.
func _far(share: float) -> Vector2:
	return Vector2(0.0, -_screen.y * TouchControls.STICK_RADIUS * share)


func test_it_is_there_only_for_touch() -> void:
	check(_ui.visible)
	InputRouter.device_changed.emit(InputRouter.Device.GAMEPAD)
	check(not _ui.visible)


func test_the_first_touch_counts() -> void:
	InputRouter.device_changed.emit(InputRouter.Device.KEYBOARD_MOUSE)
	check(not _ui.visible, "played with keys until now")
	var e := InputEventScreenTouch.new()
	e.position = _at(0.2, 0.7)
	e.pressed = true
	_ui._input(e)
	check_eq(_ui.fingers.values(), [TouchControls.Part.STICK])


func test_the_stick_walks_jogs_and_sprints() -> void:
	var from := _at(0.2, 0.7)
	_ui.down(0, from)
	check_eq(InputRouter.move_vector(), Vector2.ZERO, "it starts where the thumb lands")
	_ui.drag(0, from + _far(0.05), Vector2.ZERO)
	check_eq(InputRouter.move_vector(), Vector2.ZERO, "a thumb is never quite still")
	_ui.drag(0, from + _far(0.4), Vector2.ZERO)
	var slow := InputRouter.move_vector()
	check(slow.y < -0.4 and slow.y > -1.0 and absf(slow.x) < 0.01, "forward: %s" % slow)
	check(Input.is_action_pressed(&"walk"), "walking")
	_ui.drag(0, from + _far(0.7), Vector2.ZERO)
	check_near(InputRouter.move_vector().y, -1.0, 0.001)
	check(not Input.is_action_pressed(&"walk"), "jogging")
	_ui.advance(1.0)
	check(not Input.is_action_pressed(&"sprint"), "not pushed all the way")
	_ui.drag(0, from + _far(3.0), Vector2.ZERO)
	_ui.advance(0.2)
	check(not Input.is_action_pressed(&"sprint"), "not long enough")
	_ui.advance(0.2)
	check(Input.is_action_pressed(&"sprint"), "sprinting")
	_ui.drag(0, from + _far(0.7), Vector2.ZERO)
	_ui.advance(0.1)
	check(Input.is_action_pressed(&"sprint"), "until the thumb lets go")
	_ui.up(0)
	check(not Input.is_action_pressed(&"sprint"))
	check_eq(InputRouter.move_vector(), Vector2.ZERO, "and stands")


func test_one_finger_moves_and_another_looks() -> void:
	_ui.down(0, _at(0.2, 0.7))
	_ui.down(1, _at(0.7, 0.4))
	_ui.drag(0, _at(0.2, 0.7) + _far(0.7), Vector2(0, -90))
	check_eq(InputRouter.consume_look_delta(), Vector2.ZERO, "the stick does not turn the view")
	_ui.drag(1, _at(0.75, 0.4), Vector2(50, 0))
	check(InputRouter.consume_look_delta().x > 0.0, "the other finger does")
	_ui.up(1)
	check_near(InputRouter.move_vector().y, -1.0, 0.001, "still going")
	_ui.down(2, _at(0.3, 0.6))
	_ui.drag(2, _at(0.3, 0.5), Vector2(0, -80))
	check(InputRouter.consume_look_delta().y != 0.0, "there is only one stick")


func test_two_fingers_turn_what_is_being_placed() -> void:
	var sent := []
	var record := func(name: StringName, kind: StringName) -> void:
		if kind == &"press":
			sent.append(name)
	InputRouter.intent.connect(record)
	var middle := _at(0.6, 0.35)
	var arm := Vector2(_screen.y * 0.15, 0.0)
	_ui.down(0, middle)
	_ui.down(1, middle + arm)
	_ui.drag(1, middle + arm.rotated(1.0), Vector2(0, 30))
	check_eq(sent, [], "nothing is being placed")
	check(InputRouter.consume_look_delta().y > 0.0, "so it looks")
	_ui.drag(1, middle + arm, Vector2(0, -30))
	InputRouter.consume_look_delta()
	InputRouter.placing = true
	for i in 5:  # 50 degrees in small ways: three steps of 15
		_ui.drag(1, middle + arm.rotated(deg_to_rad(10.0 * (i + 1))), Vector2(0, 5))
	check_eq(sent, [&"rotate_cw", &"rotate_cw", &"rotate_cw"], "clockwise with the fingers")
	check_eq(InputRouter.consume_look_delta(), Vector2.ZERO, "the view stays")
	sent.clear()
	_ui.drag(1, middle + arm.rotated(deg_to_rad(28.0)), Vector2(0, -5))
	check_eq(sent, [&"rotate_ccw"], "and back")
	sent.clear()
	_ui.up(1)
	_ui.drag(0, middle + Vector2(40, 0), Vector2(40, 0))
	check(InputRouter.consume_look_delta().x > 0.0, "one finger looks")
	_ui.down(1, middle + arm)
	_ui.drag(1, middle + Vector2(41, 0), Vector2(-9, 0))
	_ui.drag(1, middle + Vector2(39, 0), Vector2(-2, 0))
	check_eq(sent, [], "fingers side by side tell no angle")
	InputRouter.placing = false
	InputRouter.intent.disconnect(record)


func test_the_player_arranges_the_buttons() -> void:
	var b := _ui.buttons
	var usual := _button(&"jump")
	var size := b.radius(&"jump")
	Settings.set_value(
		"controls",
		"touch_layout",
		{"jump": [0.7, 0.3, 1.5, 0.5], "crouch": [0.5, 0.5, 9.0, 0.0], "use": "?", "drop": [1, 2]}
	)
	check(b.middle(&"jump").is_equal_approx(_at(0.7, 0.3)), "where it was put")
	check_near(b.radius(&"jump"), size * 1.5, 0.01, "as large as wanted")
	check_eq(b.button_at(_at(0.7, 0.3)), &"jump", "and there it is pressed")
	check(b.button_at(usual) != &"jump", "no longer where it was")
	check_eq(b.layout_of(&"crouch"), [0.5, 0.5, 1.6, 0.2], "within reason")
	check_eq(b.changed.size(), 2, "nonsense is left out")
	Settings.set_value("controls", "touch_layout", {})
	check(b.middle(&"jump").is_equal_approx(usual), "back to the usual place")


func test_the_left_hand_gets_the_buttons() -> void:
	Settings.set_value("controls", "left_handed", true)
	check(_button(&"primary").x < _screen.x * 0.5, "the buttons change sides")
	_ui.down(0, _at(0.8, 0.7))
	check_eq(_ui.fingers.values(), [TouchControls.Part.STICK], "so does the stick")
	_ui.down(1, _at(0.35, 0.5))
	check_eq(_ui.fingers[1], TouchControls.Part.LOOK)
	Settings.set_value("controls", "left_handed", false)


## A finger that rests on a thing points at it, then holds its action down.
func test_a_long_press_does_what_holding_does() -> void:
	var sent := []
	var record := func(name: StringName, kind: StringName) -> void: sent.append([name, kind])
	InputRouter.intent.connect(record)
	var p := Player.new()
	p.interactor = Interactor.new()
	p.cam = PlayerCamera.new()
	var thing := Interactable.new()
	_ui.buttons.player = p
	var at := _at(0.6, 0.35)
	_ui.down(0, at)
	_ui.advance(0.1)
	check(not p.cam.aim.is_finite(), "a touch is no pointing yet")
	_ui.advance(0.15)
	check_eq(p.cam.aim, at, "what is under the finger")
	_ui.advance(0.4)
	check_eq(sent, [], "nothing there")
	p.interactor.focused = thing
	_ui.advance(0.01)
	check_eq(sent, [], "nothing to hold on it")
	thing.hold_key = "prompt.pack"
	_ui.advance(0.01)
	check_eq(sent, [[&"interact", &"hold"]], "at once, it rested long enough")
	_ui.drag(0, at + Vector2(200, 0), Vector2(200, 0))
	check_eq([p.cam.aim, InputRouter.consume_look_delta()], [at, Vector2.ZERO], "it stays on it")
	_ui.up(0)
	check_eq(sent.back(), [&"interact", &"release"])
	check(not p.cam.aim.is_finite(), "let go")
	sent.clear()
	_ui.down(0, at)
	_ui.drag(0, at + Vector2(_screen.y * 0.03, 0), Vector2(20, 0))
	_ui.advance(1.0)
	check_eq(sent, [], "a finger that moved looks around")
	_ui.up(0)
	thing.hold_intent = &"secondary"
	_ui.down(0, at)
	_ui.advance(0.6)
	check(Input.is_action_pressed(&"secondary"), "held for as long as the finger is there")
	UiState.set_mode(UiState.Mode.PANEL, &"bag")
	_ui.advance(0.01)
	check(
		not Input.is_action_pressed(&"secondary") and not p.cam.aim.is_finite(),
		"not behind a panel"
	)
	InputRouter.intent.disconnect(record)
	_ui.buttons.player = null
	thing.free()
	p.interactor.free()
	p.cam.free()
	p.free()


func test_a_panel_lets_everything_go() -> void:
	_ui.down(0, _at(0.2, 0.7))
	_ui.drag(0, _at(0.2, 0.7) + _far(1.0), Vector2.ZERO)
	_ui.advance(0.5)
	UiState.set_mode(UiState.Mode.PANEL, &"bag")
	_ui.advance(0.01)
	check_eq(InputRouter.move_vector(), Vector2.ZERO)
	check(not Input.is_action_pressed(&"sprint") and _ui.fingers.is_empty(), "nothing is held on")
	_ui.down(0, _at(0.2, 0.7))
	check(_ui.fingers.is_empty(), "nor taken up behind the panel")


func test_a_pause_lets_go_too() -> void:
	_ui.down(0, _at(0.2, 0.7))
	_ui.drag(0, _at(0.2, 0.7) + _far(1.0), Vector2.ZERO)
	_ui.set_process(true)
	tree.paused = true
	await tree.process_frame
	await tree.process_frame
	tree.paused = false
	check_eq(InputRouter.move_vector(), Vector2.ZERO)


func test_the_shadow_of_a_finger_is_no_swing() -> void:
	var sent := []
	var record := func(name: StringName, _kind: StringName) -> void: sent.append(name)
	InputRouter.intent.connect(record)
	for emulated: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = true
		if emulated:
			e.device = InputEvent.DEVICE_ID_EMULATION
		InputRouter.handle_event(e)
	InputRouter.intent.disconnect(record)
	check_eq(sent, [&"primary"], "only that of a real mouse")


## The middle of a button, there or not.
func _button(intent: StringName) -> Vector2:
	_ui.buttons.refresh(_ui.safe_area())
	return _ui.buttons.middle(intent)


func test_buttons_send_what_their_keys_send() -> void:
	var sent := []
	var record := func(name: StringName, kind: StringName) -> void: sent.append([name, kind])
	InputRouter.intent.connect(record)
	_ui.down(0, _button(&"primary"))
	check(Input.is_action_pressed(&"primary"), "held down")
	_ui.drag(0, _button(&"primary"), Vector2(40, 0))
	check(InputRouter.consume_look_delta().x > 0.0, "one can aim while working")
	_ui.down(1, _button(&"jump"))
	_ui.drag(1, _button(&"jump"), Vector2(40, 0))
	check_eq(InputRouter.consume_look_delta(), Vector2.ZERO, "but not with the other buttons")
	_ui.up(1)
	_ui.up(0)
	_ui.down(0, _button(&"journal"))
	_ui.up(0)
	InputRouter.intent.disconnect(record)
	check_eq(
		sent,
		[
			[&"primary", &"press"],
			[&"jump", &"press"],
			[&"jump", &"release"],
			[&"primary", &"release"],
			[&"journal", &"tap"],
		]
	)


func test_a_panel_lets_the_buttons_go() -> void:
	_ui.down(0, _button(&"primary"))
	UiState.set_mode(UiState.Mode.PANEL, &"bag")
	_ui.advance(0.01)
	check(not Input.is_action_pressed(&"primary") and _ui.buttons.held.is_empty())
	check(not _ui.buttons.visible, "and they are not there")


func test_some_buttons_are_there_only_when_they_do_something() -> void:
	_ui.buttons.refresh(_ui.safe_area())
	for intent: StringName in [&"interact", &"drop", &"secondary", &"rotate_cw"]:
		check(not _ui.buttons.shown.has(intent), "%s has nothing to do" % intent)
		check(_ui.buttons.button_at(_ui.buttons.middle(intent)) != intent, "nor is it hit")


## T-18-3: no button overlaps another or leaves the screen, nor lies where the
## stick may start.
func test_t_18_3_buttons_do_not_overlap() -> void:
	for screen: Vector2 in [
		Vector2(1280, 720), Vector2(1920, 1080), Vector2(2400, 1080), Vector2(2048, 1536)
	]:
		var all := TouchButtons.LAYOUT.keys()
		var stick := Rect2(
			screen * TouchControls.STICK_ZONE.position, screen * TouchControls.STICK_ZONE.size
		)
		for i in all.size():
			var a: Vector3 = TouchButtons.LAYOUT[all[i]]
			var at := screen * Vector2(a.x, a.y)
			var r := a.z * screen.y * 0.5
			var inside := Rect2(Vector2.ZERO, screen).grow(-r + 0.5)
			check(inside.has_point(at), "%s is on the screen at %s" % [all[i], screen])
			check(not stick.grow(r).has_point(at), "%s is clear of the stick" % all[i])
			for k in range(i + 1, all.size()):
				var b: Vector3 = TouchButtons.LAYOUT[all[k]]
				var gap := at.distance_to(screen * Vector2(b.x, b.y)) - r - b.z * screen.y * 0.5
				check(gap > 0.0, "%s and %s at %s" % [all[i], all[k], screen])
