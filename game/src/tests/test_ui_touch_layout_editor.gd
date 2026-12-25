extends TestCase
## Arranging the touch buttons: moving, sizes, what is in the way, the left
## hand, going back, and that the game's buttons follow.

var _ui: TouchLayoutEditor
var _screen: Vector2
var _window: Vector2i


func before_each() -> void:
	if Game.current != null:
		await App.show_title()
	Settings.set_value("controls", "touch_layout", {})
	Settings.set_value("controls", "left_handed", false)
	_window = tree.root.size
	_ui = TouchLayoutEditor.new()
	tree.root.add_child(_ui)
	await _show_on(Vector2i(1920, 1080))


func after_each() -> void:
	_ui.free()
	tree.root.size = _window
	Settings.set_value("controls", "touch_layout", {})
	Settings.set_value("controls", "left_handed", false)
	Settings.save_file()


## Opens the editor on a screen of `size`.
func _show_on(size: Vector2i) -> void:
	tree.root.size = size
	await tree.process_frame
	_screen = _ui.get_viewport_rect().size
	_ui.open(Rect2(Vector2.ZERO, _screen))
	await tree.process_frame


func _at(x: float, y: float) -> Vector2:
	return _screen * Vector2(x, y)


func test_the_usual_layout_fits() -> void:
	for size: Vector2i in [Vector2i(1920, 1080), Vector2i(2400, 1080), Vector2i(2048, 1536)]:
		await _show_on(size)
		for left: bool in [false, true]:
			_ui.left_button.button_pressed = left
			for intent: StringName in TouchButtons.LAYOUT:
				var ok := _ui.fits(intent, _ui.buttons.layout_of(intent))
				check(ok, "%s at %s, left %s" % [intent, size, left])
				check(_ui.buttons.shown[intent] != "", "%s has a word" % intent)


func test_a_button_goes_where_it_is_dragged() -> void:
	var b := _ui.buttons
	var from := b.middle(&"jump")
	_ui.grab(from + Vector2(5, 5))
	check_eq(_ui.chosen, &"jump")
	_ui.drag(_at(0.9, 0.42) + Vector2(5, 5))
	check(b.middle(&"jump").is_equal_approx(_at(0.9, 0.42)), "by its place in the hand")
	_ui.drag(b.middle(&"primary"))
	var gap := b.middle(&"jump").distance_to(b.middle(&"primary"))
	check(gap > b.radius(&"jump") + b.radius(&"primary"), "never onto another")
	_ui.drag(Vector2(-500, _screen.y * 0.6))
	var zone := TouchControls.stick_zone(b.safe, false)
	check(b.middle(&"jump").x > zone.end.x, "nor where the stick starts")
	_ui.let_go()
	var there := b.middle(&"jump")
	_ui.drag(_at(0.9, 0.42))
	check_eq(b.middle(&"jump"), there, "let go")
	_ui.reset()
	check(b.middle(&"jump").is_equal_approx(from), "back to the usual place")


func test_size_and_opacity_come_from_the_sliders() -> void:
	var r := _ui.buttons.radius(&"journal")
	_ui.choose(&"journal")
	_ui.size_slider.value = 0.8
	_ui.opacity_slider.value = 0.5
	check_near(_ui.buttons.radius(&"journal"), r * 0.8, 0.01)
	check_near(float(_ui.buttons.layout_of(&"journal")[3]), 0.5, 1e-6)
	_ui.grab(_ui.buttons.middle(&"journal"))
	for i in 20:
		_ui.drag(_ui.buttons.middle(&"journal") + Vector2(10, 0))
	_ui.size_slider.value = 1.6  # it lies beside its neighbour now
	check_near(_ui.buttons.radius(&"journal"), r * 0.8, 0.01, "no room for that")
	check_near(_ui.size_slider.value, 0.8, 1e-6, "and the slider says so")
	_ui.choose(&"pause")
	check_near(_ui.size_slider.value, 1.0, 1e-6, "each has its own")


func test_two_fingers_change_the_size() -> void:
	_ui.choose(&"interact")
	var r := _ui.buttons.radius(&"interact")
	for i in 2:
		var t := InputEventScreenTouch.new()
		t.index = i
		t.pressed = true
		t.position = _at(0.5, 0.2) + Vector2(100.0 * i, 0.0)
		_ui._input(t)
	var d := InputEventScreenDrag.new()
	d.index = 1
	d.position = _at(0.5, 0.2) + Vector2(80, 0)
	_ui._input(d)
	check_near(_ui.buttons.radius(&"interact"), r * 0.8, 0.01)


func test_the_left_hand_moves_the_same_button() -> void:
	_ui.left_button.button_pressed = true
	check(_ui.buttons.middle(&"jump").x < _screen.x * 0.5, "mirrored at once")
	_ui.grab(_ui.buttons.middle(&"jump"))
	_ui.drag(_at(0.1, 0.42))
	check(_ui.buttons.middle(&"jump").is_equal_approx(_at(0.1, 0.42)), "it follows the finger")
	_ui.left_button.button_pressed = false
	check(_ui.buttons.middle(&"jump").is_equal_approx(_at(0.9, 0.42)), "kept for the right hand")
