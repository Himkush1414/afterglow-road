extends TestCase
## The off-hand torch (12 §5, §7): taken from the belt (a lit one first,
## never the right hand's slot), only beside a 1h item or empty right hand,
## stowed by the toggle, by the right hand taking something else or the
## torch, and when its slot changes.

var _inv: Inventory
var _rules: TorchRules
var _off: OffhandTorch
var _brand := ItemDef.new()
var _knife := ItemDef.new()
var _axe := ItemDef.new()


func before_each() -> void:
	_inv = Inventory.new()
	check(_inv.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), ", ".join(_inv.errors))
	_rules = TorchRules.new()
	var cfg := {
		"item": "brand",
		"burn_gmin": 50.0,
		"out_gmin": 3.0,
		"rain_above": 0.4,
		"level": 2,
		"ground_reach_m": 0.5
	}
	check(_rules.setup(cfg), ", ".join(_rules.errors))
	_off = OffhandTorch.new(_inv, _rules)
	_brand.id = &"brand"
	_brand.hold = &"1h"
	_knife.id = &"knife"
	_knife.hold = &"1h"
	_axe.id = &"axe"
	_axe.hold = &"2h"


func test_takes_a_belt_torch_a_lit_one_first() -> void:
	check_eq(_off.toggle(null, -1, 0.0), "none", "no torch on the belt")
	_inv.slots[7] = ItemStack.of(_brand, 1)  # a pocket, not the belt
	check_eq(_off.toggle(null, -1, 0.0), "none", "only the belt counts")
	_inv.slots[1] = ItemStack.of(_brand, 1)
	var lit := ItemStack.of(_brand, 1)
	_rules.light(lit, 0.0)
	_inv.slots[4] = lit
	check_eq(_off.toggle(null, -1, 1.0), "", "taken")
	check(_off.slot == 4 and _off.held() == lit, "the lit one")
	check_eq(_off.toggle(null, -1, 1.0), "", "toggled again")
	check(_off.held() == null and _off.slot == -1, "stowed")
	check(_inv.slots[4] == lit, "it stays in its slot")
	var right := _inv.slots[4] as ItemStack
	check_eq(_off.toggle(right, 4, 1.0), "", "the right hand holds the lit one")
	check_eq(_off.slot, 1, "so the other torch")


func test_only_beside_a_one_handed_item_or_empty_hand() -> void:
	_inv.slots[0] = ItemStack.of(_brand, 1)
	check_eq(_off.toggle(ItemStack.of(_axe, 1), 2, 0.0), "msg.hands_full", "not beside 2h")
	check_eq(_off.toggle(ItemStack.of(_knife, 1), 2, 0.0), "", "beside a 1h item")
	_off.right_hand_changed(ItemStack.of(_knife, 1), 3)
	check_eq(_off.slot, 0, "another 1h item: kept")
	_off.right_hand_changed(null, -1)
	check_eq(_off.slot, 0, "an empty right hand: kept")
	_off.right_hand_changed(ItemStack.of(_axe, 1), 3)
	check_eq(_off.slot, -1, "a 2h item: stowed")
	_off.toggle(null, -1, 0.0)
	_off.right_hand_changed(_inv.slots[0], 0)
	check_eq(_off.slot, -1, "the right hand took the torch: stowed")


func test_empties_when_its_slot_changes() -> void:
	_inv.slots[2] = ItemStack.of(_brand, 1)
	_off.toggle(null, -1, 0.0)
	check(_off.held() != null, "held")
	_inv.remove(2)
	check(_off.held() == null and _off.slot == -1, "dropped from the bag: gone")
	_inv.slots[2] = ItemStack.of(_brand, 1)
	_off.toggle(null, -1, 0.0)
	_inv.slots[2] = ItemStack.of(_brand, 1)  # another stack in the same slot
	check(_off.held() == null, "a different stack: not held")


func test_a_saved_slot_is_taken_again() -> void:
	_inv.slots[3] = ItemStack.of(_brand, 1)
	_inv.slots[4] = ItemStack.of(_knife, 1)
	_inv.slots[7] = ItemStack.of(_brand, 1)
	check(not _off.hold_slot(4, null, -1), "no torch there")
	check(not _off.hold_slot(7, null, -1), "not a belt slot")
	check(not _off.hold_slot(3, null, 3), "the right hand holds it")
	check(not _off.hold_slot(3, ItemStack.of(_axe, 1), 1), "beside a 2h item")
	check(_off.hold_slot(3, ItemStack.of(_knife, 1), 4), "taken again")
	check(_off.slot == 3 and _off.held() == _inv.slots[3], "held")
