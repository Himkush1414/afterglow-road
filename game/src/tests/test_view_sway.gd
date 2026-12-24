extends TestCase
## Held things against the view: lag, steps, breath, and still when asked.

const CFG := {
	"rate": 12.0,
	"lag_s": 0.03,
	"lag_m_per_rad": 0.2,
	"bob_m": [0.008, 0.01],
	"full_ms": 4.0,
	"stride_m": 1.5,
	"fall_m_per_ms": 0.01,
	"fall_max_m": 0.04,
	"breath_m": 0.002,
	"breath_s": 4.0
}


func _sway(cfg := CFG) -> ViewSway:
	var s := ViewSway.new()
	s.setup(cfg)
	s.advance(0.016, 0.0, 0.0, Vector3.ZERO, true)
	return s


func test_nothing_without_numbers() -> void:
	var s := _sway({})
	check_eq(s.advance(0.1, 1.0, 1.0, Vector3.ONE, true), Transform3D.IDENTITY)


func test_things_lag_behind_a_turn_and_catch_up() -> void:
	var s := _sway()
	var yaw := 0.0
	var at := Transform3D.IDENTITY
	for i in 20:
		yaw += 0.05  # to the left
		at = s.advance(0.016, yaw, 0.0, Vector3.ZERO, true)
	check(at.origin.x > 0.005, "left on the right: %.4f" % at.origin.x)
	for i in 60:
		at = s.advance(0.016, yaw, 0.0, Vector3.ZERO, true)
	check(absf(at.origin.x) < 1e-4, "caught up")


func test_a_jump_over_the_half_turn_is_small() -> void:
	var s := _sway()
	s.advance(0.016, PI - 0.01, 0.0, Vector3.ZERO, true)
	for i in 60:
		s.advance(0.016, PI - 0.01, 0.0, Vector3.ZERO, true)
	var at := s.advance(0.016, -PI + 0.01, 0.0, Vector3.ZERO, true)
	check(at.origin.length() < 0.005, "%.4f" % at.origin.length())


func test_steps_stay_within_their_size() -> void:
	var s := _sway()
	var far := 0.0
	for i in 200:
		far = maxf(far, absf(s.advance(0.016, 0.0, 0.0, Vector3(0, 0, -4), true).origin.x))
	check(far > 0.007 and far <= 0.008 + 1e-5, "%.4f" % far)


func test_reduced_motion_leaves_only_the_breath() -> void:
	var before: Variant = Settings.get_value("access", "reduce_motion")
	Settings.set_value("access", "reduce_motion", true)
	var s := _sway()
	var far := 0.0
	for i in 100:
		var at := s.advance(0.016, i * 0.05, 0.0, Vector3(0, 3, -4), i % 2 == 0)
		far = maxf(far, at.origin.length())
	Settings.set_value("access", "reduce_motion", before)
	check(far <= 0.002 + 1e-5, "%.4f" % far)


func test_a_foot_comes_down_twice_a_stride() -> void:
	var cfg := CFG.duplicate(true)
	cfg.stride_m = 1.0
	cfg.stride_per_ms = 0.5
	var s := _sway(cfg)
	var feet: Array[float] = []
	s.foot_down.connect(func(speed: float) -> void: feet.append(speed))
	for i in 600:  # ten seconds at 2 m/s: 20 m in strides of 2 m
		s.advance(1.0 / 60.0, 0.0, 0.0, Vector3(0, 0, -2), true)
	check(absi(feet.size() - 20) <= 1, "%d steps in 20 m" % feet.size())
	check_near(feet[0], 2.0, 1e-4)
	feet.clear()
	for i in 120:
		s.advance(1.0 / 60.0, 0.0, 0.0, Vector3(0, 0, -2), false)
		s.advance(1.0 / 60.0, 0.0, 0.0, Vector3.ZERO, true)
	check(feet.is_empty(), "none in the air or standing")
