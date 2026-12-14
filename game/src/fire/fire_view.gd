class_name FireView
extends RefCounted
## What the fire panel says about a fire (09 §7): the state word, the
## lighting chance in words, the fuel bar's share and the warning icons, as
## text keys. Burning fires take their word from burning_words by heat
## level (the last entry above its end); a fire that is not lit and soaked
## (wetness 1) reads "wet". Chance words: likely at chance_likely_pct and
## up, uncertain at chance_uncertain_pct and up, else unlikely. Numbers:
## the "fire" tuning group; thresholds of the warnings: the "ignition"
## group (wind_free_ms, rain_above).

const KEYS: Array[String] = [
	"burning_words", "chance_likely_pct", "chance_uncertain_pct", "smother_hold_s"
]
const STATE := "fire.state."

var errors: PackedStringArray = []

var _cfg := {}
var _wind_free_ms := 0.0
var _rain_above := 0.0


## Uses the "fire" and "ignition" tuning groups; false with `errors`.
func setup(fire_cfg: Dictionary, ignition_cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not fire_cfg.has(key):
			errors.append("fire view: missing %s" % key)
	for key: String in ["wind_free_ms", "rain_above"]:
		if not ignition_cfg.has(key):
			errors.append("fire view: missing ignition %s" % key)
	if not errors.is_empty():
		return false
	_cfg = fire_cfg
	_wind_free_ms = float(ignition_cfg.wind_free_ms)
	_rain_above = float(ignition_cfg.rain_above)
	return true


## Real seconds the Smother button is held.
func smother_hold_s() -> float:
	return float(_cfg.smother_hold_s)


## Number of kindling slots (the fire's kindling_max).
func kindling_slots() -> int:
	return int(_cfg.get("kindling_max", 0))


## Text key of the state word of `f`.
func state_key(f: FireSource) -> String:
	var word := "empty"
	match f.state:
		FireSource.State.IGNITING:
			word = "igniting"
		FireSource.State.BURNING:
			var words: Array = _cfg.burning_words
			word = str(words[clampi(f.heat_level(), 0, words.size() - 1)])
		FireSource.State.EMBERS:
			word = "embers"
		FireSource.State.LAID:
			word = "wet" if f.wetness >= 1.0 else "laid"
		FireSource.State.OUT:
			word = "wet" if f.wetness >= 1.0 else "out"
	return STATE + word


## Text key of a lighting chance of `pct` percent.
func chance_key(pct: float) -> String:
	if pct >= float(_cfg.chance_likely_pct):
		return "fire.chance.likely"
	if pct >= float(_cfg.chance_uncertain_pct):
		return "fire.chance.uncertain"
	return "fire.chance.unlikely"


## The nearest of `fires` (FireSource nodes in the tree) within `reach_m`
## of global position `pos`, or null; the first of equals wins. The HUD
## fire indicator (18 §4) shows its fuel.
static func nearest(fires: Array, pos: Vector3, reach_m: float) -> FireSource:
	var best: FireSource = null
	var best_d := reach_m
	for f: FireSource in fires:
		var d := f.global_position.distance_to(pos)
		if d < best_d or (best == null and d <= best_d):
			best = f
			best_d = d
	return best


## The fuel bar's share: minutes of fuel over the type's capacity, 0..1.
static func fuel_share(f: FireSource) -> float:
	var cap := f.capacity_gmin()
	return clampf(f.fuel_gmin() / cap, 0.0, 1.0) if cap > 0.0 else 0.0


## Text keys of the warnings for `f` with wind `w_eff` (m/s) and
## `rain_load` on the lay: wind above the free wind, rain above its
## threshold, a damp lay on a fire that is not burning.
func warning_keys(f: FireSource, w_eff: float, rain_load: float) -> PackedStringArray:
	var out := PackedStringArray()
	if w_eff > _wind_free_ms:
		out.append("fire.warn.wind")
	if rain_load > _rain_above:
		out.append("fire.warn.rain")
	var flame := f.state == FireSource.State.BURNING or f.state == FireSource.State.IGNITING
	if not flame and f.wetness > 0.0:
		out.append("fire.warn.wet")
	return out
