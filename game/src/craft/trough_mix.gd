class_name TroughMix
extends RefCounted
## What a mixing trough holds (15 §4.5): the materials of its recipe, water
## in litres, and units of the wet mix. The mix stays usable for `wet_gmin`
## game minutes from the first unit on; what is left then sets hard and has
## to be knocked out with `clear_hits` hits.
## EMPTY -> WET(units, expires) -> EMPTY | HARDENED -> EMPTY.

const KEYS: Array[String] = ["water", "most_units", "most_water_l", "wet_gmin", "clear_hits"]
## Why nothing can be mixed.
const HARD := "trough.hardened"
const FULL := "trough.full"
const MISSING := "trough.missing"
const DRY := "trough.needs_water"

## Item id -> pieces lying ready.
var stores := {}
var water_l := 0.0
var units := 0
var expires_gmin := 0.0
var hardened := false
## Hits taken since it set hard.
var hits := 0

var _cfg := {}
var _recipe: RecipeDef
## Item id -> pieces for one batch.
var _need := {}
var _need_l := 0.0


## `recipe`: what one batch takes and gives, its water in litres as an item
## of `cfg`.water. False when something is missing.
func setup(recipe: RecipeDef, cfg: Dictionary) -> bool:
	if recipe == null or not cfg.has_all(KEYS):
		return false
	_recipe = recipe
	_cfg = cfg
	_need.clear()
	_need_l = 0.0
	for options: Array in recipe.inputs:
		var first: Dictionary = options[0]
		if str(first.item) in (cfg.water as Array):
			_need_l = float(first.qty)
		else:
			_need[StringName(str(first.item))] = int(first.qty)
	return true


## The materials of a batch: item id -> pieces.
func needs() -> Dictionary:
	return _need


## The item id of what is mixed.
func output() -> StringName:
	return _recipe.output


## Seconds of work one batch takes.
func batch_s() -> float:
	return _recipe.time


## How full it is with the mix, 0..1.
func fill_share() -> float:
	return clampf(float(units) / float(_cfg.most_units), 0.0, 1.0)


func water_share() -> float:
	return clampf(water_l / float(_cfg.most_water_l), 0.0, 1.0)


## The share of its time the mix can still be used at `now`, 0..1.
func time_share(now: float) -> float:
	if ready(now) == 0:
		return 0.0
	return clampf((expires_gmin - now) / float(_cfg.wet_gmin), 0.0, 1.0)


## What is left to knock out of the hard rest, 0..1.
func hard_share() -> float:
	return 1.0 - float(hits) / float(_cfg.clear_hits) if hardened else 0.0


## Puts as much of `stack` in as there is room for (its n falls; the caller
## drops a stack left at 0); how many went in.
func put(stack: ItemStack) -> int:
	var id := stack.def.id
	if not _need.has(id):
		return 0
	var have := int(stores.get(id, 0))
	var n := clampi(stack.def.stack - have, 0, stack.n)
	if n > 0:
		stores[id] = have + n
		stack.n -= n
	return n


## Takes all of `item` out again; how many there were.
func take(item: StringName) -> int:
	var n := int(stores.get(item, 0))
	stores.erase(item)
	return n


## Pours up to `liters` in; how many of them had room.
func pour(liters: float) -> float:
	var in_l := clampf(float(_cfg.most_water_l) - water_l, 0.0, maxf(liters, 0.0))
	water_l += in_l
	return in_l


## "" when a batch can be mixed at `now`, else why not.
func refusal(now: float) -> String:
	advance(now)
	if hardened:
		return HARD
	if units + _recipe.qty > int(_cfg.most_units):
		return FULL
	for id: StringName in _need:
		if int(stores.get(id, 0)) < int(_need[id]):
			return MISSING
	return "" if water_l >= _need_l - 1e-6 else DRY


## Mixes one batch; false when that cannot be done.
func mix(now: float) -> bool:
	if refusal(now) != "":
		return false
	for id: StringName in _need:
		stores[id] = int(stores[id]) - int(_need[id])
		if stores[id] == 0:
			stores.erase(id)
	water_l = maxf(0.0, water_l - _need_l)
	if units == 0:
		expires_gmin = now + float(_cfg.wet_gmin)
	units += _recipe.qty
	return true


## Lets what is too old at `now` set hard.
func advance(now: float) -> void:
	if units > 0 and not hardened and now >= expires_gmin:
		hardened = true
		hits = 0


## Units that can be used at `now`.
func ready(now: float) -> int:
	advance(now)
	return 0 if hardened else units


## Takes up to `n` units for building; how many there were.
func draw(n: int, now: float) -> int:
	var got := clampi(n, 0, ready(now))
	units -= got
	return got


## One hit with a hammer; true when that knocked the hard rest out.
func hit() -> bool:
	if not hardened:
		return false
	hits += 1
	if hits < int(_cfg.clear_hits):
		return false
	hardened = false
	units = 0
	hits = 0
	return true


func to_save() -> Dictionary:
	var kept := {}
	for id: StringName in stores:
		kept[String(id)] = stores[id]
	return {
		"stores": kept,
		"water_l": water_l,
		"units": units,
		"expires_gmin": expires_gmin,
		"hardened": hardened,
		"hits": hits,
	}


## Materials the recipe does not know any more are left out.
func load_save(d: Dictionary) -> void:
	stores.clear()
	var kept: Variant = d.get("stores", {})
	if kept is Dictionary:
		for id: Variant in kept:
			if _need.has(StringName(str(id))) and int(kept[id]) > 0:
				stores[StringName(str(id))] = int(kept[id])
	water_l = clampf(float(d.get("water_l", 0.0)), 0.0, float(_cfg.most_water_l))
	units = clampi(int(d.get("units", 0)), 0, int(_cfg.most_units))
	expires_gmin = float(d.get("expires_gmin", 0.0))
	hardened = bool(d.get("hardened", false)) and units > 0
	hits = int(d.get("hits", 0)) if hardened else 0
