class_name TorchRules
extends RefCounted
## Torch rules (09 §2, §3.1): a torch item, lit, burns burn_gmin game
## minutes (until `lit_until` on its stack) and is then used up. Held wet
## (swimming, or a rain load above rain_above) for out_gmin game minutes
## in a row it goes out and can be lit again, for a full burn. A lit torch
## is a stack of one; lit, it gives light at its heat level (`level`).
## Numbers: the "torch" entry of the "fire" tuning.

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


## The heat level a lit torch shows (its light).
func level() -> int:
	return int(_cfg.get("level", 0))


## Whether `def` is the torch item.
func is_torch(def: ItemDef) -> bool:
	return not _cfg.is_empty() and def != null and str(def.id) == str(_cfg.item)


## Whether stack `s` burns at game minute `now`.
static func is_lit(s: ItemStack, now: float) -> bool:
	return s != null and s.lit_until > now


## Lights torch stack `s` (one torch, not burning) at game minute `now`;
## false when it cannot be lit.
func light(s: ItemStack, now: float) -> bool:
	if s == null or not is_torch(s.def) or s.n != 1 or is_lit(s, now):
		return false
	s.lit_until = now + float(_cfg.burn_gmin)
	wet_gmin = 0.0
	return true


## Whether lit torch stack `s` has burned to its end by `now` (used up).
static func burnt_out(s: ItemStack, now: float) -> bool:
	return s != null and s.lit_until >= 0.0 and now >= s.lit_until


## Counts `dt_gmin` game minutes of the held torch `s` at `now`, wet when
## `swimming` or `rain_load` is above rain_above; true when it went out
## (its lit_until is cleared).
func tick_wet(s: ItemStack, dt_gmin: float, now: float, swimming: bool, rain_load: float) -> bool:
	if not is_lit(s, now) or not (swimming or rain_load > float(_cfg.rain_above)):
		wet_gmin = 0.0
		return false
	wet_gmin += dt_gmin
	if wet_gmin < float(_cfg.out_gmin):
		return false
	s.lit_until = -1.0
	wet_gmin = 0.0
	return true
