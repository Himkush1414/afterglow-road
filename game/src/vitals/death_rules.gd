class_name DeathRules
extends RefCounted
## The death and return rules (13 §7, 27 §5, Q-174): when the player wakes
## after a death, with which vitals, what is left behind (keep, bag, all),
## how many dropped packs may exist, and the death-loop count that offers
## the way home. Numbers: the "death" tuning group.

const KEYS: Array[String] = [
	"wake_hour",
	"return",
	"drop",
	"max_packs",
	"loop_window_gh",
	"loop_deaths",
	"collapse_s",
	"fade_s"
]
const GMIN_PER_GH := 60.0
const GMIN_PER_DAY := 1440.0

var errors: PackedStringArray = []
## What a death leaves behind: "keep", "bag" or "all" (world rule, 11 §7).
var drop := "bag"

var _cfg := {}


## Uses the "death" tuning group; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("death: missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	drop = str(cfg.drop)
	return true


## The first wake hour strictly after game minute `now_gmin`.
func next_wake_gmin(now_gmin: float) -> float:
	var day := floorf(now_gmin / GMIN_PER_DAY) * GMIN_PER_DAY
	var at := day + float(_cfg.wake_hour) * GMIN_PER_GH
	return at if at > now_gmin else at + GMIN_PER_DAY


## The vitals on return: {health, hunger, thirst, warmth, rest, wetness}.
func return_vitals() -> Dictionary:
	return (_cfg.return as Dictionary).duplicate()


## The death-loop count after a death at `now_gmin`, from the count
## `wake_deaths` and the last wake at `wake_gmin`.
func count_death(wake_deaths: int, wake_gmin: float, now_gmin: float) -> int:
	if now_gmin - wake_gmin <= float(_cfg.loop_window_gh) * GMIN_PER_GH:
		return wake_deaths + 1
	return 1


## Whether the return offers the way home at count `wake_deaths`.
func offers_way_home(wake_deaths: int) -> bool:
	return wake_deaths >= int(_cfg.loop_deaths)


## At most this many dropped packs exist.
func max_packs() -> int:
	return int(_cfg.max_packs)


## Seconds of the collapse, then of the fade to white.
func collapse_s() -> float:
	return float(_cfg.collapse_s)


func fade_s() -> float:
	return float(_cfg.fade_s)
