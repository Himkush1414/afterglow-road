class_name ItemContainer
extends RefCounted
## A container in the world (07 §2.5 rule 4, Q-163): `capacity` slots and an
## optional loot table. The first open rolls the loot with
## Rng.for_save_key(sid); afterwards the contents persist and it is plain
## storage. Loot that does not fit is not created; a found garment gets a
## colour variant 0..VARIANTS-1 from the same stream (11 §4).

## Colour variants of a found garment.
const VARIANTS := 3

var sid := 0
var table := &""
var opened := false
## The slots (an Inventory without belt or weight limit).
var items := Inventory.new()


func setup(id: int, capacity: int, table_id: StringName = &"") -> void:
	sid = id
	table = table_id
	items.setup({"base_slots": capacity, "belt_slots": 0, "base_kg": 0.0})


## Opens the container; the first time it rolls its loot. `item_of`:
## StringName -> ItemDef; `table_of`: StringName -> LootTable or null.
func open(item_of: Callable, table_of: Callable) -> void:
	if opened:
		return
	opened = true
	var t: LootTable = table_of.call(table) if table != &"" else null
	if t == null:
		return
	var rng := Rng.for_save_key(sid)
	for pick in t.roll(rng):
		var d: ItemDef = item_of.call(pick.item)
		if d == null:
			continue
		var s := ItemStack.of(
			d, mini(int(pick.n), maxi(1, d.stack)) if ItemStack.stackable(d) else 1
		)
		if d.category == &"clothing":
			s.variant = rng.randi_range(0, VARIANTS - 1)
		items.take(s, true)  # what does not fit is left out


## The contents in the save format (04 §3.3 containers), once opened.
func to_save() -> Array:
	return items.to_save()


## Restores opened contents; it never rolls again.
func load_save(data: Array, item_of: Callable) -> void:
	items.load_save(data, item_of)
	opened = true
