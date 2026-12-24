extends TestCase
## Buzzes of a phone (18 §3.4): what gives one, how long, and only for touch
## with the setting on.

var _player: Player
var _feel: Haptics
var _felt: Array[int] = []


func before_each() -> void:
	_felt.clear()
	Haptics.buzz = func(ms: int) -> void: _felt.append(ms)
	InputRouter.device = InputRouter.Device.TOUCH
	_player = Player.new()
	_feel = Haptics.follow(_player)


func after_each() -> void:
	_player.free()
	Haptics.buzz = Input.vibrate_handheld
	InputRouter.device = InputRouter.Device.KEYBOARD_MOUSE
	Settings.set_value("controls", "haptics", true)


func test_a_tick_for_hits_takes_and_putting_down() -> void:
	_player.tools.landed.emit({}, null, &"")
	check_eq(_felt, [] as Array[int], "a swing through the air")
	_player.tools.landed.emit({"point": Vector3.ZERO}, null, &"")
	_player.message.emit("msg.gain", {})
	_player.put_down.emit()
	check_eq(_felt, [20, 20, 20] as Array[int])
	_player.message.emit("msg.fish_bites", {})
	check_eq(_felt.back(), 80, "a bite")


func test_harm_buzzes_but_not_without_end() -> void:
	_player.vitals.hurts += 1
	_feel._process(0.1)
	check_eq(_felt, [80] as Array[int])
	for i in 5:
		_player.vitals.hurts += 1
		_feel._process(0.05)
	check_eq(_felt.size(), 1, "it still burns")
	_feel._process(1.0)
	check_eq(_felt.size(), 2)
	_feel._process(1.0)
	check_eq(_felt.size(), 2, "it stopped")


func test_only_for_touch_and_with_the_setting() -> void:
	Settings.set_value("controls", "haptics", false)
	Haptics.pulse(20)
	Settings.set_value("controls", "haptics", true)
	InputRouter.device = InputRouter.Device.GAMEPAD
	Haptics.pulse(20)
	check_eq(_felt, [] as Array[int])
