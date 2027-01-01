class_name OffhandTorch
extends RefCounted
## The torch in the off hand (12 §5, §7 OFFHAND_TORCH): a torch from a belt
## slot, held in the left hand while the right hand holds a `1h` item or
## nothing. The toggle takes the first torch on the belt (a lit one first)
## or stows the one held; it stays in its slot meanwhile. The off hand
## empties when that slot no longer holds it or the right hand takes
## something else.

## Inventory slot of the off-hand torch; -1 when the off hand is empty.
var slot := -1
var inventory: Inventory
var rules: TorchRules

var _stack: ItemStack


func _init(inv: Inventory = null, torch_rules: TorchRules = null) -> void:
	inventory = inv
	rules = torch_rules


## The torch held, or null (an empty off hand, or the slot changed).
func held() -> ItemStack:
	if slot < 0:
		return null
	if inventory == null or slot >= inventory.slots.size() or inventory.slots[slot] != _stack:
		stow()
		return null
	return _stack


## Whether the right hand, holding `right`, leaves the off hand free:
## nothing or a `1h` item.
static func right_hand_allows(right: ItemStack) -> bool:
	return right == null or right.def.hold == &"1h"


## Takes the first torch on the belt into the off hand at game minute
## `now` (a lit one first; never the right hand's slot), or stows the one
## held. "" when done, "msg.hands_full" when the right hand does not allow
## it, "none" without a torch on the belt.
func toggle(right: ItemStack, right_slot: int, now: float) -> String:
	if held() != null:
		stow()
		return ""
	if not right_hand_allows(right):
		return "msg.hands_full"
	var pick := -1
	for i in inventory.belt_slots:
		var s: ItemStack = inventory.slots[i]
		if i == right_slot or s == null or not rules.is_torch(s.def) or rules.struck(s.def) != "":
			continue
		if TorchRules.is_lit(s, now):
			pick = i
			break
		if pick < 0:
			pick = i
	if pick < 0:
		return "none"
	slot = pick
	_stack = inventory.slots[pick]
	return ""


## Takes the torch in belt slot `i` into the off hand again (a loaded
## save), beside the right hand holding `right` from `right_slot`; false
## when that slot holds no torch or the right hand does not allow it.
func hold_slot(i: int, right: ItemStack, right_slot: int) -> bool:
	if inventory == null or i < 0 or i >= inventory.belt_slots or i == right_slot:
		return false
	var s: ItemStack = inventory.slots[i]
	if s == null or not rules.is_torch(s.def) or not right_hand_allows(right):
		return false
	slot = i
	_stack = s
	return true


## Follows a change of the right hand to `right` from `right_slot`: the
## off hand empties when the right hand no longer allows it or took the
## torch itself.
func right_hand_changed(right: ItemStack, right_slot: int) -> void:
	if held() != null and (not right_hand_allows(right) or right_slot == slot):
		stow()


## Empties the off hand (the torch stays in its slot).
func stow() -> void:
	slot = -1
	_stack = null
