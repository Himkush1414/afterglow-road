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
	_player.belt.step(1)
	check_eq(_player.held_slot, 0, "next from nothing: first slot")
	_player.belt.step(1)
	check_eq(_player.held_slot, 1, "next: second slot")
	_player.belt.step(-1)
	_player.belt.step(-1)
	check_eq(_player.held_slot, -1, "previous onto an empty slot empties the hands")


func test_letting_go_and_hands_full() -> void:
	if not _ready_player():
		return
	_player.select_belt(1)
	_player.inventory.remove(1)
	check(_player.held_stack == null and _player.hands.held == null, "slot emptied: hand lets go")
	var sticks := ItemStack.of(_stick, 2)
	check(_player.hold_stack(sticks, -1), "holding an item from the world")
	var bag := _player.inventory
	for i in range(1, bag.slots.size()):
		bag.slots[i] = ItemStack.of((bag.slots[0] as ItemStack).def)
	_player.select_belt(0)
	check_eq(_messages, ["msg.hands_full"] as Array[String], "no room: hands full")
	check(_player.held_stack == sticks, "still holding the world item")
	bag.slots[3] = null
	_player.select_belt(0)
	check_eq(_player.held_slot, 0, "with room the hands take the belt item")
	check_eq(bag.count_of(_stick.id), 2, "the world item is in the bag")


func test_the_stow_key_empties_the_hands_and_takes_out_again() -> void:
	if not _ready_player():
		return
	_player.belt.stow()
	check(_player.held_stack == null, "nothing to take out yet")
	_player.select_belt(0)
	var tool := _player.held_stack
	_player.belt.stow()
	check(_player.held_stack == null and _player.hands.held == null, "empty hands")
	for i in 5:
		await tree.physics_frame
	check(_player.held_stack == null, "and they stay empty")
	_player.belt.stow()
	check(_player.held_stack == tool and _player.held_slot == 0, "the same tool again")
	_player.belt.stow()
	_player.inventory.remove(0)
	_player.belt.stow()
	check(_player.held_stack == null, "what is gone is not taken out")


## The hand with the item stays inside the view, wherever the player looks.
func test_a_held_item_is_in_the_view() -> void:
	if not _ready_player():
		return
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED  # no falling
	var skel := _player.body.skeleton
	var bone := skel.find_bone("RightHand")
	var seen: Array[Vector3] = [Vector3.ZERO]
	_player.body.hold_arm.modification_processed.connect(
		func() -> void:
			var at := skel.global_transform * skel.get_bone_global_pose(bone).origin
			seen[0] = _player.cam.global_transform.affine_inverse() * at
	)
	_player.select_belt(0)
	var wait_s := float(ContentDB.tuning("movement").anim_blend_s) + 0.3
	for pitch: float in [0.0, -75.0, 80.0]:
		_player.cam.pitch = deg_to_rad(pitch)
		await tree.create_timer(wait_s).timeout
		var at := seen[0]
		var below := rad_to_deg(atan2(-at.y, -at.z))
		check(at.z < 0.0 and absf(below) < _player.cam.fov * 0.5, "pitch %.0f: %s" % [pitch, at])
	_player.select_belt(0)
	await tree.create_timer(wait_s).timeout
	check_eq(_player.body.hold_arm.amount, 0.0, "empty hands: the arm hangs again")


## A swing under way turns the holding hand down to the strike.
func test_a_swing_moves_the_holding_hand() -> void:
	if not _ready_player():
		return
	_player.body.update_body()
	var rest := _player.body.hold_arm.target
	var level := _player.body.hold_arm.pitch
	check(_player.tools.press(), "bare hands swing too")
	var hands: Dictionary = ContentDB.tuning("gathering").hands
	_player.tools.swing.tick(float(hands.hit_s), false)
	_player.body.update_body()
	check(_player.body.hold_arm.pitch < level - 0.5, "turned down at the hit")
	check(_player.body.hold_arm.target.distance_to(rest) > 0.05, "moved")
	_player.tools.cancel()
	_player.body.update_body()
	check_near(_player.body.hold_arm.target.distance_to(rest), 0.0, 1e-3, "back when cancelled")


## A held swing tool is placed by ToolView and stays in the view at a wall.
func test_a_swing_tool_meets_what_it_strikes() -> void:
	if not _ready_player():
		return
	var axe := _def("hewer", 1, "tool_1h")
	axe.tool = ItemDef.Tool.new()
	axe.tool.tool_class = &"chop"
	axe.tool.swing_s = 1.0
	_player.inventory.slots[2] = ItemStack.of(axe)
	_player.body.update_body()
	check(not _player.body.hold_arm.turn_set, "empty hands: the plain hold")
	_player.select_belt(2)
	var shown: Variant = _player.tools.hand_in_view()
	if not check(shown is Transform3D, "the hand has a place"):
		return
	_player.body.animator.hold_amount = 1.0
	_player.body.arm_retract = 1.0
	_player.body.update_body()
	check(_player.body.hold_arm.turn_set, "the arm follows it")
	check_eq(_player.body.hold_arm.amount, 1.0, "not pulled out of the view")
	check_eq(_player.body.support_arm.amount, 1.0, "the left hand holds the handle too")
	check(not _player.hands.get("_left_ik").active, "no other modifier moves the left arm")
	_player.body.arm_retract = 0.0
	_player.select_belt(1)
	_player.body.update_body()
	check_eq(_player.body.support_arm.amount, 0.0, "and lets go with the tool")
	var own := _player.tools.view.has_own(&"small_1h")
	check(
		(_player.tools.hand_in_view() == null) != own,
		"other items: their pose, else the plain hold"
	)
