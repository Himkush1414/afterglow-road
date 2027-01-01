class_name FireActions
extends RefCounted
## Quick actions on a fire (09 §5) by what the hand holds. A tap of
## Interact does the first that fits:
## - what the fire works on (ore in a furnace): put it in;
## - empty hands: take what the fire made, a cooked piece or charcoal off the grill, then a
##   boiled pot, then the fire's charcoal;
## - a fuel piece the fire takes: add it;
## - grill food: put it on a free grill slot once the fire is hot enough;
## - the pot item: put it on a free pot slot, else douse with it;
## - another water container: douse a lit fire.
## Holding Interact with an igniter makes one lighting attempt (light()).
## Results: {"key": text key to show ("" = done quietly), "done": bool,
## "give": ItemStack for the hands or null}. Used pieces leave `held`.


## The tap of Interact on `f` with `held` (null: empty hands) at game minute
## `now`; `item_of` (id → ItemDef) makes charcoal stacks.
static func tap(f: FireSource, held: ItemStack, now: float, item_of: Callable) -> Dictionary:
	if held == null:
		return _take(f, now, item_of)
	var cooking := f.cooking
	if f.work != null and f.work.wants(held.def, f) and f.work.put(held) > 0:
		return _result("", true)
	if held.def.fuel_gmin > 0.0 and held.def.fuel_class != &"":
		var key := f.add(held.def)
		if key == FireSource.OK:
			held.n -= 1
			return _result("", true)
		if key != FireSource.NOT_FUEL:
			return _result(key, false)
	if cooking != null and cooking.recipe_for(held.def.id) != null:
		if f.heat_level() < f.cook_min_heat:
			return _result("fire.needs_heat", false)
		for i in cooking.grill.size():
			if cooking.put(i, held):
				return _result("", true)
		return _result("fire.full", false)
	if cooking != null and cooking.is_pot(held.def.id):
		for i in cooking.pots.size():
			if cooking.put_pot(i, held):
				return _result("", true)
	if ItemStack.holds_water(held.def) and f.douse(held, now):
		return _result("", true)
	return _result("", false)


## Text key of what a tap would do now, or "" when it would do nothing.
static func tap_prompt(f: FireSource, held: ItemStack) -> String:
	var cooking := f.cooking
	if held == null:
		if f.work != null and f.work.output != null:
			return "prompt.take_food"
		if cooking != null:
			for slot in cooking.grill:
				if not slot.is_empty() and _is_done(cooking, slot):
					return "prompt.take_food"
			for pot in cooking.pots:
				if not pot.is_empty() and (pot.stack as ItemStack).clean:
					return "prompt.take_pot"
		return "prompt.take_charcoal" if f.charcoal > 0 else ""
	if f.work != null and f.work.wants(held.def, f):
		return "prompt.put_in"
	if held.def.fuel_gmin > 0.0 and f.classes.has(String(held.def.fuel_class)):
		var tinder := held.def.fuel_class == FireSource.TINDER
		return "prompt.add_tinder" if tinder else "prompt.add_fuel"
	if cooking != null and cooking.recipe_for(held.def.id) != null:
		return "prompt.cook"
	if cooking != null and cooking.is_pot(held.def.id):
		if cooking.pots.any(func(p: Dictionary) -> bool: return p.is_empty()):
			return "prompt.set_pot"
	if f.is_lit() and ItemStack.holds_water(held.def) and held.liters >= f.douse_liters:
		return "prompt.douse"
	return ""


## Whether the piece on grill slot `slot` is cooked (nothing more to make).
static func _is_done(cooking: FireCooking, slot: Dictionary) -> bool:
	return cooking.recipe_for((slot.stack as ItemStack).def.id) == null


## One lighting attempt on `f` with the igniter `held`, wind `w_eff`, rain
## `rain_load` on the lay, at game minute `now`; `uid` seeds the roll. The
## igniter pays its cost (a used-up igniter leaves `held`: n = 0). With `sure`
## it costs nothing and works. Key:
## fire.caught, fire.failed, fire.needs_tinder, or "" when nothing lit.
static func light(
	f: FireSource,
	ignition: Ignition,
	held: ItemStack,
	w_eff: float,
	rain_load: float,
	now: float,
	uid: int,
	sure := false
) -> Dictionary:
	var igniter := ignition.igniter_of(held, now)
	if igniter == "" or f.state != FireSource.State.LAID:
		return _result("", false)
	var bare := ignition.bare(igniter)
	var tinder := str(f.tinder[0]) if not f.tinder.is_empty() else ""
	if tinder == "" and not (bare and not f.kindling.is_empty()):
		return _result("fire.needs_tinder", false)
	var pct := ignition.chance(igniter, w_eff, f.wetness, rain_load, tinder)
	if not sure and ignition.pay(held, now):
		held.n = 0
	var key := f.try_light(100.0 if sure else pct, ignition.tinder_loss(), now, uid, bare)
	return _result(key, key == "fire.caught")


static func _take(f: FireSource, now: float, item_of: Callable) -> Dictionary:
	if f.work != null and f.work.output != null:
		return _result("", true, f.work.take_output())
	var cooking := f.cooking
	if cooking != null:
		for i in cooking.grill.size():
			var slot: Dictionary = cooking.grill[i]
			if not slot.is_empty() and _is_done(cooking, slot):
				return _result("", true, cooking.take(i))
		for i in cooking.pots.size():
			var pot: Dictionary = cooking.pots[i]
			if not pot.is_empty() and (pot.stack as ItemStack).clean:
				return _result("", true, cooking.take_pot(i))
	var coal := item_of.call(f.charcoal_item) as ItemDef
	if coal != null and f.charcoal > 0:
		return _result("", true, ItemStack.of(coal, f.take_charcoal(), now))
	return _result("", false)


static func _result(key: String, done: bool, give: ItemStack = null) -> Dictionary:
	return {"key": key, "done": done, "give": give}
