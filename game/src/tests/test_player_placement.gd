extends TestCase
## Placing the held item (12 §4): secondary enters and cancels, focus off
## while placing, rotate turns the ghost, primary places a valid pose (belt
## slot emptied) and reports an invalid one.

const GATHERING := {
	"hit_s": {"chop": 0.45},
	"hands": {"swing_s": 1.0, "hit_s": 0.5, "stamina": 2, "power": 6},
	"reach_m": 2.5,
	"hit_radius_m": 0.15,
	"tired_cycle_mult": 2.0
}

var _root: Node3D
var _player: Player
var _messages: Array[String] = []
var _stone := (
	ItemDef
	. from_dict(
		{
			"id": "stone",
			"name_key": "item.stone",
			"category": "resource",
			"stack": 5,
			"weight_kg": 1.0,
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
	InputRouter.placing = false


func _box(size: Vector3, at: Vector3, tilt_deg := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	_root.add_child(body)
	body.global_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(tilt_deg)), at)
	return body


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
	_player.cam.pitch = -0.8  # looking down at the ground ahead, well within reach
	_player.message.connect(func(k: String, _a: Dictionary) -> void: _messages.append(k))
	for i in 3:
		await tree.process_frame
	return true


func _ticks(n := 3) -> void:
	for i in n:
		await tree.physics_frame


func test_place_from_the_belt() -> void:
	if not await _ready_player():
		return
	_box(Vector3(8, 0.1, 8), Vector3(0, -0.05, 0))
	_player.inventory.slots[0] = ItemStack.of(_stone, 1)
	_player.select_belt(0)
	_player.toggle_placement()
	check(_player.placing(), "secondary enters placement")
	check(_player.interactor.blocked and InputRouter.placing, "focus off, wheel rotates")
	await _ticks()
	check(_player.placement.valid, "valid on flat ground: %s" % _player.placement.reason)
	var pose := _player.placement.pose
	var w := _player.confirm_placement()
	check(w != null and w.global_transform.is_equal_approx(pose), "placed at the ghost pose")
	check(w.sleeping, "at rest")
	check(_player.inventory.slots[0] == null and _player.held_stack == null, "slot and hand empty")
	check(not _player.placing() and not InputRouter.placing, "placement ended")


func test_cancel_rotate_and_invalid() -> void:
	if not await _ready_player():
		return
	_box(Vector3(8, 0.1, 8), Vector3(0, 0.4, -1.5), 35.0)
	_player.hold_stack(ItemStack.of(_stone, 1), -1)
	_player.toggle_placement()
	_player.placement.rotate_steps(1)
	check(_player.placement.yaw < 0.0, "rotate turns the ghost clockwise")
	await _ticks()
	check(_player.confirm_placement() == null, "invalid pose not placed")
	check_eq(_messages.back(), "ghost.steep", "reason reported")
	check(_player.placing() and _player.held_stack != null, "still placing, still held")
	_player.toggle_placement()
	check(not _player.placing() and not _player.interactor.blocked, "secondary again cancels")
	check(_player.held_stack != null, "the item stays in the hand")


func test_a_primary_press_on_an_invalid_place_swings_a_tool() -> void:
	if not await _ready_player():
		return
	_player.reads_input = true
	if not check(_player.tools.setup(GATHERING), "tools ready"):
		return
	_box(Vector3(8, 0.1, 8), Vector3(0, 0.4, -1.5), 60.0)
	_player.hold_stack(ItemStack.of(_axe(), 1), -1)
	_player.toggle_placement()
	await _ticks()
	check(_player.placing() and not _player.placement.valid, "aimed at a steep side")
	_player._on_intent(&"primary", &"press")
	check(not _player.placing(), "placement left")
	check(_player.tools.swing.busy(), "the tool swings")
	check(_messages.is_empty(), "no complaint: %s" % [_messages])
	check(_player.held_stack != null, "still held")


func _axe() -> ItemDef:
	return (
		ItemDef
		. from_dict(
			{
				"id": "axe",
				"name_key": "item.axe",
				"category": "tool",
				"stack": 1,
				"weight_kg": 1.0,
				"material": "stone",
				"hold": "1h",
				"held_pose": "small_1h",
				"world_scene": "",
				"icon": "",
				"tool":
				{
					"class": "chop",
					"tier": 1,
					"power": 8,
					"swing_s": 1.0,
					"stamina": 5,
					"durability": 100,
				},
				"fuel": null,
				"effect": null,
				"place": null,
			}
		)
	)
