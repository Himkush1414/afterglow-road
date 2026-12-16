extends TestCase
## The player's off-hand torch (12 §5): the off-hand intent takes the belt
## torch beside an empty or 1h right hand and stows it again; the right
## hand taking a 2h item or the torch stows it; a 2h item refuses it.

var _root: Node3D
var _player: Player
var _messages: Array[String] = []
var _torch: ItemDef
var _knife := _def("knife", "1h")
var _axe := _def("axe", "2h")


static func _def(id: String, hold: String) -> ItemDef:
	return (
		ItemDef
		. from_dict(
			{
				"id": id,
				"name_key": "item." + id,
				"category": "tool",
				"stack": 1,
				"weight_kg": 0.5,
				"material": "wood",
				"hold": hold,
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
	_player.message.connect(func(k: String, _a: Dictionary) -> void: _messages.append(k))
	_player.reads_input = true  # the off-hand intent below
	_torch = _def(str((ContentDB.tuning("fire").get("torch", {}) as Dictionary).item), "1h")
	_player.inventory.slots[0] = ItemStack.of(_torch)
	_player.inventory.slots[1] = ItemStack.of(_axe)
	_player.inventory.slots[2] = ItemStack.of(_knife)
	return true


func _offhand() -> void:
	_player._on_intent(&"offhand", &"press")


func test_the_intent_takes_and_stows_the_belt_torch() -> void:
	if not _ready_player():
		return
	check(_player.torch_rules.is_torch(_torch), "the content's torch rules")
	_offhand()
	check_eq(_player.offhand.slot, 0, "the belt torch in the left hand")
	_player.select_belt(2)
	check_eq(_player.offhand.slot, 0, "kept beside a 1h item")
	_offhand()
	check_eq(_player.offhand.slot, -1, "stowed by the intent")


func test_the_right_hand_stows_or_refuses_it() -> void:
	if not _ready_player():
		return
	_offhand()
	_player.select_belt(1)
	check_eq(_player.offhand.slot, -1, "a 2h item stows it")
	_offhand()
	check(_messages.has("msg.hands_full") and _player.offhand.slot == -1, "refused beside 2h")
	_player.release_held()
	_offhand()
	_player.select_belt(0)
	check_eq(_player.offhand.slot, -1, "the right hand took the torch")


func _frames(n := 2) -> void:
	for i in n:
		await tree.physics_frame


func test_the_left_hand_shows_the_off_hand_torch() -> void:
	if not _ready_player():
		return
	_offhand()
	await _frames()
	var shown := _player.hands.held_left
	check(shown != null and shown.get_parent() != null, "shown in the left hand")
	await _frames()
	check(_player.hands.held_left == shown, "the same look, not rebuilt")
	_offhand()
	await _frames()
	check(_player.hands.held_left == null, "gone when stowed")
	check(not is_instance_valid(shown), "and freed")
	_offhand()
	await _frames()
	_player.inventory.remove(0)
	await _frames()
	check(_player.hands.held_left == null, "gone with its slot")
