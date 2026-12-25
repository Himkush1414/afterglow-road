extends TestCase
## Taking a focused loose item (12 §3): reach, then into the inventory;
## too heavy, no room and gone messages; one take at a time.

var _root: Node3D
var _player: Player
var _messages: Array[String] = []
var _stone := _def("stone", 5, 1.0)
var _axe := _def("axe", 1, 1.0)


static func _def(id: String, stack: int, kg: float) -> ItemDef:
	return (
		ItemDef
		. from_dict(
			{
				"id": id,
				"name_key": "item." + id,
				"category": "resource",
				"stack": stack,
				"weight_kg": kg,
				"material": "stone",
				"hold": "1h",
				"held_pose": "small_1h",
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


func _ready_player() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return false
	_player = Player.new()
	_player.reads_input = false
	_root.add_child(_player)
	if not check(_player.setup(Appearance.default_of(cust), cust), ", ".join(_player.errors)):
		return false
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	_player.cam.reads_input = false
	_player.message.connect(func(k: String, _a: Dictionary) -> void: _messages.append(k))
	for i in 3:
		await tree.process_frame
	return true


func _item_in_front(n: int) -> WorldItem:
	var w := WorldItem.new()
	w.setup(ItemStack.of(_stone, n))
	w.freeze = true
	_root.add_child(w)
	w.global_position = _player.cam.global_position + Vector3(0, 0, -0.8)  # on the level view line
	await tree.physics_frame
	await tree.physics_frame
	_player.update_focus()
	return w


func _finish_reach() -> void:
	for i in 10:
		_player.hands.advance(0.05)


func test_take_stores_and_removes_the_item() -> void:
	if not await _ready_player():
		return
	var w := await _item_in_front(3)
	check(_player.interactor.focused == w.interactable, "item focused")
	check(_player.take_focused(), "take started")
	check(not _player.take_focused(), "one take at a time")
	_finish_reach()
	check_eq(_player.inventory.count_of(&"stone"), 3, "in the inventory")
	check(_messages.has("msg.gain"), "a gain toast is reported")
	check(w.is_queued_for_deletion(), "gone from the world")
	check(_player.motor.load_ratio > 0.0, "load follows")


## A finger that rests on a thing beside the middle of the view points at it.
func test_a_finger_points_beside_the_middle() -> void:
	if not await _ready_player():
		return
	var w := await _item_in_front(1)
	w.global_position += Vector3(0.6, -0.3, 0.0)
	await tree.physics_frame
	await tree.physics_frame
	_player.update_focus()
	check(_player.interactor.focused == null, "not in the middle")
	_player.cam.aim = _player.cam.unproject_position(w.global_position)
	_player.update_focus()
	check(_player.interactor.focused == w.interactable, "under the finger")
	_player.cam.aim = Vector2.INF
	_player.update_focus()
	check(_player.interactor.focused == null, "the finger is gone")


func test_refusals() -> void:
	if not await _ready_player():
		return
	var w := await _item_in_front(2)
	_player.motor.load_ratio = 1.5
	check(not _player.take_focused(), "refused at the load limit")
	check_eq(_messages, ["msg.too_heavy"] as Array[String], "too heavy message")
	_player.motor.load_ratio = 0.0
	for i in _player.inventory.slots.size():
		_player.inventory.slots[i] = ItemStack.of(_axe)
	_player.take_focused()
	_finish_reach()
	check_eq(_messages.back(), "msg.no_room", "no room with full slots")
	check_eq(w.stack.n, 2, "nothing taken")
	_player.take_focused()
	w.queue_free()
	_finish_reach()
	check_eq(_messages.back(), "msg.gone", "gone during the reach")


## Whatever the item is, taking it leaves the hands as they were.
func test_nothing_taken_ever_enters_the_hands() -> void:
	if not await _ready_player():
		return
	var big := _def("beam", 1, 1.0)
	big.hold = &"carry"
	for held: bool in [false, true]:
		if held:
			_player.inventory.slots[0] = ItemStack.of(_axe)
			_player.select_belt(0)
		var w := await _item_in_front(1)
		w.stack = ItemStack.of(big)
		_player.take_focused()
		_finish_reach()
		check(w.is_queued_for_deletion(), "taken")
		check_eq(_player.held_stack != null, held, "the hands hold what they held")
	check_eq(_player.inventory.count_of(&"beam"), 2, "both in the bag")
	check(_player.held_stack.def == _axe, "still the tool")


func test_what_does_not_fit_stays_on_the_ground() -> void:
	if not await _ready_player():
		return
	for i in _player.inventory.slots.size():
		_player.inventory.slots[i] = ItemStack.of(_axe)
	_player.inventory.slots[7] = ItemStack.of(_stone, 4)
	var w := await _item_in_front(3)
	_player.take_focused()
	_finish_reach()
	check_eq(_player.inventory.slots[7].n, 5, "what fits goes into the bag")
	check(_player.held_stack == null, "nothing in the empty hands")
	check(not w.is_queued_for_deletion() and w.stack.n == 2, "the rest still lies there")
	check_eq(_messages, ["msg.gain", "msg.no_room"] as Array[String], "and both are told")
