class_name Ignition
extends RefCounted
## Lighting a fire (09 §3.2): per igniter a hold time and a base chance in
## percent; then, in this order, wind (hold time × (1 + wind_hold·w_eff),
## wind_points off per m/s above wind_free_ms), a wet lay (× (1 − wet·
## wetness), the tinder's own wet factor), rain on the lay above rain_above
## (− rain_points) and the tinder's points; clamped to min..max_chance.

const FIELDS := [
	"igniters",
	"tinders",
	"wind_hold",
	"wind_free_ms",
	"wet",
	"rain_above",
	"rain_points",
	"min_chance",
	"max_chance",
	"tinder_loss",
	"flame",
]

var errors: PackedStringArray = []

var _cfg := {}


## Reads the "ignition" tuning; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for f: String in FIELDS:
		if not cfg.has(f):
			errors.append("ignition: missing %s" % f)
	if errors.is_empty():
		_cfg = cfg
	return errors.is_empty()


## True when `id` is an igniter (the carried-flame id included).
func is_igniter(id: String) -> bool:
	return (_cfg.get("igniters", {}) as Dictionary).has(id)


## The id that stands for a burning torch or stick.
func flame() -> String:
	return str(_cfg.get("flame", ""))


## Real seconds the light action is held with `igniter` in wind `w_eff`.
func hold_s(igniter: String, w_eff: float) -> float:
	var row: Dictionary = (_cfg.igniters as Dictionary).get(igniter, {})
	return float(row.get("hold_s", 0.0)) * (1.0 + float(_cfg.wind_hold) * maxf(w_eff, 0.0))


## Stamina an attempt with `igniter` costs.
func stamina(igniter: String) -> float:
	return float(((_cfg.igniters as Dictionary).get(igniter, {}) as Dictionary).get("stamina", 0.0))


## Success chance in percent with `igniter`, wind `w_eff` (m/s), lay
## `wetness` (0..1), `rain_load` on the lay and the lay's `tinder` id
## (unknown tinder: no points, the general wet factor). 0 for an unknown
## igniter.
func chance(
	igniter: String, w_eff: float, wetness: float, rain_load: float, tinder: String
) -> float:
	var row: Dictionary = (_cfg.igniters as Dictionary).get(igniter, {})
	if row.is_empty():
		return 0.0
	var t: Dictionary = (_cfg.tinders as Dictionary).get(tinder, {})
	var c := float(row.chance)
	c -= float(row.wind_points) * maxf(0.0, w_eff - float(_cfg.wind_free_ms))
	c *= 1.0 - float(t.get("wet", _cfg.wet)) * clampf(wetness, 0.0, 1.0)
	if rain_load > float(_cfg.rain_above):
		c -= float(_cfg.rain_points)
	c += float(t.get("points", 0.0))
	return clampf(c, float(_cfg.min_chance), float(_cfg.max_chance))


## Chance (0..1) that a failed attempt also loses the tinder.
func tinder_loss() -> float:
	return float(_cfg.get("tinder_loss", 0.0))
