extends TestCase
## Tool swing cycle (14 §2, Q-253): times from the tool or bare hands, one
## hit per swing at the class's hit time, stamina per swing, repeats while
## held, tired swings slower.

var _swing: ToolSwing
var _pick := ItemDef.new()
var _rod := ItemDef.new()
var _berry := ItemDef.new()
var _paid: Array[float] = []
var _hits := 0


func before_each() -> void:
	_swing = ToolSwing.new()
	var cfg := {
		"hit_s": {"mine": 0.5},
		"hands": {"swing_s": 1.0, "hit_s": 0.4, "stamina": 2, "power": 6},
		"reach_m": 2.5,
		"hit_radius_m": 0.15,
		"tired_cycle_mult": 2.0
	}
	check(_swing.setup(cfg), ", ".join(_swing.errors))
	_pick.tool = ItemDef.Tool.new()
	_pick.tool.tool_class = &"mine"
	_pick.tool.swing_s = 1.2
	_pick.tool.stamina = 5.0
	_rod.tool = ItemDef.Tool.new()
	_rod.tool.tool_class = &"fish"
	_paid.clear()
	_hits = 0
	_swing.began.connect(func(s: float) -> void: _paid.append(s))
	_swing.hit.connect(func() -> void: _hits += 1)


## The swing's signals hold lambdas that hold this test: let go of it.
func after_each() -> void:
	_swing = null


func test_setup_reports_missing_keys() -> void:
	var s := ToolSwing.new()
	check(not s.setup({}), "nothing configured")
	check(not s.errors.is_empty(), "errors listed")
	check(not s.can_swing(null), "no swing without setup")


func test_what_swings() -> void:
	check(_swing.can_swing(null), "bare hands")
	check(_swing.can_swing(_pick), "a pick")
	check(not _swing.can_swing(_rod), "a rod has no hit time")
	check(not _swing.can_swing(_berry), "not a tool")
	check(not _swing.start(_berry, false), "not started")
	check(not _swing.busy())


func test_one_hit_at_the_class_time_then_the_end() -> void:
	check(_swing.start(_pick, false), "started")
	check_eq(_paid, [5.0] as Array[float], "the pick's stamina")
	_swing.holding = false
	_swing.tick(0.49, false)
	check_eq(_hits, 0, "before the hit time")
	_swing.tick(0.02, false)
	check_eq(_hits, 1, "at the hit time")
	_swing.tick(0.6, false)
	check_eq(_hits, 1, "one hit per swing")
	check(_swing.busy(), "1.11 s of 1.2")
	_swing.tick(0.1, false)
	check(not _swing.busy(), "released: ends with the cycle")
	check_eq(_paid.size(), 1, "no second swing")


func test_repeats_while_held_and_a_miss_still_costs() -> void:
	_swing.start(null, false)
	for i in 12:  # 3.0 s exactly
		_swing.tick(0.25, false)
	check_eq(_paid, [2.0, 2.0, 2.0, 2.0] as Array[float], "a swing each second, hands stamina")
	check_eq(_hits, 3, "the fourth swing has not reached its hit")
	check(not _swing.start(null, false), "busy: no second start")


func test_tired_swings_take_longer() -> void:
	_swing.start(_pick, true)
	_swing.holding = false
	_swing.tick(0.9, true)
	check_eq(_hits, 0, "tired hit at 1.0 s")
	_swing.tick(0.2, true)
	check_eq(_hits, 1, "hit")
	_swing.tick(1.2, true)
	check(_swing.busy(), "tired cycle 2.4 s")
	_swing.tick(0.2, true)
	check(not _swing.busy(), "ended")


func test_cancel_stops_at_once() -> void:
	_swing.start(_pick, false)
	_swing.cancel()
	_swing.tick(2.0, false)
	check(not _swing.busy(), "stopped")
	check_eq(_hits, 0, "no hit after cancel")


func test_the_motion_draws_back_and_strikes_at_the_hit() -> void:
	check_eq(_swing.motion(), Vector2.ZERO, "still without a swing")
	for tired: bool in [false, true]:
		var mult := 2.0 if tired else 1.0
		_swing.start(_pick, tired)
		_swing.holding = false
		check_eq(_swing.motion(), Vector2.ZERO, "starts from the hold")
		var drawn := 0.5 * mult * float(ToolSwing.SHAPE.draw_share)
		check_near(_swing.motion(drawn).x, 1.0, 1e-4, "drawn back")
		check_near(_swing.motion(drawn).y, 0.0, 1e-4, "not yet striking")
		check_near(_swing.motion(0.5 * mult).y, 1.0, 1e-4, "strikes at the hit time")
		check_near(_swing.motion(0.5 * mult).x, 0.0, 1e-4, "no longer drawn back")
		check_near(_swing.motion(1.2 * mult).length(), 0.0, 1e-4, "back in the hold at the end")
		_swing.tick(0.5 * mult, tired)
		check_near(_swing.motion().y, 1.0, 1e-4, "follows the ticks")
		_swing.cancel()
		check_eq(_swing.motion(), Vector2.ZERO, "no half swing after a cancel")


func test_a_strike_stops_on_the_target_and_a_miss_swings_on() -> void:
	var cfg := {
		"hit_s": {"mine": 0.5},
		"hands": {"swing_s": 1.0, "hit_s": 0.4, "stamina": 2, "power": 6},
		"reach_m": 2.5,
		"hit_radius_m": 0.15,
		"tired_cycle_mult": 2.0,
		"swing": {"draw_share": 0.7, "stop_s": 0.08, "follow": 1.0, "follow_s": 0.2}
	}
	check(_swing.setup(cfg), ", ".join(_swing.errors))
	_swing.start(_pick, false)
	_swing.stopped = true
	check_near(_swing.motion(0.35).x, 1.0, 1e-4, "the draw's share is taken from the data")
	check_near(_swing.motion(0.57).y, 1.0, 1e-4, "rests on what it struck")
	check(_swing.motion(0.75).y < 0.95, "then comes back")
	_swing.stopped = false
	check_near(_swing.motion(0.7).y, 2.0, 1e-3, "a miss goes on past the strike")
	var last := _swing.motion(0.49).y
	for i in range(50, 121):
		var y := _swing.motion(i * 0.01).y
		check(absf(y - last) < 0.14, "no jump at %.2f s" % (i * 0.01))
		last = y
	check_near(last, 0.0, 1e-4, "back in the hold at the end")


func test_strokes_are_counted_while_held() -> void:
	_swing.start(_pick, false)
	check_eq(_swing.stroke, 0, "the first")
	_swing.tick(1.25, false)
	check_eq(_swing.stroke, 1, "the next without a pause")
	_swing.holding = false
	_swing.tick(1.3, false)
	_swing.start(_pick, false)
	check_eq(_swing.stroke, 0, "from the start after a pause")


func test_the_way_back_knows_how_far_the_strike_went() -> void:
	_swing.start(_pick, false)
	_swing.stopped = true
	check_eq(_swing.reached(0.3), 0.0, "still striking")
	check_near(_swing.reached(1.0), 1.0, 1e-5, "from what it struck")
	_swing.cancel()
	check_eq(_swing.reached(1.0), 0.0, "no swing")
