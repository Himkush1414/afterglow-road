extends TestCase
## Tree felling states (06 §A5, §A7, §A12; Q-255): damage, fall direction,
## landing with all the wood, stump, tapping cooldown, save.

var _f: TreeFelling
var _pine := TreeDef.new()
var _young := TreeDef.new()


func before_each() -> void:
	_f = TreeFelling.new()
	check(_f.setup({"fall_wind_deg": 20, "fall_wind_ref_ms": 20}), "setup")
	_pine.hp = 120
	_pine.logs = 4
	_pine.sticks = 6
	_pine.extra_drops = [{"item": "resin", "qty": 1, "chance": 0.3, "condition": ""}]
	_pine.harvest = {"item": "resin", "qty": 1, "tool": "cut", "cooldown_gday": 6}
	_young.hp = 40
	_young.logs = 0
	_young.poles = 2
	_young.sticks = 4


func test_setup_needs_every_key() -> void:
	var f := TreeFelling.new()
	check(not f.setup({}), "keys missing")
	check_eq(f.errors.size(), 2)


## T-06-2 (state part): a mature pine (120 HP) falls on the 12th hit of a
## power-10 axe and gives all its wood once, without another hit; a stump
## remains and survives save and load.
func test_t_06_2_twelve_hits_four_logs_six_sticks_a_stump() -> void:
	var hits := 0
	while _f.state(7) == TreeFelling.STANDING and hits < 50:
		hits += 1
		_f.chop(7, _pine, 10.0, 0.5, 100.0)
	check_eq(hits, 12, "hits to fell")
	check_eq(_f.state(7), TreeFelling.FALLING)
	var wood := {"logs": 4, "poles": 0, "sticks": 6, "extras": _pine.extra_drops}
	check_eq(_f.landed(7, _pine), wood, "all of it at once")
	check_eq(_f.landed(7, _pine), {}, "once")
	check_eq(_f.state(7), TreeFelling.STUMP)
	check(not _f.chop(7, _pine, 10.0, 0.5, 100.0), "nothing left to chop")
	var back := TreeFelling.new()
	back.setup({"fall_wind_deg": 20, "fall_wind_ref_ms": 20})
	back.load_save(JSON.parse_string(JSON.stringify(_f.to_save())))
	check_eq(back.state(7), TreeFelling.STUMP, "the stump after save and load")
	check_near(back.fall_yaw(7), 0.5, 1e-6, "fall yaw kept")


func test_damage_adds_up() -> void:
	check(not _f.chop(1, _pine, 100.0, 0.0, 0.0), "100 of 120")
	check(_f.chop(1, _pine, 25.0, 0.0, 0.0), "felled by the next")
	check(not _f.chop(1, _pine, 25.0, 0.0, 0.0), "no second fall")
	check(not _f.chop(2, _pine, 0.0, 0.0, 0.0), "0 power does nothing")


func test_the_life_left_falls_with_every_hit() -> void:
	check_near(_f.life(3, _pine), 1.0, 1e-6, "untouched")
	_f.chop(3, _pine, 30.0, 0.0, 0.0)
	check_near(_f.life(3, _pine), 0.75, 1e-6, "30 of 120 gone")
	_f.chop(3, _pine, 200.0, 0.0, 0.0)
	_f.landed(3, _pine)
	check_near(_f.life(3, _pine), 0.0, 1e-6, "none once felled")


func test_young_trees_land_as_poles_and_sticks() -> void:
	_f.chop(5, _young, 40.0, 0.0, 0.0)
	check_eq(_f.landed(5, _young), {"logs": 0, "poles": 2, "sticks": 4, "extras": []})
	check_eq(_f.state(5), TreeFelling.REMOVED)


func test_fall_direction_turns_toward_the_wind() -> void:
	var from := Vector2(0, 0)
	var tree := Vector2(10, 0)  # away from the player: yaw 0
	check_near(_f.fall_direction(from, tree, Vector2.UP, 0.0), 0.0, 1e-6, "calm: straight away")
	var y := _f.fall_direction(from, tree, Vector2(0, 1), 10.0)
	check_near(rad_to_deg(y), 10.0, 1e-4, "10 m/s: 10 degrees toward the wind")
	y = _f.fall_direction(from, tree, Vector2(0, -1), 20.0)
	check_near(rad_to_deg(y), -20.0, 1e-4, "the other side, 20 m/s: 20 degrees")
	y = _f.fall_direction(from, tree, Vector2(1, 0.1), 40.0)
	check_near(y, Vector2(1, 0.1).angle(), 1e-6, "never past the wind")


func test_tapping_once_then_the_cooldown() -> void:
	check(_f.tap(9, _pine, &"chop", 0.0).is_empty(), "needs its tool")
	check_eq(_f.tap(9, _pine, &"cut", 0.0), {"item": "resin", "qty": 1}, "tapped")
	check(_f.tap(9, _pine, &"cut", 6.0 * 1440.0 - 1.0).is_empty(), "cooling down")
	check_eq(_f.tap(9, _pine, &"cut", 6.0 * 1440.0), {"item": "resin", "qty": 1}, "ready again")
	check(_f.tap(9, _young, &"cut", 0.0).is_empty(), "no harvest on this tree")
	_f.chop(9, _pine, 200.0, 0.0, 0.0)
	check(_f.tap(9, _pine, &"cut", 1e9).is_empty(), "not once it fell")


func test_save_keeps_states_and_cooldowns_and_a_fall_loads_as_a_stump() -> void:
	_f.chop(1, _pine, 200.0, 1.0, 50.0)  # falling
	_f.chop(2, _young, 40.0, 0.0, 0.0)
	_f.landed(2, _young)
	_f.tap(3, _pine, &"cut", 10.0)
	_f.chop(4, _pine, 60.0, 0.0, 0.0)  # damaged only: not saved
	var d := _f.to_save()
	var back := TreeFelling.new()
	back.setup({"fall_wind_deg": 20, "fall_wind_ref_ms": 20})
	back.load_save(JSON.parse_string(JSON.stringify(d)))
	check_eq(back.state(1), TreeFelling.STUMP, "a fall loads as a stump")
	check_eq(back.state(2), TreeFelling.REMOVED)
	check_near(back.tap_ready_gmin(3), 10.0 + 6.0 * 1440.0, 1e-6, "cooldown kept")
	check_eq(back.state(4), TreeFelling.STANDING, "partial damage is not saved")
	check(not back.chop(4, _pine, 60.0, 0.0, 0.0), "and starts again")
	back.load_save({"trees": {"8": [9, 0, 0, 0], "x": "bad"}})
	check_eq(back.state(8), TreeFelling.STANDING, "unknown state skipped")
