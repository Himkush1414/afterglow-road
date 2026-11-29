extends TestCase
## Belt selection (12 §5): the slot's item in the right hand with its held
## pose, again empties, stepping wraps, the hand lets go when the slot
## changes, an item held from the world keeps the hands full.

var _root: Node3D
var _player: Player
var _messages: Array[String] = []
var _axe := _def("axe", 1, "tool_1h")
var _stick := _def("stick", 20, "small_1h")


static func _def(id: String, stack: int, pose: String) -> ItemDef:
	return (
		ItemDef
		. from_dict(
			{
				"id": id,
				"name_key": "item." + id,
				"category": "resource",
				"stack": stack,
				"weight_kg": 0.5,
				"material": "wood",
				"hold": "1h",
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
	_player.message.connect(func(k: String, _a: Dictionary) -> void: _messages.append(k))
	_player.inventory.slots[0] = ItemStack.of(_axe)
	_player.inventory.slots[1] = ItemStack.of(_stick, 5)
	return true


func test_select_again_and_step() -> void:
	if not _ready_player():
		return
	_player.select_belt(0)
	check(_player.held_stack == _player.inventory.slots[0], "slot 0 in the hand")
	check_eq(_player.hands.held_pose, "tool_1h", "item's held pose")
	check(_player.hands.held != null, "a visual in the hand")
	_player.select_belt(0)
	check(_player.held_stack == null and _player.hands.held == null, "again empties the hands")
	_player.step_belt(1)
	check_eq(_player.held_slot, 0, "next from nothing: first slot")
	_player.step_belt(1)
	check_eq(_player.held_slot, 1, "next: second slot")
	_player.step_belt(-1)
	_player.step_belt(-1)
	check_eq(_player.held_slot, -1, "previous onto an empty slot empties the hands")


func test_letting_go_and_hands_full() -> void:
	if not _ready_player():
		return
	_player.select_belt(1)
	_player.inventory.remove(1)
	check(_player.held_stack == null and _player.hands.held == null, "slot emptied: hand lets go")
	check(_player.hold_stack(ItemStack.of(_stick, 2), -1), "holding an item from the world")
	_player.select_belt(0)
	check_eq(_messages, ["msg.hands_full"] as Array[String], "hands full")
	check_eq(_player.held_slot, -1, "still holding the world item")
