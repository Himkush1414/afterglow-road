class_name Crafting
extends RefCounted
## What the player can make (15 §2): the recipes known so far, what each one
## would use from the inventory, and making it. A recipe becomes known by the
## first of its unlock conditions: "start", "item:<id>" when that item is
## first in the inventory, "station:<id>" when that station is first used.
## A slot with options uses the player's choice when there is enough of it,
## else the first option there is enough of.

## A recipe became known while playing (not for the start recipes or a load).
signal learned(recipe: RecipeDef)

const START := "start"

var inventory: Inventory
## What else can pay for the pieces one sets up (null: only the inventory).
var site: SiteStock
## Known recipe id -> true while it has not been looked at yet.
var known := {}

## Everything is known, costs nothing and needs no tool or place (ExploreMode).
var free := false:
	set(value):
		free = value
		if free:
			for r in _recipes:
				known[r.id] = known.get(r.id, false)

var _recipes: Array[RecipeDef] = []
## Unlock conditions that happened.
var _met := {}
## Recipe id -> {input slot: chosen option}.
var _chosen := {}


## Uses `recipes` and the things in `inv`; knows the start recipes and what
## the inventory teaches.
func setup(recipes: Array[RecipeDef], inv: Inventory) -> void:
	_recipes = recipes
	if inventory != null and inventory.changed.is_connected(look_through):
		inventory.changed.disconnect(look_through)
	inventory = inv
	_meet(START, false)
	for s: ItemStack in _stacks():
		_meet("item:" + String(s.def.id), false)
	inventory.changed.connect(look_through)


## Learns from every item in the inventory.
func look_through() -> void:
	for s in _stacks():
		_meet("item:" + String(s.def.id), true)
	if site != null and site.carried() != &"":
		_meet("item:" + String(site.carried()), true)


## Learns from using the station `id`.
func used_station(id: StringName) -> void:
	_meet("station:" + String(id), true)


## Learns from `item`, which the player has made but cannot carry.
func has_made(item: StringName) -> void:
	_meet("item:" + String(item), true)


## Whether an unlock condition such as "item:<id>" has happened.
func has_met(event: String) -> bool:
	return _met.has(event)


func _meet(event: String, tell: bool) -> void:
	if _met.has(event):
		return
	_met[event] = true
	for r in _recipes:
		if event in r.unlock and not known.has(r.id):
			known[r.id] = tell
			if tell:
				learned.emit(r)


## Every recipe there is, known or not (read-only).
func all() -> Array[RecipeDef]:
	return _recipes


## The known recipes the hands make at `station`, in the order of the data
## (those in game minutes are the fire's own work).
func listed(station := &"hand") -> Array[RecipeDef]:
	return _recipes.filter(
		func(r: RecipeDef) -> bool:
			if free and station == &"hand":
				return r.station != RecipeDef.BUILDING
			return r.station == station and r.time_unit != &"gmin" and known.has(r.id)
	)


## Whether recipe `id` is new to the player; looking at it ends that.
func is_new(id: StringName) -> bool:
	return known.get(id, false)


func looked_at(id: StringName) -> void:
	if known.has(id):
		known[id] = false


## What making `r` would use: one option ({item, qty}) per input slot. A slot
## that cannot be filled shows its chosen or first option. The second value
## tells whether every slot is filled; items count once over all slots.
func plan(r: RecipeDef) -> Array:
	var out: Array[Dictionary] = []
	if _fill(r, 0, {}, out):
		return [out, true]
	# not everything is there: each slot by itself, for the list
	out.clear()
	var used := {}
	for i in r.inputs.size():
		var pick: Dictionary = r.inputs[i][_order(r, i)[0]]
		for k in _order(r, i):
			if _have(r, r.inputs[i][k], used):
				pick = r.inputs[i][k]
				used[pick.item] = int(used.get(pick.item, 0)) + int(pick.qty)
				break
		out.append(pick)
	return [out, false]


## Fills the slots from `i` on, going back when an earlier option leaves too
## little for a later slot.
func _fill(r: RecipeDef, i: int, used: Dictionary, out: Array[Dictionary]) -> bool:
	if i == r.inputs.size():
		return true
	for k in _order(r, i):
		var o: Dictionary = r.inputs[i][k]
		if not _have(r, o, used):
			continue
		var before := int(used.get(o.item, 0))
		used[o.item] = before + int(o.qty)
		out.append(o)
		if _fill(r, i + 1, used, out):
			return true
		out.pop_back()
		used[o.item] = before
	return false


func _have(r: RecipeDef, option: Dictionary, used: Dictionary) -> bool:
	var have := count_for(r, StringName(option.item)) - int(used.get(option.item, 0))
	return have >= int(option.qty)


## How many of `item` there are to make `r` from.
func count_for(r: RecipeDef, item: StringName) -> int:
	var n := inventory.count_of(item)
	return n + site.count_of(item) if site != null and r.piece != &"" else n


## The options of input slot `i`: the player's choice, then as in the data.
func _order(r: RecipeDef, i: int) -> Array[int]:
	var order: Array[int] = []
	order.assign(range((r.inputs[i] as Array).size()))
	var choice := int((_chosen.get(r.id, {}) as Dictionary).get(i, 0))
	order.erase(choice)
	order.push_front(choice)
	return order


## Makes slot `i` of `r` prefer the option after the one it would use now.
func cycle(r: RecipeDef, i: int) -> void:
	var options: Array = r.inputs[i]
	var now: Dictionary = (plan(r)[0] as Array)[i]
	var mine: Dictionary = _chosen.get_or_add(r.id, {})
	mine[i] = (options.find(now) + 1) % options.size()


## Whether a tool the recipe needs is in the inventory (true for none).
func has_tool(r: RecipeDef) -> bool:
	if free or r.tool_classes.is_empty():
		return true
	for s in _stacks():
		if s.def.tool != null and s.def.tool.tool_class in r.tool_classes:
			return true
	return false


func can_make(r: RecipeDef) -> bool:
	return known.has(r.id) and (free or has_tool(r) and plan(r)[1] == true)


## Uses up the inputs of `r` and puts what it makes into the inventory.
## Returns what found no room (for the caller to lay down); null when it
## cannot be made. `item_of` looks up an item id.
func make(r: RecipeDef, item_of: Callable, now_gmin := 0.0) -> Variant:
	if not can_make(r):
		return null
	for o: Dictionary in [] if free else plan(r)[0]:
		var got := inventory.take_out(StringName(o.item), int(o.qty))
		if got < int(o.qty) and site != null:
			site.take_out(StringName(o.item), int(o.qty) - got)
	var left: Array[ItemStack] = []
	var made: Array[Dictionary] = [{"item": r.output, "qty": r.qty}]
	for b: Dictionary in r.byproducts:
		made.append(b)
	for m in made:
		var def: ItemDef = item_of.call(StringName(m.item))
		if def == null:
			continue
		# tools and clothes do not stack: one at a time
		var n := int(m.qty)
		var each := n if ItemStack.stackable(def) else 1
		while n > 0:
			var s := ItemStack.of(def, mini(n, each), now_gmin)
			n -= each
			if inventory.take(s, true) != Inventory.Take.STORED:
				left.append(s)
	return left


## {"known": [ids], "new": [ids], "met": [conditions]}.
func to_save() -> Dictionary:
	var fresh: Array = known.keys().filter(func(id: StringName) -> bool: return known[id])
	return {
		"known": known.keys().map(func(id: StringName) -> String: return String(id)),
		"new": fresh.map(func(id: StringName) -> String: return String(id)),
		"met": _met.keys()
	}


## Takes a saved state on top of what is known; ids without a recipe are
## left out and returned.
func load_save(data: Dictionary) -> PackedStringArray:
	var gone := PackedStringArray()
	var ids := {}
	for r in _recipes:
		ids[String(r.id)] = true
	for id: Variant in data.get("known", []):
		if ids.has(str(id)):
			known[StringName(str(id))] = false
		else:
			gone.append(str(id))
	for id: Variant in data.get("new", []):
		if known.has(StringName(str(id))):
			known[StringName(str(id))] = true
	for event: Variant in data.get("met", []):
		_met[str(event)] = true
	return gone


func _stacks() -> Array[ItemStack]:
	var out: Array[ItemStack] = []
	for s: Variant in inventory.slots:
		if s != null:
			out.append(s)
	return out
