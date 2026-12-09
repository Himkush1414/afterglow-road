extends TestCase
## Holding Primary with food or a heal item in hand (13 §9, Q-172): one is
## consumed after its use time; letting go earlier cancels; the bag slot
## or the hand loses it.

var _root: Node3D
var _player: Player


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)


func after_each() -> void:
	_root.free()


func _ready_player() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return false
	_player = Player.new()
	_root.add_child(_player)
	if not check(_player.setup(Appearance.default_of(cust), cust), ", ".join(_player.errors)):
		return false
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	_player.stamina.process_mode = Node.PROCESS_MODE_DISABLED
	_player.cam.reads_input = false
	await tree.physics_frame
	return true


func _food(n: int, use_s: float) -> ItemStack:
	var d := (
		ItemDef
		. from_dict(
			{
				"id": "snack",
				"name_key": "item.snack",
				"category": "food",
				"stack": 5,
				"weight_kg": 0.1,
				"material": "wood",
				"hold": "1h",
				"held_pose": "small_1h",
				"world_scene": "",
				"icon": "",
				"tool": null,
				"fuel": null,
				"effect": {"kind": "food", "hunger": 5, "spoil_gh": 0, "use_time_s": use_s},
				"place": null,
			}
		)
	)
	return ItemStack.of(d, n, 0.0)


## Waits `s` seconds of physics frames.
func _wait(s: float) -> void:
	var left := s
	while left > 0.0:
		await tree.physics_frame
		left -= 1.0 / float(Engine.physics_ticks_per_second)


func test_hold_primary_eats_from_the_belt() -> void:
	if not await _ready_player():
		return
	_player.inventory.slots[0] = _food(2, 0.2)
	_player.select_belt(0)
	check(_player.held_stack != null, "holding the food")
	_player.vitals.hunger = 0.0
	InputRouter.intent.emit(&"primary", &"press")
	await _wait(0.1)
	check_near(_player.vitals.hunger, 0.0, 1e-3, "not yet")
	await _wait(0.2)
	check_near(_player.vitals.hunger, 5.0, 1e-2, "eaten after its use time")
	check_eq((_player.inventory.slots[0] as ItemStack).n, 1, "one left in the slot")
	check(_player.held_stack != null, "still holding the rest")
	InputRouter.intent.emit(&"primary", &"release")
	InputRouter.intent.emit(&"primary", &"press")
	await _wait(0.3)
	check(_player.inventory.slots[0] == null, "the last one eaten")
	check(_player.held_stack == null, "the hand is empty")


func test_letting_go_early_cancels() -> void:
	if not await _ready_player():
		return
	_player.inventory.slots[0] = _food(1, 0.3)
	_player.select_belt(0)
	_player.vitals.hunger = 0.0
	InputRouter.intent.emit(&"primary", &"press")
	await _wait(0.1)
	InputRouter.intent.emit(&"primary", &"release")
	await _wait(0.4)
	check_near(_player.vitals.hunger, 0.0, 1e-3, "nothing eaten")
	check_eq((_player.inventory.slots[0] as ItemStack).n, 1, "still there")


func test_eats_from_the_hands() -> void:
	if not await _ready_player():
		return
	var s := _food(1, 0.0)
	_player.hold_stack(s, -1)
	_player.vitals.hunger = 0.0
	InputRouter.intent.emit(&"primary", &"press")
	await _wait(0.05)
	check_near(_player.vitals.hunger, 5.0, 1e-2, "eaten")
	check(_player.held_stack == null, "the hand is empty")
