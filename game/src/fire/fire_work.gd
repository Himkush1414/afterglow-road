class_name FireWork
extends RefCounted
## What a fire makes of what is put into it (15 §4.3, §4.4): a furnace turns
## ore into bars, a kiln stone into lime and wood into charcoal. Input slots
## with a stack each and one output. While the fire is hot enough the recipe
## the inputs allow (the one with most inputs first) takes them, runs for its
## game minutes and adds to the output; a colder fire holds it where it is.
## Numbers: "work" of the fire type.

## Heat level the work needs, and whether it needs fuel of the hot class.
var min_heat := 0
var hot_fuel := false
## Per slot an ItemStack or null.
var inputs: Array = []
var output: ItemStack = null
## The recipe under way (its inputs are used up already), and for how long.
var running: RecipeDef = null
var gmin := 0.0

var _recipes: Array[RecipeDef] = []
var _item_of: Callable
## Fuel minutes below which the fire is no longer hot enough.
var _low_gmin := 0.0


## `cfg`: {slots, min_heat, hot_fuel} of the fire type `station`; the recipes
## of that station in game minutes; `heat_by_fuel` as in the "fire" tuning.
func setup(
	cfg: Dictionary, station: StringName, recipes: Array, item_of: Callable, heat_by_fuel: Array
) -> void:
	min_heat = int(cfg.min_heat)
	hot_fuel = bool(cfg.hot_fuel)
	_item_of = item_of
	inputs.clear()
	inputs.resize(int(cfg.slots))
	_recipes.clear()
	for r: RecipeDef in recipes:
		if r.station == station and r.time_unit == &"gmin":
			_recipes.append(r)
	_recipes.sort_custom(
		func(a: RecipeDef, b: RecipeDef) -> bool: return a.inputs.size() > b.inputs.size()
	)
	_low_gmin = 0.0
	for step: Array in heat_by_fuel:
		if int(step[1]) < min_heat:
			_low_gmin = maxf(_low_gmin, float(step[0]))


## Whether `f` is hot enough to work now.
func is_hot(f: FireSource) -> bool:
	if f.state != FireSource.State.BURNING or f.heat_level() < min_heat:
		return false
	return not hot_fuel or f.fuel.any(func(p: Array) -> bool: return p[2] == FireSource.HOT)


## Whether any recipe uses `item`.
func takes(item: StringName) -> bool:
	return _recipes.any(func(r: RecipeDef) -> bool: return _uses(r, item))


## Whether a piece of `item` belongs with the inputs of `f` now: what also
## burns goes on the fire until that lasts for one recipe, and always while
## something else lies in the chamber.
func wants(def: ItemDef, f: FireSource) -> bool:
	if not takes(def.id):
		return false
	if not f.classes.has(String(def.fuel_class)):
		return true
	for s: ItemStack in inputs:
		if s != null and s.def.id != def.id:
			return false
	var need := INF
	for r in _recipes:
		if _uses(r, def.id):
			need = minf(need, r.time)
	return f.fuel_gmin() >= need + _low_gmin


static func _uses(r: RecipeDef, item: StringName) -> bool:
	for options: Array in r.inputs:
		for o: Dictionary in options:
			if StringName(str(o.item)) == item:
				return true
	return false


## Puts as much of `stack` in as there is room for (stack.n falls; the caller
## drops a stack left at 0). An item has one slot. How many went in.
func put(stack: ItemStack) -> int:
	if not takes(stack.def.id):
		return 0
	var free := -1
	for i in inputs.size():
		var s: ItemStack = inputs[i]
		if s == null:
			free = i if free < 0 else free
		elif s.def.id == stack.def.id:
			var n := mini(stack.n, s.def.stack - s.n)
			s.n += n
			stack.n -= n
			return n
	if free < 0:
		return 0
	var all := stack.duplicate_stack()
	inputs[free] = all
	stack.n = 0
	return all.n


## Takes what lies in input slot `i` out; null when it is empty.
func take_input(i: int) -> ItemStack:
	var s: ItemStack = inputs[i] if i >= 0 and i < inputs.size() else null
	if s != null:
		inputs[i] = null
	return s


func take_output() -> ItemStack:
	var s := output
	output = null
	return s


func is_clear() -> bool:
	return (
		output == null
		and running == null
		and inputs.all(func(s: Variant) -> bool: return s == null)
	)


## Whether everything is there for another piece but the output has no room.
func is_blocked() -> bool:
	return running == null and _next(false) != null and _next(true) == null


## Works for `hot_gmin` game minutes, ending at game minute `now`.
func run(hot_gmin: float, now: float) -> void:
	var left := hot_gmin
	while left > 0.0:
		if running == null and not _start():
			return
		var need := running.time - gmin
		if left < need - 1e-6:
			gmin += left
			return
		left -= need
		_finish(now - maxf(left, 0.0))
		_start()


## The recipe the inputs are enough for (`fits`: and the output has room).
func _next(fits: bool) -> RecipeDef:
	for r in _recipes:
		if _slots_for(r).size() == r.inputs.size() and (not fits or _has_room(r)):
			return r
	return null


## Per input of `r` [slot, count], as far as they are there.
func _slots_for(r: RecipeDef) -> Array:
	var out := []
	for options: Array in r.inputs:
		for o: Dictionary in options:
			var i := inputs.find_custom(
				func(s: ItemStack) -> bool:
					return s != null and s.def.id == StringName(str(o.item)) and s.n >= int(o.qty)
			)
			if i >= 0:
				out.append([i, int(o.qty)])
				break
	return out


func _has_room(r: RecipeDef) -> bool:
	if output == null:
		return true
	return output.def.id == r.output and output.n + r.qty <= output.def.stack


func _start() -> bool:
	running = _next(true)
	gmin = 0.0
	if running == null:
		return false
	for use: Array in _slots_for(running):
		var s: ItemStack = inputs[use[0]]
		s.n -= int(use[1])
		if s.n <= 0:
			inputs[use[0]] = null
	return true


func _finish(now: float) -> void:
	var def := _item_of.call(running.output) as ItemDef
	if def != null:
		if output == null:
			output = ItemStack.of(def, running.qty, now)
		else:
			output.n += running.qty
	running = null
	gmin = 0.0


## {"in": [stack or null], "out": stack or null, "recipe": id, "gmin"}.
func to_save() -> Dictionary:
	return {
		"in": inputs.map(func(s: Variant) -> Variant: return s.to_save() if s != null else null),
		"out": output.to_save() if output != null else null,
		"recipe": String(running.id) if running != null else "",
		"gmin": gmin,
	}


## Restores to_save(); things no longer in the content are left out.
func load_save(d: Dictionary) -> void:
	var saved: Array = d.get("in", [])
	for i in inputs.size():
		var e: Variant = saved[i] if i < saved.size() else null
		inputs[i] = ItemStack.from_save(e, _item_of) if e is Dictionary else null
	var out: Variant = d.get("out")
	output = ItemStack.from_save(out, _item_of) if out is Dictionary else null
	running = null
	for r in _recipes:
		if String(r.id) == str(d.get("recipe", "")):
			running = r
	gmin = float(d.get("gmin", 0.0)) if running != null else 0.0
