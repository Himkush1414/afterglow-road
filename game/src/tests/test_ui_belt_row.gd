extends TestCase
## The belt at the bottom of the screen (18 §4): when it is there, where the
## slots are, and tapping them on a touch screen.

const EQ := preload("res://src/tests/test_equipment.gd")

var _row: BeltRow
var _player: Player


func before_each() -> void:
	if Game.current != null:
		await App.show_title()
	UiState.set_mode(UiState.Mode.GAME)
	_player = Player.new()
	_player.inventory.setup({"base_slots": 12, "belt_slots": 6, "base_kg": 30.0})
	_row = BeltRow.add_to(tree.root, _player)
	_row.set_process(false)


func after_each() -> void:
	_row.free()
	_player.free()
	InputRouter.device = InputRouter.Device.KEYBOARD_MOUSE
	UiState.reset()


func _put(slot: int, id := "axe") -> ItemStack:
	var s := ItemStack.of(EQ._worn(id, "tool", "", 1.0))
	_player.inventory.slots[slot] = s
	return s


func test_it_is_there_while_playing_with_something_on_the_belt() -> void:
	_row.advance(0.1, false)
	check(not _row.visible, "an empty belt")
	_put(8)
	_row.advance(0.1, false)
	check(not _row.visible, "in the bag, not on the belt")
	_put(2)
	_row.advance(0.1, false)
	check(_row.visible)
	UiState.set_mode(UiState.Mode.PANEL, &"bag")
	_row.advance(0.1, false)
	check(not _row.visible, "a panel is open")


func test_slots_are_centred_larger_on_touch_and_the_held_one_is_higher() -> void:
	_put(0)
	_player.held_slot = 0
	_row.advance(0.1, false)
	var screen := _row.get_viewport_rect().size
	var sizes := []
	for device: int in [InputRouter.Device.KEYBOARD_MOUSE, InputRouter.Device.TOUCH]:
		InputRouter.device = device as InputRouter.Device
		var first := _row.slot_rect(0)
		var last := _row.slot_rect(5)
		sizes.append(first.size.y)
		check_near(first.position.x, screen.x - last.end.x, 0.5, "centred")
		check(first.position.y < last.position.y, "the held one is higher")
		check(last.end.y <= screen.y, "on the screen")
	check(sizes[1] > sizes[0], "larger for a thumb")
	check_eq(_row.slot_at(_row.slot_rect(3).get_center()), 3)
	check_eq(_row.slot_at(Vector2.ZERO), -1)


func test_it_fades_when_nothing_changes_and_comes_back() -> void:
	_row.fade.configure({"minimal_idle_s": 6.0, "minimal_fade_s": 1.0})
	var s := _put(0)
	_row.advance(0.1, true)
	_row.advance(10.0, true)
	check_eq(_row.modulate.a, 0.0, "gone")
	s.dur -= 1
	_row.advance(0.1, true)
	check_eq(_row.modulate.a, 1.0, "the tool wore")


func test_a_tap_selects_and_a_long_press_on_a_torch_is_for_the_other_hand() -> void:
	InputRouter.device = InputRouter.Device.TOUCH
	_put(0)
	_put(1, "torch")
	var cfg := {"item": "torch"}
	for key in TorchRules.KEYS:
		cfg.get_or_add(key, 1)
	check(_player.torch_rules.setup(cfg))
	_row.advance(0.1, false)
	var touch := TouchControls.add_to(tree.root, _player)
	touch.set_process(false)
	var sent := []
	var record := func(name: StringName, kind: StringName) -> void:
		if kind == &"press":
			sent.append(name)
	InputRouter.intent.connect(record)
	touch.down(0, _row.slot_rect(0).get_center())
	touch.up(0)
	touch.down(0, _row.slot_rect(1).get_center())
	check_eq(sent, [&"belt_1"], "a torch waits for what the finger does")
	touch.up(0)
	touch.down(0, _row.slot_rect(1).get_center())
	touch.advance(0.5)
	touch.up(0)
	touch.down(0, _row.slot_rect(1).get_center())
	touch.let_go()
	InputRouter.intent.disconnect(record)
	touch.free()
	check_eq(sent, [&"belt_1", &"belt_2", &"offhand"])


## The larger slots leave the round buttons free (T-18-3).
func test_t_18_3_the_belt_is_clear_of_the_buttons() -> void:
	for screen: Vector2 in [
		Vector2(1280, 720), Vector2(1920, 1080), Vector2(2400, 1080), Vector2(2048, 1536)
	]:
		var side := screen.y * BeltRow.TOUCH_SLOT
		var wide := side * 6.0 + BeltRow.GAP_PX * screen.y / BeltRow.REF_HEIGHT * 5.0
		var raised := BeltRow.RAISED_PX * screen.y / BeltRow.REF_HEIGHT
		var top := screen.y * BeltRow.TOUCH_Y - side * 0.5 - raised
		var belt := Rect2((screen.x - wide) * 0.5, top, wide, side + raised)
		check(belt.end.y <= screen.y, "on the screen at %s" % screen)
		for intent: StringName in TouchButtons.LAYOUT:
			var b: Vector3 = TouchButtons.LAYOUT[intent]
			var at := screen * Vector2(b.x, b.y)
			var near := at.clamp(belt.position, belt.end)
			check(near.distance_to(at) > b.z * screen.y * 0.5, "%s at %s" % [intent, screen])
