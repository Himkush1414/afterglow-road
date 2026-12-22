extends TestCase
## Tree felling states (06 §A5, §A7, §A12; Q-255): damage, fall direction,
## landing, limbing shares, stump, tapping cooldown, save.

var _f: TreeFelling
var _pine := TreeDef.new()
var _young := TreeDef.new()


func before_each() -> void:
	_f = TreeFelling.new()
	check(_f.setup({"limb_hits_per_log": 2, "fall_wind_deg": 20, "fall_wind_ref_ms": 20}), "setup")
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
	check(not f.setup({"limb_hits_per_log": 2}), "keys missing")
	check_eq(f.errors.size(), 2)


## T-06-2 (state part): a mature pine (120 HP) falls on the 12th hit of a
## power-10 axe; its crown gives exactly 6 sticks, 8 limbing hits 4 logs; a
## stump remains and survives save and load.
func test_t_06_2_twelve_hits_four_logs_six_sticks_a_stump() -> void:
	var hits := 0
	while _f.state(7) == TreeFelling.STANDING and hits < 50:
		hits += 1
		_f.chop(7, _pine, 10.0, 0.5, 100.0)
	check_eq(hits, 12, "hits to fell")
	check_eq(_f.state(7), TreeFelling.FALLING)
	check_eq(_f.landed(7, _pine), {"poles": 0, "sticks": 6}, "6 sticks from the crown")
	check_eq(_f.landed(7, _pine), {}, "once")
	check_eq([_f.state(7), _f.logs_left(7)], [TreeFelling.FELLED, 4])
	var logs := 0
	var extras: Array = []
	for i in 8:
		var r := _f.limb(7, _pine)
		if r.is_empty():
			continue
		logs += int(r.logs)
		extras.append((r.extras as Array).size())
	check_eq(logs, 4, "4 logs")
	check_eq(extras, [1, 0, 0, 0], "extras with the first log")
	check_eq(_f.state(7), TreeFelling.STUMP)
	check(_f.limb(7, _pine).is_empty(), "a stump gives nothing")
	var back := TreeFelling.new()
	back.setup({"limb_hits_per_log": 2, "fall_wind_deg": 20, "fall_wind_ref_ms": 20})
	back.load_save(JSON.parse_string(JSON.stringify(_f.to_save())))
	check_eq(back.state(7), TreeFelling.STUMP, "the stump after save and load")
	check_near(back.fall_yaw(7), 0.5, 1e-6, "fall yaw kept")


func test_damage_adds_up_and_odd_hits_wait() -> void:
	check(not _f.chop(1, _pine, 100.0, 0.0, 0.0), "100 of 120")
	check(_f.chop(1, _pine, 25.0, 0.0, 0.0), "felled by the next")
	check(not _f.chop(1, _pine, 25.0, 0.0, 0.0), "no second fall")
	check(not _f.chop(2, _pine, 0.0, 0.0, 0.0), "0 power does nothing")
	_f.chop(3, _pine, 200.0, 0.0, 0.0)
	_f.landed(3, _pine)
	check(_f.limb(3, _pine).is_empty(), "first limbing hit: nothing yet")
	check(not _f.limb(3, _pine).is_empty(), "second: a log")


func test_the_life_left_falls_with_every_hit() -> void:
	check_near(_f.life(3, _pine), 1.0, 1e-6, "untouched")
	_f.chop(3, _pine, 30.0, 0.0, 0.0)
	check_near(_f.life(3, _pine), 0.75, 1e-6, "30 of 120 gone")
	_f.chop(3, _pine, 200.0, 0.0, 0.0)
	_f.landed(3, _pine)
	check_near(_f.life(3, _pine), 1.0, 1e-6, "a whole trunk to limb")
	_f.limb(3, _pine)
	check_near(_f.life(3, _pine), 7.0 / 8.0, 1e-6, "one of 8 hits")
	for _i in 7:
		_f.limb(3, _pine)
	check_near(_f.life(3, _pine), 0.0, 1e-6, "none left")


func test_young_trees_land_as_poles_and_sticks() -> void:
	_f.chop(5, _young, 40.0, 0.0, 0.0)
	check_eq(_f.landed(5, _young), {"poles": 2, "sticks": 4})
	check_eq(_f.state(5), TreeFelling.REMOVED)
	check(_f.limb(5, _young).is_empty(), "nothing to limb")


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


func test_save_keeps_states_and_cooldowns_and_a_fall_loads_felled() -> void:
	_f.chop(1, _pine, 200.0, 1.0, 50.0)  # falling
	_f.chop(2, _young, 40.0, 0.0, 0.0)
	_f.landed(2, _young)
	_f.tap(3, _pine, &"cut", 10.0)
	_f.chop(4, _pine, 60.0, 0.0, 0.0)  # damaged only: not saved
	var d := _f.to_save()
	var back := TreeFelling.new()
	back.setup({"limb_hits_per_log": 2, "fall_wind_deg": 20, "fall_wind_ref_ms": 20})
	back.load_save(JSON.parse_string(JSON.stringify(d)))
	check_eq(back.state(1), TreeFelling.FELLED, "a fall loads felled")
	check_eq(back.logs_left(1), 4)
	check_eq(back.state(2), TreeFelling.REMOVED)
	check_near(back.tap_ready_gmin(3), 10.0 + 6.0 * 1440.0, 1e-6, "cooldown kept")
	check_eq(back.state(4), TreeFelling.STANDING, "partial damage is not saved")
	check(not back.chop(4, _pine, 60.0, 0.0, 0.0), "and starts again")
	back.load_save({"trees": {"8": [9, 0, 0, 0], "x": "bad"}})
	check_eq(back.state(8), TreeFelling.STANDING, "unknown state skipped")
