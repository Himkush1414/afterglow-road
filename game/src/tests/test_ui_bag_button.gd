extends TestCase
## Touch Bag button (18 §3.4, Q-160): visible only on touch, placed and
## sized from the screen, sends the inventory intent.

var _button: BagButton
var _sent: Array = []


func before_each() -> void:
	_button = BagButton.new()
	tree.root.add_child(_button)
	_sent.clear()
	InputRouter.intent.connect(_record)


func after_each() -> void:
	InputRouter.intent.disconnect(_record)
	_button.free()
	InputRouter.device = InputRouter.Device.KEYBOARD_MOUSE


func test_visible_only_on_touch() -> void:
	check(not _button.visible, "hidden with keyboard and mouse")
	for device: int in [InputRouter.Device.TOUCH, InputRouter.Device.GAMEPAD]:
		InputRouter.device = device as InputRouter.Device
		InputRouter.device_changed.emit(device)
		check_eq(_button.visible, device == InputRouter.Device.TOUCH, "device %d" % device)


func test_place_and_size_from_the_screen() -> void:
	var screen := _button.get_viewport_rect().size
	var r := _button.get_rect()
	check_near(r.get_center().x, screen.x * 0.95, 0.5, "x at 95%")
	check_near(r.get_center().y, screen.y * 0.08, 0.5, "y at 8%")
	check_near(r.size.y, screen.y * 0.09, 0.5, "side 9% of the height")
	check_near(r.size.x, r.size.y, 0.01, "square")


func test_tap_sends_the_inventory_intent() -> void:
	_button.pressed.emit()
	check_eq(_sent, [[&"inventory", &"press"], [&"inventory", &"release"]])
	check_eq(_button.text, "intent.inventory", "keyed text")


func _record(name: StringName, kind: StringName) -> void:
	_sent.append([name, kind])
