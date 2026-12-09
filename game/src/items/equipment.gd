class_name Equipment
extends RefCounted
## The worn items (12 §5, 11 §4, Q-161): one stack per slot of SLOTS.
## Clothing and bags fit the slot their effect names; nothing else is
## worn. Saved as slot -> ItemStackSave or null (04 §3.2 equipment).

signal changed

const SLOTS: Array[StringName] = [&"head", &"torso", &"outer", &"hands", &"legs", &"feet", &"back"]
const WEARABLE: Array[StringName] = [&"clothing", &"bag"]

## Slot -> ItemStack or null.
var worn := {}


func _init() -> void:
	for slot in SLOTS:
		worn[slot] = null


## The slot `item` is worn in, or "" when it is not worn.
static func slot_of(item: ItemDef) -> StringName:
	var slot := StringName(str(item.effect.get("slot", "")))
	return slot if item.category in WEARABLE and slot in SLOTS else &""


## Sum of the worn items' warmth_c (13 §4.1 clothing).
func warmth_c() -> float:
	var sum := 0.0
	for slot in SLOTS:
		var s: ItemStack = worn[slot]
		if s != null:
			sum += float(s.def.effect.get("warmth_c", 0.0))
	return sum


## The outer garment's wet_gain_mult, 1 without one (13 §4.3 rain).
func wet_gain_mult() -> float:
	var s: ItemStack = worn[&"outer"]
	return 1.0 if s == null else float(s.def.effect.get("wet_gain_mult", 1.0))


## Whether something is worn on the feet (13 §4.3 wading in boots, Q-170).
func feet_covered() -> bool:
	return worn[&"feet"] != null


## Wears `stack` in its slot; returns the stack it replaced (or null).
## Does nothing and returns `stack` itself when the item is not worn.
func equip(stack: ItemStack) -> ItemStack:
	var slot := slot_of(stack.def)
	if slot == &"":
		return stack
	var old: ItemStack = worn[slot]
	worn[slot] = stack
	changed.emit()
	return old


## Takes off what is worn in `slot`; null when nothing is.
func unequip(slot: StringName) -> ItemStack:
	var s: ItemStack = worn.get(slot)
	if s != null:
		worn[slot] = null
		changed.emit()
	return s


func weight_kg() -> float:
	var kg := 0.0
	for slot in SLOTS:
		if worn[slot] != null:
			kg += (worn[slot] as ItemStack).weight_kg()
	return kg


func to_save() -> Dictionary:
	var out := {}
	for slot in SLOTS:
		out[String(slot)] = (worn[slot] as ItemStack).to_save() if worn[slot] != null else null
	return out


## Restores from `data` with `lookup` (StringName -> ItemDef); unknown items
## and items that do not fit their saved slot are dropped.
func load_save(data: Dictionary, lookup: Callable) -> void:
	for slot in SLOTS:
		var d: Variant = data.get(String(slot))
		var s := ItemStack.from_save(d, lookup) if d is Dictionary else null
		worn[slot] = s if s != null and slot_of(s.def) == slot else null
	changed.emit()
