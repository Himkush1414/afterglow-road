extends TestCase
## Minimal HUD fade (18 §4, Q-180).


func _fade() -> HudFade:
	var f := HudFade.new()
	f.idle_s = 6.0
	f.fade_s = 0.5
	return f


func test_fades_after_the_quiet_period() -> void:
	var f := _fade()
	check_eq(f.step([1], 0.0, true), 1.0, "first sight: shown")
	check_eq(f.step([1], 5.9, true), 1.0, "still within the quiet period")
	check_near(f.step([1], 0.35, true), 0.5, 1e-6, "half-way through the fade")
	check_eq(f.step([1], 0.5, true), 0.0, "faded out")


func test_a_change_or_turning_it_off_shows_it() -> void:
	var f := _fade()
	f.step([1], 0.0, true)
	f.step([1], 7.0, true)
	check_eq(f.step([2], 0.1, true), 1.0, "a change shows it at once")
	f.step([2], 7.0, true)
	check_eq(f.step([2], 0.1, false), 1.0, "off: always shown")
	check_eq(f.step([2], 60.0, false), 1.0, "off: never fades")


func test_never_fades_until_configured() -> void:
	var f := HudFade.new()
	f.configure({})
	f.step([1], 0.0, true)
	check_eq(f.step([1], 600.0, true), 1.0, "no timing: stays")
