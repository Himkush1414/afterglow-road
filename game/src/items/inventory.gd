class_name Inventory
extends RefCounted
## The player's item slots (12 §3, §5): the first `belt_slots` slots are the
## belt. Taking fills existing stacks first, then a tool goes to the first
## free belt slot and anything else to the first free non-belt slot, then
## any free slot; a remainder goes to empty hands, otherwise nothing is
## stored (Q-149). Load ratio = weight of all stacks (water included) over
## the capacity. Numbers: the "inventory" tuning group.

signal changed

enum Take { STORED, PARTLY, NO_ROOM }

const KEYS: Array[String] = ["base_slots", "belt_slots", "base_kg"]
## Category order of the sort (12 §5).
const SORT_ORDER: Array[StringName] = [
	&"tool",
	&"placeable",
	&"container",
	&"food",
	&"consumable",
	&"clothing",
	&"bag",
	&"build_material",
	&"resource",
]

var errors: PackedStringArray = []
## ItemStack or null per slot.
var slots: Array = []
var belt_slots := 0
var capacity_kg := 0.0
## Size and capacity without a bag.
var base_slots := 0
var base_kg := 0.0


## Reads `cfg` (the "inventory" tuning group); false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("inventory: missing %s" % key)
	if not errors.is_empty():
		return false
	slots.clear()
	base_slots = int(cfg.base_slots)
	base_kg = float(cfg.base_kg)
	slots.resize(base_slots)
	belt_slots = int(cfg.belt_slots)
	capacity_kg = base_kg
	return true


## Size base + `extra_slots`, capacity base + `extra_kg` (a worn bag, 12 §5).
## When it shrinks, stacks past the new size move into free slots below it
## (tools to the belt first); the rest is returned for the owner to drop.
func resize(extra_slots: int, extra_kg: float) -> Array[ItemStack]:
	capacity_kg = base_kg + extra_kg
	var size := base_slots + extra_slots
	var cut := slots.slice(size) if size < slots.size() else []
	slots.resize(size)
	var overflow: Array[ItemStack] = []
	for s: Variant in cut:
		if s == null:
			continue
		var i := _free_slot((s as ItemStack).def.tool != null)
		if i >= 0:
			slots[i] = s
		else:
			overflow.append(s)
	changed.emit()
	return overflow


## Takes `stack` (12 §3): returns STORED (all of it is in the slots),
## PARTLY (only with `part`: what fits is stored) or NO_ROOM (nothing
## stored). `stack` keeps whatever was not stored.
func take(stack: ItemStack, part := false) -> Take:
	var room := space_for(stack)
	if room == 0 or (room < stack.n and not part):
		return Take.NO_ROOM
	_store(stack)
	changed.emit()
	return Take.STORED if stack.n == 0 else Take.PARTLY


## How many units of `stack` the slots could take now.
func space_for(stack: ItemStack) -> int:
	var room := 0
	for s: Variant in slots:
		if s == null:
			room += maxi(1, stack.def.stack) if ItemStack.stackable(stack.def) else 1
		else:
			room += (s as ItemStack).room_for(stack)
	return room


func _store(stack: ItemStack) -> void:
	for s: Variant in slots:
		if stack.n == 0:
			return
		if s != null:
			(s as ItemStack).merge(stack)
	while stack.n > 0:
		var i := _free_slot(stack.def.tool != null)
		if i < 0:
			return
		var count := mini(stack.n, maxi(1, stack.def.stack))
		var part := stack.duplicate_stack()
		part.n = count
		stack.n -= count
		slots[i] = part


## First free slot by the rule: tools on the belt first, others off it.
func _free_slot(tool: bool) -> int:
	var belt := range(belt_slots)
	var rest := range(belt_slots, slots.size())
	for i: int in belt + rest if tool else rest + belt:
		if slots[i] == null:
			return i
	return -1


## Takes `count` units (all when -1) out of slot `i`; null when empty.
func remove(i: int, count := -1) -> ItemStack:
	var s: ItemStack = slots[i]
	if s == null:
		return null
	if count < 0 or count >= s.n:
		slots[i] = null
		changed.emit()
		return s
	var part := s.split(count)
	changed.emit()
	return part


## Takes `count` units of item `id` out of the slots, from the bag before the
## belt and small stacks first; returns how many it took.
func take_out(id: StringName, count: int) -> int:
	var from: Array[int] = []
	for i in slots.size():
		if slots[i] != null and (slots[i] as ItemStack).def.id == id:
			from.append(i)
	from.sort_custom(
		func(a: int, b: int) -> bool:
			if (a < belt_slots) != (b < belt_slots):
				return a >= belt_slots
			return (slots[a] as ItemStack).n < (slots[b] as ItemStack).n
	)
	var left := count
	for i in from:
		if left <= 0:
			break
		var s: ItemStack = slots[i]
		var part := mini(left, s.n)
		left -= part
		if part == s.n:
			slots[i] = null
		else:
			s.split(part)
	if left < count:
		changed.emit()
	return count - left


## Whether a slot is free (where a split part would go).
func has_free_slot() -> bool:
	return _free_slot(false) >= 0


## Moves `count` units of slot `i` into the first free slot (bag first,
## then the belt; Q-158). Returns that slot, or -1 when nothing moved (no
## free slot, or `count` not between 1 and n - 1).
func split_off(i: int, count: int) -> int:
	var s: ItemStack = slots[i]
	var to := _free_slot(false)
	if s == null or to < 0 or count < 1 or count >= s.n:
		return -1
	slots[to] = s.split(count)
	changed.emit()
	return to


## Moves slot `from` onto `to`: a water container holding water onto
## another one pours (WaterRules.pour); else merges what fits into the same
## item, else swaps the two slots.
func move(from: int, to: int) -> void:
	if from == to or slots[from] == null:
		return
	var a: ItemStack = slots[from]
	var b: ItemStack = slots[to]
	if b != null and a.liters > 0.0 and WaterRules.capacity(b) > 0.0:
		if WaterRules.pour(a, b) > 0.0:  # water onto a water container: pour (12 §6)
			changed.emit()
		return
	if b != null and b.room_for(a) > 0:
		b.merge(a)
		if a.n == 0:
			slots[from] = null
	else:
		slots[from] = b
		slots[to] = a
	changed.emit()


## Sorts the slots after the belt (12 §5, Q-155): by SORT_ORDER, then by
## `name_of.call(def)` (the shown name), keeping the previous order of
## equals; empty slots last. The belt is untouched; stacks are not merged.
func sort(name_of: Callable) -> void:
	var keyed: Array = []
	for i in range(belt_slots, slots.size()):
		var s: ItemStack = slots[i]
		if s != null:
			var cat := SORT_ORDER.find(s.def.category)
			keyed.append(
				[cat if cat >= 0 else SORT_ORDER.size(), String(name_of.call(s.def)), i, s]
			)
	keyed.sort_custom(_sorts_before)
	for k in range(belt_slots, slots.size()):
		var j := k - belt_slots
		slots[k] = keyed[j][3] if j < keyed.size() else null
	changed.emit()


## [category, name, slot] order (the slot keeps the sort stable).
static func _sorts_before(a: Array, b: Array) -> bool:
	for k in 3:
		if a[k] != b[k]:
			return a[k] < b[k]
	return false


## Moves what fits of slot `i` into `to` by its take rules (stacks first);
## the rest stays in slot `i` (Q-164). True when anything moved.
func give(i: int, to: Inventory) -> bool:
	var s: ItemStack = slots[i]
	if s == null:
		return false
	var before := s.n
	to.take(s, true)  # leaves the remainder in s
	if s.n == before:
		return false
	if s.n == 0:
		slots[i] = null
	changed.emit()
	return true


## Units of item `id` across all slots.
func count_of(id: StringName) -> int:
	var total := 0
	for s: Variant in slots:
		if s != null and (s as ItemStack).def.id == id:
			total += (s as ItemStack).n
	return total


func weight_kg() -> float:
	var kg := 0.0
	for s: Variant in slots:
		if s != null:
			kg += (s as ItemStack).weight_kg()
	return kg


## Load ratio r (12 §5, 10 §4.1).
func load_ratio() -> float:
	return weight_kg() / capacity_kg if capacity_kg > 0.0 else 0.0


## Slot array in the save format (04 §3.2 inventory).
func to_save() -> Array:
	return slots.map(
		func(s: Variant) -> Variant: return (s as ItemStack).to_save() if s != null else null
	)


## Restores the slots from `data` with `lookup` (StringName -> ItemDef);
## unknown items are dropped; extra saved slots beyond the size are ignored.
func load_save(data: Array, lookup: Callable) -> void:
	for i in slots.size():
		var d: Variant = data[i] if i < data.size() else null
		slots[i] = ItemStack.from_save(d, lookup) if d is Dictionary else null
	changed.emit()
