extends TestCase
## Death rules (13 §7, Q-174), derived from the "death" tuning group.

var _d: DeathRules
var _c: Dictionary


func before_each() -> void:
	_c = ContentDB.tuning("death")
	_d = DeathRules.new()
	check(_d.setup(_c), ", ".join(_d.errors))


func test_setup_needs_its_keys() -> void:
	var broken := _c.duplicate(true)
	broken.erase("return")
	check(not DeathRules.new().setup(broken), "refused")
	check_eq(_d.drop, str(_c.drop), "drop rule from data")
	check_eq(_d.max_packs(), int(_c.max_packs), "pack limit")
	check_near(_d.collapse_s(), float(_c.collapse_s), 1e-6, "collapse")
	check_near(_d.fade_s(), float(_c.fade_s), 1e-6, "fade")


func test_next_wake_is_strictly_after_the_death() -> void:
	var wake := float(_c.wake_hour) * 60.0
	var day3 := 2.0 * 1440.0
	check_near(_d.next_wake_gmin(day3 + wake - 30.0), day3 + wake, 1e-6, "same day, just before")
	check_near(_d.next_wake_gmin(day3 + wake), day3 + 1440.0 + wake, 1e-6, "at the hour: next day")
	check_near(_d.next_wake_gmin(day3 + 1300.0), day3 + 1440.0 + wake, 1e-6, "evening: next day")


func test_return_vitals_are_a_copy() -> void:
	var v := _d.return_vitals()
	check_eq(v, _c.return, "from data")
	v.health = -1.0
	check(_d.return_vitals().health != -1.0, "a copy")


func test_death_loop_count() -> void:
	var window := float(_c.loop_window_gh) * 60.0
	var n := int(_c.loop_deaths)
	check_eq(_d.count_death(0, 100.0, 100.0 + window), 1, "first death in the window")
	check_eq(_d.count_death(1, 100.0, 100.0 + window), 2, "second death in the window")
	check_eq(_d.count_death(1, 100.0, 100.0 + window + 1.0), 1, "survived the window: again 1")
	check(not _d.offers_way_home(n - 1), "below the count")
	check(_d.offers_way_home(n), "at the count")
