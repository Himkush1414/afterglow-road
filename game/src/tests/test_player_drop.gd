extends TestCase
## Drop and throw the held item (12 §3, 07 §3.3): drop ahead of the chest at
## the drop speed, belt stack leaves its slot, throw speed and direction,
## first impact reported with ½mv² and passed to a target; dropping a bag
## slot (the bag's Drop action) the same way.

var _root: Node3D
var _player: Player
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
var _hits := []


class Target:
	extends StaticBody3D
	var damage := -1.0

	func take_impact(hp: float, _by: Node) -> void:
		damage = hp


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_hits.clear()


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
	_player.clock_now = func() -> float: return 321.0
	for i in 3:
		await tree.process_frame
	return true


func test_drop_from_the_belt() -> void:
	if not await _ready_player():
		return
	var cfg := ContentDB.tuning("handling")
	_player.inventory.slots[0] = ItemStack.of(_stone, 2)
	_player.select_belt(0)
	var chest := _player.chest_position()
	var w := _player.drop_held()
	check(w != null and w.is_inside_tree(), "placed in the world")
	check(_player.held_stack == null and _player.inventory.slots[0] == null, "hand and slot empty")
	var ahead := w.global_position - chest
	check_near(Vector2(ahead.x, ahead.z).length(), float(cfg.drop_ahead_m), 1e-3, "ahead")
	check_near(ahead.y, 0.0, 1e-3, "at chest height")
	check_near(w.linear_velocity.length(), float(cfg.drop_ms), 1e-3, "drop speed")
	check(w.by_player and w.dropped_gmin == 321.0 and w.stack.n == 2, "player drop data")
	check(_player.drop_held() == null, "nothing held: nothing dropped")


func test_drop_a_bag_slot_and_the_held_slot() -> void:
	if not await _ready_player():
		return
	var cfg := ContentDB.tuning("handling")
	_player.inventory.slots[6] = ItemStack.of(_stone, 3)
	_player.inventory.slots[0] = ItemStack.of(_stone, 1)
	_player.select_belt(0)
	var chest := _player.chest_position()
	var w := _player.drop_slot(6)
	check(w != null and w.is_inside_tree(), "placed in the world")
	check(_player.inventory.slots[6] == null and w.stack.n == 3, "the whole stack left the bag")
	check(_player.held_slot == 0, "the hands keep the belt item")
	var ahead := w.global_position - chest
	check_near(Vector2(ahead.x, ahead.z).length(), float(cfg.drop_ahead_m), 1e-3, "ahead")
	check_near(w.linear_velocity.length(), float(cfg.drop_ms), 1e-3, "drop speed")
	check(w.by_player and w.dropped_gmin == 321.0, "player drop data")
	var held := _player.drop_slot(0)
	check(held != null and _player.held_stack == null, "dropping the held slot empties the hands")
	check(_player.hands.held == null, "no visual left in the hand")
	check(_player.drop_slot(6) == null and _player.drop_slot(99) == null, "nothing to drop")


func test_throw_speed_direction_and_impact() -> void:
	if not await _ready_player():
		return
	var cfg := ContentDB.tuning("handling")
	_player.hold_stack(ItemStack.of(_stone, 1), -1)
	var w := _player.throw_held(float(cfg.throw_full_s))
	check(w != null, "thrown")
	check_near(w.linear_velocity.length(), 14.0, 0.5, "1 kg at full hold")
	var up := rad_to_deg(asin(w.linear_velocity.normalized().y))
	check_near(up, float(cfg.throw_up_deg), 0.5, "raised by the throw angle")
	var target := Target.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 0.3)
	shape.shape = box
	target.add_child(shape)
	_root.add_child(target)
	target.global_position = w.global_position + w.linear_velocity.normalized() * 1.0
	w.impacted.connect(
		func(e: float, d: float, s: int, t: Node) -> void: _hits.append([e, d, s, t])
	)
	for i in 30:
		await tree.physics_frame
		if not _hits.is_empty():
			break
	if not check(_hits.size() == 1, "one impact reported"):
		return
	var e: float = _hits[0][0]
	check(e > 0.5 * 1.0 * 12.0 * 12.0 and e <= 0.5 * 1.0 * 14.5 * 14.5, "½mv² near 98 J: %.1f" % e)
	check_near(_hits[0][1], HandlingRules.impact_damage(e, cfg), 1e-4, "damage")
	check_eq(_hits[0][2], HandlingRules.impact_sound(e, cfg), "sound class")
	check(_hits[0][3] == target and target.damage == _hits[0][1], "target took the damage")
