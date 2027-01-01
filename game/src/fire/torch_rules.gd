class_name TorchRules
extends RefCounted
## Torch rules (09 §2, §3.1): a torch item, lit, burns burn_gmin game
## minutes (until `lit_until` on its stack) and is then used up. Held wet
## (swimming, or a rain load above rain_above) for out_gmin game minutes
## in a row it goes out and can be lit again, for a full burn. A lit torch
## is a stack of one; lit, it gives light at its heat level (`level`).
## Numbers: the "torch" entry of the "fire" tuning.
## Its optional "lamps" (item id -> numbers that differ) are lights that last:
## a lamp's durability is its fuel in game minutes. It falls while the lamp
## burns, one `fuel_item` fills it again, and it can be put out and lit
## again with what is left.
## Its optional "strikes" (item id -> item id) are things that make their own
## flame when they are struck in the hand.

const KEYS: Array[String] = [
	"item", "burn_gmin", "out_gmin", "rain_above", "level", "ground_reach_m"
]

## Game minutes the held torch has been wet in a row.
var wet_gmin := 0.0
var errors: PackedStringArray = []

var _cfg := {}


## Uses the "fire" tuning's "torch" entry `cfg`; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("torch: missing %s" % key)
	if errors.is_empty():
		_cfg = cfg
	return errors.is_empty()


## The numbers of light `id` in the "torch" entry `cfg`: its own for the torch,
## a lamp's laid over them; empty for any other item.
static func numbers_of(cfg: Dictionary, id: String) -> Dictionary:
	if cfg.is_empty():
		return {}
	if id == str(cfg.get("item", "")):
		return cfg
	var lamps: Dictionary = cfg.get("lamps", {})
	return cfg.merged(lamps[id], true) if lamps.has(id) else {}


## The numbers of light `def`; empty for any other item.
func numbers(def: ItemDef) -> Dictionary:
	return numbers_of(_cfg, str(def.id)) if def != null else {}


## Whether `def` is the torch item or a lamp.
func is_torch(def: ItemDef) -> bool:
	return not numbers(def).is_empty()


## The rain load above which an open flame in the hand lights nothing.
func numbers_wet() -> float:
	return float(_cfg.get("rain_above", 1.0))


## The item that fills lamp `def` ("" for a torch and anything else).
func fuel_of(def: ItemDef) -> String:
	return str(numbers(def).get("fuel_item", ""))


## What striking `def` in the hand gives: the id of the thing that then burns
## (a box of matches gives a match), or "".
func struck(def: ItemDef) -> String:
	return str((_cfg.get("strikes", {}) as Dictionary).get(str(def.id), "")) if def != null else ""


## The igniters that light it in the hands, away from a fire.
func lit_with() -> Array:
	return _cfg.get("lit_with", [])


## Fills lamp stack `s` with one unit of its fuel.
static func fill(s: ItemStack) -> void:
	s.dur = s.def.tool.durability


## Puts lit lamp stack `s` out at `now`; it keeps the fuel that is left.
func put_out(s: ItemStack, now: float) -> void:
	burn_down(s, now)
	s.lit_until = -1.0
	wet_gmin = 0.0


## Brings the fuel of lit lamp stack `s` to what is left at `now`.
func burn_down(s: ItemStack, now: float) -> void:
	if s.lit_until >= 0.0 and fuel_of(s.def) != "":
		s.dur = maxi(ceili(s.lit_until - now), 0)


## Whether stack `s` burns at game minute `now`.
static func is_lit(s: ItemStack, now: float) -> bool:
	return s != null and s.lit_until > now


## Lights torch stack `s` (one torch, not burning) at game minute `now`;
## false when it cannot be lit.
func light(s: ItemStack, now: float) -> bool:
	if s == null or not is_torch(s.def) or s.n != 1 or is_lit(s, now):
		return false
	var lamp := fuel_of(s.def) != ""
	if lamp and s.dur <= 0:
		return false
	s.lit_until = now + (float(s.dur) if lamp else float(numbers(s.def).burn_gmin))
	wet_gmin = 0.0
	return true


## Whether lit torch stack `s` has burned to its end by `now` (used up).
static func burnt_out(s: ItemStack, now: float) -> bool:
	return s != null and s.lit_until >= 0.0 and now >= s.lit_until


## Counts `dt_gmin` game minutes of the held torch `s` at `now`, wet when
## `swimming` or `rain_load` is above rain_above; true when it went out
## (its lit_until is cleared).
func tick_wet(s: ItemStack, dt_gmin: float, now: float, swimming: bool, rain_load: float) -> bool:
	if not is_lit(s, now) or not (swimming or rain_load > float(numbers(s.def).rain_above)):
		wet_gmin = 0.0
		return false
	wet_gmin += dt_gmin
	if wet_gmin < float(_cfg.out_gmin):
		return false
	put_out(s, now)
	return true
