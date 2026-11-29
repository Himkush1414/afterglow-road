extends TestCase
## Throw, drop and impact rules (12 §3, 07 §3.3): T-12-5 and the rest.


func _cfg() -> Dictionary:
	return ContentDB.tuning("handling")


func test_config_complete() -> void:
	check(HandlingRules.missing(_cfg()).is_empty(), ", ".join(HandlingRules.missing(_cfg())))
	check(not HandlingRules.missing({}).is_empty(), "empty config reported")


func test_t_12_5_release_speeds() -> void:
	var cfg := _cfg()
	var full := float(cfg.throw_full_s)
	check_near(HandlingRules.throw_speed(full, 1.0, cfg), 14.0, 0.5, "1 kg stone at full hold")
	check_near(HandlingRules.throw_speed(full, 5.0, cfg), 5.6, 0.5, "5 kg chair at full hold")
	check_near(HandlingRules.throw_speed(0.0, 1.0, cfg), 4.0, 1e-6, "no hold: minimum")
	check_near(HandlingRules.throw_speed(full * 3.0, 1.0, cfg), 14.0, 1e-6, "capped at full")
	check_near(HandlingRules.throw_speed(full, 100.0, cfg), 14.0 * 0.3, 1e-6, "mass factor floor")


func test_direction_drop_and_impact() -> void:
	var cfg := _cfg()
	var dir := HandlingRules.throw_direction(Vector3.FORWARD, cfg)
	check_near(rad_to_deg(asin(dir.y)), float(cfg.throw_up_deg), 1e-3, "raised by the throw angle")
	check(dir.z < 0.0, "still forward")
	var start := HandlingRules.drop_start(Vector3(1, 1.3, 2), Vector3(0, -0.8, -0.6), cfg)
	check(
		(start[0] as Vector3).is_equal_approx(Vector3(1, 1.3, 2 - float(cfg.drop_ahead_m))),
		"ahead of the chest, level: %s" % start[0]
	)
	check((start[1] as Vector3).is_equal_approx(Vector3(0, 0, -float(cfg.drop_ms))), "speed")
	check_near(HandlingRules.impact_energy(2.0, 10.0), 100.0, 1e-6, "½mv²")
	check_near(HandlingRules.impact_damage(100.0, cfg), 20.0, 1e-6, "E/5")
	check_eq(HandlingRules.impact_sound(0.5, cfg), HandlingRules.Sound.NONE, "below soft")
	check_eq(HandlingRules.impact_sound(5.0, cfg), HandlingRules.Sound.SOFT, "soft")
	check_eq(HandlingRules.impact_sound(20.0, cfg), HandlingRules.Sound.MEDIUM, "medium")
	check_eq(HandlingRules.impact_sound(50.0, cfg), HandlingRules.Sound.HARD, "hard")
