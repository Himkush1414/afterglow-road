class_name SleepRules
extends RefCounted
## The sleep rules (13 §6, Q-173): how well a place sleeps, when sleeping is
## refused, how long a sleep lasts in game and real time, and why a sleeper
## wakes early. Reasons are ids; their text lives in content. Numbers: the
## "sleep" tuning group.

const KEYS: Array[String] = [
	"quality_enclosed",
	"quality_open",
	"enclosed_min",
	"quality_by_kind",
	"rest_below",
	"night_from_h",
	"night_to_h",
	"warmth_min",
	"damage_grace_s",
	"wake_hour",
	"rest_gh_min",
	"rest_gh_max",
	"time_mult",
	"fade_s",
	"wake_below",
	"wake_health_below",
	"quality_good_min",
	"quality_fair_min",
]
const GMIN_PER_GH := 60.0
const GMIN_PER_DAY := 1440.0

var errors: PackedStringArray = []

var _cfg := {}


## Uses the "sleep" tuning group; false with `errors`.
func setup(cfg: Dictionary) -> bool:
	errors.clear()
	for key in KEYS:
		if not cfg.has(key):
			errors.append("sleep: missing %s" % key)
	if not errors.is_empty():
		return false
	_cfg = cfg
	return true


## Sleep quality 0..1 of a place of `kind` with `enclosure` 0..1: the
## kind's own value when it has one, else enclosed or open.
func quality(kind: String, enclosure: float) -> float:
	var by_kind: Dictionary = _cfg.quality_by_kind
	if by_kind.has(kind):
		return float(by_kind[kind])
	if enclosure >= float(_cfg.enclosed_min):
		return float(_cfg.quality_enclosed)
	return float(_cfg.quality_open)


## Text key of how well a place of `quality` sleeps: good, fair or rough.
func quality_key(quality: float) -> String:
	if quality >= float(_cfg.quality_good_min):
		return "sleep.quality.good"
	if quality >= float(_cfg.quality_fair_min):
		return "sleep.quality.fair"
	return "sleep.quality.rough"


## Longest rest that can be chosen, whole game hours.
func rest_max_h() -> int:
	return int(_cfg.rest_gh_max)


## Whether clock hour `hours` (0..24) is in the night window.
func is_night(hours: float) -> bool:
	var from := float(_cfg.night_from_h)
	var to := float(_cfg.night_to_h)
	if from <= to:
		return hours >= from and hours < to
	return hours >= from or hours < to


## Why sleeping is refused, or "": "tired" (rested and not night), "cold",
## "water", "damage" (hurt within the grace seconds).
func refusal(
	rest: float, hours: float, warmth: float, in_water: bool, since_damage_s: float
) -> String:
	if in_water:
		return "water"
	if since_damage_s < float(_cfg.damage_grace_s):
		return "damage"
	if warmth < float(_cfg.warmth_min):
		return "cold"
	if rest >= float(_cfg.rest_below) and not is_night(hours):
		return "tired"
	return ""


## Game minutes from game minute `now_gmin` to the next wake hour.
func until_morning_gmin(now_gmin: float) -> float:
	var wake := float(_cfg.wake_hour) * GMIN_PER_GH
	var day_gmin := fposmod(now_gmin, GMIN_PER_DAY)
	var left := wake - day_gmin
	return left if left > 0.0 else left + GMIN_PER_DAY


## Game minutes of a rest of `hours`, clamped to the allowed range.
func rest_gmin(hours: float) -> float:
	var h := clampf(hours, float(_cfg.rest_gh_min), float(_cfg.rest_gh_max))
	return h * GMIN_PER_GH


## Real seconds a sleep of `gmin` takes at the sleep time multiplier, with
## `gmin_real_s` real seconds per game minute at normal speed.
func real_s(gmin: float, gmin_real_s: float) -> float:
	return gmin * gmin_real_s / float(_cfg.time_mult)


## Clock speed while asleep.
func time_mult() -> float:
	return float(_cfg.time_mult)


## Seconds the screen takes to fade to black.
func fade_s() -> float:
	return float(_cfg.fade_s)


## Why a sleeper with vitals `v` wakes early, or "": "damage" when hurt,
## a need name below its wake value, "health" when health is below its wake
## value and lower than `health_before` (falling).
func wake_reason(v: Vitals, health_before: float, damaged: bool) -> String:
	if damaged:
		return "damage"
	var below: Dictionary = _cfg.wake_below
	for need: String in below:
		if float(v.get(need)) < float(below[need]):
			return need
	if v.health < float(_cfg.wake_health_below) and v.health < health_before:
		return "health"
	return ""
