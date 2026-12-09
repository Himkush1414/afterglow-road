class_name Thermal
extends RefCounted
## Felt temperature and warmth change (13 §4.1, §4.2). The air follows the
## time of day around base_c (swing_c either way, warmest at peak_hour),
## plus the weather's offset, minus lapse_c_per_km per km of height. Felt
## = air − wind chill (chill_c_per_ms × effective wind, at most
## chill_max_c) − wet_c × wetness + clothing (clothing_base_c + the worn
## garments) + shelter (its kind's shelter_c once enclosure reaches
## shelter_enclosure) + fire (the fire bonuses, at most fire_max_c).
## Warmth changes by (felt − comfort_c) × warmth_per_c per game hour,
## within ±warmth_max_pgh, times the Cold multiplier when negative.
## Numbers: the "thermal" tuning group.

const KEYS: Array[String] = [
	"base_c",
	"swing_c",
	"peak_hour",
	"lapse_c_per_km",
	"chill_c_per_ms",
	"chill_max_c",
	"wet_c",
	"clothing_base_c",
	"shelter_enclosure",
	"shelter_c",
	"fire_max_c",
	"comfort_c",
	"warmth_per_c",
	"warmth_max_pgh",
]
const HOURS_PER_DAY := 24.0


## What the felt temperature depends on at one place and time.
class Conditions:
	extends RefCounted
	## Clock hours, 0..24.
	var hours := 12.0
	var weather_offset_c := 0.0
	## Height above sea level, metres.
	var height_m := 0.0
	## Wind speed × exposure, m/s.
	var wind_eff_ms := 0.0
	var wetness := 0.0
	## Sum of the worn garments' warmth_c.
	var garment_c := 0.0
	## Shelter kind (a shelter_c key), or empty.
	var shelter := ""
	var enclosure := 0.0
	## Sum of the fire bonuses at the player.
	var fire_c := 0.0


var errors: PackedStringArray = []
var _cfg := {}


## Uses the "thermal" tuning group; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("thermal: missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	return true


## Air temperature at sea level by the time of day.
func base_c(hours: float) -> float:
	var phase := TAU * (hours - float(_cfg.peak_hour)) / HOURS_PER_DAY
	return float(_cfg.base_c) + float(_cfg.swing_c) * cos(phase)


func air_c(c: Conditions) -> float:
	var lapse := float(_cfg.lapse_c_per_km) * maxf(c.height_m, 0.0) / 1000.0
	return base_c(c.hours) + c.weather_offset_c - lapse


## The shelter bonus: the kind's value once the enclosure is enough, else 0.
func shelter_c(kind: String, enclosure: float) -> float:
	var table: Dictionary = _cfg.shelter_c
	if enclosure < float(_cfg.shelter_enclosure) or not table.has(kind):
		return 0.0
	return float(table[kind])


func felt_c(c: Conditions) -> float:
	var chill := minf(float(_cfg.chill_c_per_ms) * c.wind_eff_ms, float(_cfg.chill_max_c))
	var wet := float(_cfg.wet_c) * c.wetness
	var clothing := float(_cfg.clothing_base_c) + c.garment_c
	var fire := minf(c.fire_c, float(_cfg.fire_max_c))
	return air_c(c) - chill - wet + clothing + shelter_c(c.shelter, c.enclosure) + fire


## Warmth change per game hour at felt temperature `felt`; `cold_mult`
## (the world rule) scales a loss.
func warmth_rate(felt: float, cold_mult := 1.0) -> float:
	var top := float(_cfg.warmth_max_pgh)
	var r := clampf((felt - float(_cfg.comfort_c)) * float(_cfg.warmth_per_c), -top, top)
	return r * cold_mult if r < 0.0 else r
