class_name FireCooking
extends RefCounted
## The grill of one fire (09 §3.5 "Cooking"): slots that each hold one piece
## of food. A piece cooks by the hot game minutes it is given (the owner
## counts only minutes at cooking heat); at its recipe's time it becomes the
## recipe's output, fresh from then, and char_gmin later the fire's
## charcoal_item. Grill recipes: the recipes of cook_station in game minutes
## with one input of one piece. The pot slots take only pot_item; a pot
## holding dirty water boils clean after the boil_recipe's time in hot game
## minutes (09 §3.5 "Boiling"); taking it off loses the progress. Numbers:
## the "fire" tuning group.

const KEYS: Array[String] = [
	"cook_station", "char_gmin", "charcoal_item", "pot_item", "boil_recipe"
]

## Per slot: {"stack": ItemStack, "recipe": RecipeDef, "gmin": hot minutes
## since the piece went on}, or an empty Dictionary.
var grill: Array[Dictionary] = []
## Per slot: {"stack": the pot, "gmin": hot minutes boiling}, or empty.
var pots: Array[Dictionary] = []
var errors: PackedStringArray = []

var _cfg := {}
var _item_of: Callable
## Input item id → grill recipe.
var _recipes := {}
## Recipe id → grill recipe.
var _by_id := {}
## The boil recipe's time; 0: no such recipe, nothing boils.
var _boil_gmin := 0.0


## Uses the "fire" tuning group, `slots` grill slots, the recipes (Array of
## RecipeDef), `item_of` (item id → ItemDef) and `pot_slots` pot slots;
## false with `errors`.
func setup(cfg: Dictionary, slots: int, recipes: Array, item_of: Callable, pot_slots := 0) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("fire cooking: missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	_item_of = item_of
	_recipes.clear()
	_boil_gmin = 0.0
	_by_id.clear()
	for r: RecipeDef in recipes:
		if r.id == StringName(str(cfg.boil_recipe)):
			_boil_gmin = r.time
		elif is_grill_recipe(r, StringName(str(cfg.cook_station))):
			_recipes[StringName(str(r.inputs[0][0].item))] = r
			_by_id[r.id] = r
	grill.clear()
	for i in slots:
		grill.append({})
	pots.clear()
	for i in pot_slots:
		pots.append({})
	return true


## True for a recipe of `station` in game minutes with one input of one piece.
static func is_grill_recipe(r: RecipeDef, station: StringName) -> bool:
	if r.station != station or r.time_unit != &"gmin" or r.inputs.size() != 1:
		return false
	var options: Array = r.inputs[0]
	return options.size() == 1 and int(options[0].qty) == 1


## The grill recipe that takes `item_id`, or null.
func recipe_for(item_id: StringName) -> RecipeDef:
	return _recipes.get(item_id)


## Puts one piece of `stack` on the empty slot `slot` (stack.n falls by 1;
## the caller drops a stack left at 0); false, nothing taken, when the slot
## is taken or out of range or no grill recipe takes the item.
func put(slot: int, stack: ItemStack) -> bool:
	if slot < 0 or slot >= grill.size() or not grill[slot].is_empty() or stack.n < 1:
		return false
	var r := recipe_for(stack.def.id)
	if r == null:
		return false
	var piece := stack.duplicate_stack()
	piece.n = 1
	stack.n -= 1
	grill[slot] = {"stack": piece, "recipe": r, "gmin": 0.0}
	return true


## Takes what lies on `slot` off the grill; null when empty.
func take(slot: int) -> ItemStack:
	if slot < 0 or slot >= grill.size() or grill[slot].is_empty():
		return null
	var s: ItemStack = grill[slot].stack
	grill[slot] = {}
	return s


## True for the item that goes on the pot slots.
func is_pot(item_id: StringName) -> bool:
	return item_id == StringName(str(_cfg.pot_item))


## Puts `stack`'s pot on the empty pot slot `slot` (stack.n falls by 1, as
## in put); false, nothing taken, when the slot is taken or out of range or
## the item is not pot_item.
func put_pot(slot: int, stack: ItemStack) -> bool:
	if slot < 0 or slot >= pots.size() or not pots[slot].is_empty() or stack.n < 1:
		return false
	if not is_pot(stack.def.id):
		return false
	var pot := stack.duplicate_stack()
	pot.n = 1
	stack.n -= 1
	pots[slot] = {"stack": pot, "gmin": 0.0}
	return true


## Takes the pot off `slot`; null when empty.
func take_pot(slot: int) -> ItemStack:
	if slot < 0 or slot >= pots.size() or pots[slot].is_empty():
		return null
	var s: ItemStack = pots[slot].stack
	pots[slot] = {}
	return s


## Gives every piece and pot `gmin` hot game minutes, ending at game
## minute `now`.
func cook(gmin: float, now: float) -> void:
	if gmin <= 0.0:
		return
	for pot in pots:
		var water: ItemStack = pot.get("stack")
		if water == null or water.liters <= 0.0 or water.clean or _boil_gmin <= 0.0:
			continue
		pot.gmin = float(pot.gmin) + gmin
		if pot.gmin >= _boil_gmin:
			water.clean = true
	for slot in grill:
		if slot.is_empty():
			continue
		var r: RecipeDef = slot.recipe
		var before: float = slot.gmin
		slot.gmin = before + gmin
		var char_at := r.time + float(_cfg.char_gmin)
		if before < char_at and slot.gmin >= char_at:
			var coal := _item_of.call(StringName(str(_cfg.charcoal_item))) as ItemDef
			if coal != null:
				slot.stack = ItemStack.of(coal, 1, now - (slot.gmin - char_at))
		elif before < r.time and slot.gmin >= r.time:
			var out := _item_of.call(r.output) as ItemDef
			if out != null:
				slot.stack = ItemStack.of(out, r.qty, now - (slot.gmin - r.time))


## Whether nothing lies on the grill and no pot stands on the fire.
func is_clear() -> bool:
	return (grill + pots).all(func(s: Dictionary) -> bool: return s.is_empty())


## {"grill": [per slot: null or {"stack", "recipe", "gmin"}], "pots": [per
## slot: null or {"stack", "gmin"}]}, the stacks in ItemStack save form.
func to_save() -> Dictionary:
	var grill_out: Array = []
	for slot in grill:
		if slot.is_empty():
			grill_out.append(null)
		else:
			(
				grill_out
				. append(
					{
						"stack": (slot.stack as ItemStack).to_save(),
						"recipe": String((slot.recipe as RecipeDef).id),
						"gmin": float(slot.gmin),
					}
				)
			)
	var pots_out: Array = []
	for pot in pots:
		if pot.is_empty():
			pots_out.append(null)
		else:
			pots_out.append({"stack": (pot.stack as ItemStack).to_save(), "gmin": float(pot.gmin)})
	return {"grill": grill_out, "pots": pots_out}


## Restores `d` from to_save() into the slots set up (extra saved slots are
## dropped); a slot whose item or recipe is unknown loads empty.
func load_save(d: Dictionary) -> void:
	var grill_in: Array = d.get("grill", [])
	for i in grill.size():
		grill[i] = {}
		var e: Variant = grill_in[i] if i < grill_in.size() else null
		if not e is Dictionary:
			continue
		var r: RecipeDef = _by_id.get(StringName(str(e.get("recipe", ""))))
		var s := ItemStack.from_save(e.get("stack", {}), _item_of)
		if r != null and s != null:
			grill[i] = {"stack": s, "recipe": r, "gmin": float(e.get("gmin", 0.0))}
	var pots_in: Array = d.get("pots", [])
	for i in pots.size():
		pots[i] = {}
		var e: Variant = pots_in[i] if i < pots_in.size() else null
		if not e is Dictionary:
			continue
		var s := ItemStack.from_save(e.get("stack", {}), _item_of)
		if s != null and is_pot(s.def.id):
			pots[i] = {"stack": s, "gmin": float(e.get("gmin", 0.0))}
