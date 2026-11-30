extends TestCase
## Player equipment (12 §5, Q-161): wearing from a slot swaps the old item
## into it, taking off goes to the bag or drops at the feet, the load
## counts what is worn.

const EQ := preload("res://src/tests/test_equipment.gd")

var _root: Node3D
var _player: Player
var _hat := EQ._worn("hat", "clothing", "head", 0.5)
var _cap := EQ._worn("cap", "clothing", "head", 0.25)
var _stone := EQ._worn("stone", "resource", "", 1.0)


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)


func after_each() -> void:
	_root.free()


func _ready_player() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		return false  # content without body scenes (the sample)
	_player = Player.new()
	_player.reads_input = false
	_root.add_child(_player)
	if not check(_player.setup(Appearance.default_of(cust), cust), ", ".join(_player.errors)):
		return false
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	_player.cam.reads_input = false
	for i in 3:
		await tree.process_frame
	return true


func test_wear_swaps_and_counts_in_the_load() -> void:
	if not await _ready_player():
		return
	_player.inventory.slots[6] = ItemStack.of(_hat)
	_player.inventory.slots[7] = ItemStack.of(_cap)
	_player.inventory.slots[2] = ItemStack.of(_stone)
	check(not _player.equip_slot(2), "a stone is not worn")
	check(_player.equip_slot(6), "hat worn")
	check(
		_player.equipment.worn[&"head"].def == _hat and _player.inventory.slots[6] == null, "moved"
	)
	check(_player.equip_slot(7), "cap worn")
	check(_player.inventory.slots[7].def == _hat, "the hat swapped into the cap's slot")
	var kg := 1.0 + 0.5 + 0.25
	check_near(_player.load_ratio(), kg / _player.inventory.capacity_kg, 1e-6, "worn items count")
	check_near(_player.motor.load_ratio, _player.load_ratio(), 1e-6, "the motor follows")


func test_take_off_to_the_bag_or_the_feet() -> void:
	if not await _ready_player():
		return
	_player.equipment.equip(ItemStack.of(_hat))
	check(_player.unequip(&"head") == null, "into the bag")
	check(_player.inventory.count_of(&"hat") == 1 and _player.equipment.worn[&"head"] == null)
	_player.equipment.equip(ItemStack.of(_hat))
	for i in _player.inventory.slots.size():
		_player.inventory.slots[i] = ItemStack.of(_stone)
	var w := _player.unequip(&"head")
	check(w != null and w.is_inside_tree() and w.stack.def == _hat, "no room: dropped")
	check(w != null and w.by_player, "as a player drop")
	check(_player.unequip(&"feet") == null, "nothing worn there")
