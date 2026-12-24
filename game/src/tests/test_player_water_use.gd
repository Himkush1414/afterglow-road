extends TestCase
## Player and water (12 §6, Q-165): Primary drinks from the held container,
## holding Interact fills it from fresh water ahead, Interact with empty
## hands drinks from the water; not from the sea, not out of reach.

const EQ := preload("res://src/tests/test_equipment.gd")


class FakeWater:
	extends RefCounted
	var kind := &"stream"
	var surface := 0.0

	func kind_at(_p: Vector3) -> StringName:
		return kind

	func surface_y(_p: Vector3) -> float:
		return surface


var _root: Node3D
var _player: Player
var _water := FakeWater.new()
var _drinks: Array = []
var _bottle := EQ._worn("bottle", "container", "", 0.2)


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_drinks.clear()
	_bottle.effect = {"kind": "container", "liters": 1}


func after_each() -> void:
	_root.free()


func _ready_player() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		return false  # content without body scenes (the sample)
	_player = Player.new()
	_root.add_child(_player)
	if not check(_player.setup(Appearance.default_of(cust), cust), ", ".join(_player.errors)):
		return false
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	_player.cam.reads_input = false
	_player.cam.pitch = -PI / 3.0  # looking down
	_player.motor.water = _water
	_player.drank.connect(func(t: float, ill: float) -> void: _drinks.append([t, ill]))
	for i in 3:
		await tree.process_frame
	_water.surface = _player.cam.global_position.y - 0.5  # within reach below the eye
	return true


func test_primary_drinks_from_the_held_container() -> void:
	if not await _ready_player():
		return
	var b := ItemStack.of(_bottle)
	WaterRules.fill(b, true)
	_player.hold_stack(b, -1)
	InputRouter.intent.emit(&"primary", &"press")
	check_eq(_drinks, [[20.0, 0.0]], "one clean drink")
	check_near(b.liters, 0.75, 1e-6, "0.25 L less")


func test_hold_interact_fills_from_fresh_water_only() -> void:
	if not await _ready_player():
		return
	var b := ItemStack.of(_bottle)
	_player.hold_stack(b, -1)
	_water.kind = &"sea"
	InputRouter.intent.emit(&"interact", &"hold")
	check_eq(b.liters, 0.0, "not from the sea")
	_water.kind = &"stream"
	_water.surface -= 10.0
	InputRouter.intent.emit(&"interact", &"hold")
	check_eq(b.liters, 0.0, "not out of reach")
	_water.surface += 10.0
	InputRouter.intent.emit(&"interact", &"hold")
	check(b.liters == 1.0 and not b.clean, "filled: 1 L unboiled")


func test_empty_hands_drink_from_the_water() -> void:
	if not await _ready_player():
		return
	InputRouter.intent.emit(&"interact", &"tap")
	check_eq(_drinks, [[20.0, 0.35]], "one unboiled drink")
	_water.kind = &"sea"
	InputRouter.intent.emit(&"interact", &"tap")
	check_eq(_drinks.size(), 1, "not the sea")


func test_the_word_for_the_touch_button() -> void:
	check_eq(WaterRules.word(null), "prompt.drink")
	check_eq(WaterRules.word(ItemStack.of(_bottle)), "prompt.fill")
	check_eq(WaterRules.word(ItemStack.of(EQ._worn("cap", "clothing", "head", 0.1))), "")
