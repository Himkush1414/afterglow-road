extends TestCase
## Sleep rules (13 §6, Q-173), derived from the "sleep" tuning group:
## place quality, refusals, durations, early wake reasons.

var _s: SleepRules
var _c: Dictionary


func before_each() -> void:
	_c = ContentDB.tuning("sleep")
	_s = SleepRules.new()
	check(_s.setup(_c), ", ".join(_s.errors))


func test_setup_needs_its_keys() -> void:
	var broken := _c.duplicate(true)
	broken.erase("time_mult")
	check(not SleepRules.new().setup(broken), "refused")


func test_quality_by_kind_and_enclosure() -> void:
	var by_kind: Dictionary = _c.quality_by_kind
	for kind: String in by_kind:
		check_near(_s.quality(kind, 0.0), float(by_kind[kind]), 1e-6, kind + ": own value")
	var at := float(_c.enclosed_min)
	check_near(_s.quality("other", at), float(_c.quality_enclosed), 1e-6, "enclosed")
	check_near(_s.quality("other", at - 0.01), float(_c.quality_open), 1e-6, "open")


func test_refusals() -> void:
	var night := float(_c.night_from_h) + 0.5
	var day := fposmod(float(_c.night_to_h) + 3.0, 24.0)
	var rested := float(_c.rest_below)
	var warm := float(_c.warmth_min) + 1.0
	var calm := float(_c.damage_grace_s) + 1.0
	check(_s.is_night(night), "night")
	check(not _s.is_night(day), "day")
	check_eq(_s.refusal(rested, day, warm, false, calm), "tired", "rested by day")
	check_eq(_s.refusal(rested - 1.0, day, warm, false, calm), "", "tired by day")
	check_eq(_s.refusal(rested, night, warm, false, calm), "", "rested at night")
	check_eq(_s.refusal(0.0, night, warm - 2.0, false, calm), "cold", "too cold")
	check_eq(_s.refusal(0.0, night, warm, true, calm), "water", "in water")
	check_eq(_s.refusal(0.0, night, warm, false, calm - 1.5), "damage", "just hurt")


func test_durations() -> void:
	var wake := float(_c.wake_hour) * 60.0
	check_near(_s.until_morning_gmin(wake - 60.0), 60.0, 1e-6, "an hour before")
	check_near(_s.until_morning_gmin(wake + 1440.0), 1440.0, 1e-6, "at the wake hour: next day")
	check_near(_s.until_morning_gmin(3 * 1440.0 + wake + 30.0), 1410.0, 1e-6, "just after")
	check_near(_s.rest_gmin(0.0), float(_c.rest_gh_min) * 60.0, 1e-6, "at least the minimum")
	check_near(_s.rest_gmin(99.0), float(_c.rest_gh_max) * 60.0, 1e-6, "at most the maximum")
	check_near(_s.real_s(480.0, 2.0), 480.0 * 2.0 / float(_c.time_mult), 1e-6, "real seconds")
	check_near(_s.time_mult(), float(_c.time_mult), 1e-6, "time multiplier")
	check_near(_s.fade_s(), float(_c.fade_s), 1e-6, "fade")


func test_wake_reasons() -> void:
	var v := Vitals.new()
	v.setup(ContentDB.tuning("vitals"))
	for need in Vitals.NEEDS:
		v.set(need, 100.0)
	v.health = 100.0
	check_eq(_s.wake_reason(v, 100.0, false), "", "fine")
	check_eq(_s.wake_reason(v, 100.0, true), "damage", "hurt")
	var below: Dictionary = _c.wake_below
	for need: String in below:
		v.set(need, float(below[need]) - 1.0)
		check_eq(_s.wake_reason(v, 100.0, false), need, need)
		v.set(need, 100.0)
	var low := float(_c.wake_health_below) - 1.0
	v.health = low
	check_eq(_s.wake_reason(v, low + 0.5, false), "health", "falling below")
	check_eq(_s.wake_reason(v, low - 0.5, false), "", "below but rising")


func test_quality_keys_and_longest_rest() -> void:
	var good := float(_c.quality_good_min)
	var fair := float(_c.quality_fair_min)
	check_eq(_s.quality_key(good), "sleep.quality.good", "good")
	check_eq(_s.quality_key(fair), "sleep.quality.fair", "fair")
	check_eq(_s.quality_key(fair - 0.01), "sleep.quality.rough", "rough")
	check_eq(_s.rest_max_h(), int(_c.rest_gh_max), "longest rest")
