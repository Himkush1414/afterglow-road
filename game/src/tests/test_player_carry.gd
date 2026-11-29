extends TestCase
## Log carry (12 §3, 10 §4.1; P7-05 "log carry scene test"): a carry item goes
## on the shoulder whatever its weight, not into the bag (r unchanged, the
## T-12-4 clause), the held tool is stowed, the motor's shoulder limits
## apply, belt selection is refused, dropping ends the carry.

var _root: Node3D
var _player: Player
var _messages: Array[String] = []
var _log := _def("log", "carry", "carry_shoulder", 30.0)
var _axe := _def("axe", "1h", "tool_1h", 1.2)


static func _def(id: String, hold: String, pose: String, kg: float) -> ItemDef:
	return (
		ItemDef
		. from_dict(
			{
				"id": id,
				"name_key": "item." + id,
				"category": "resource",
				"stack": 1,
				"weight_kg": kg,
				"material": "wood",
				"hold": hold,
				"held_pose": pose,
				"world_scene": "",
				"icon": "",
				"tool": null,
				"fuel": null,
				"effect": null,
				"place": null,
			}
		)
	)


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_messages.clear()


func after_each() -> void:
	_root.free()


func test_log_carry() -> void:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return
	_player = Player.new()
	_player.reads_input = false
	_root.add_child(_player)
	if not check(_player.setup(Appearance.default_of(cust), cust), ", ".join(_player.errors)):
		return
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	_player.cam.reads_input = false
	_player.message.connect(func(k: String, _a: Dictionary) -> void: _messages.append(k))
	for i in 3:
		await tree.process_frame
	_player.inventory.slots[0] = ItemStack.of(_axe)
	_player.select_belt(0)
	var r_before := _player.inventory.load_ratio()
	var w := WorldItem.new()
	w.setup(ItemStack.of(_log, 1))
	w.freeze = true
	_root.add_child(w)
	w.global_position = _player.cam.global_position + Vector3(0, 0, -0.9)
	await tree.physics_frame
	await tree.physics_frame
	_player.update_focus()
	check(_player.take_focused(), "a tap takes the log")
	for i in 10:
		_player.hands.advance(0.05)
	check(_player.held_stack != null and _player.held_stack.def == _log, "log carried")
	check_eq(_player.hands.held_pose, "carry_shoulder", "shoulder pose")
	check_eq(_player.motor.carry_mode, PlayerMotor.Carry.SHOULDER, "shoulder limits on")
	check(not _player.motor.can_sprint(), "no sprint while carrying")
	check_eq(_player.inventory.count_of(&"log"), 0, "not in the bag")
	check_near(_player.inventory.load_ratio(), r_before, 1e-6, "T-12-4: load ratio unchanged")
	check(_player.inventory.slots[0] != null, "the tool stays in its slot")
	_player.select_belt(0)
	check_eq(_messages.back(), "msg.hands_full", "no belt selection while carrying")
	var dropped := _player.drop_held()
	check(dropped != null and dropped.stack.def == _log, "log set down")
	check_eq(_player.motor.carry_mode, PlayerMotor.Carry.NONE, "carry ended")
