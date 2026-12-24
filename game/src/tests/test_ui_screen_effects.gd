extends TestCase
## Vitals screen effects (13 §3, Q-178): amounts from the "screen_fx" tuning
## group; hidden when every vital is fine.

var _cfg: Dictionary
var _fx: ScreenEffects
var _v: Vitals


func before_each() -> void:
	_cfg = ContentDB.tuning("screen_fx")
	_fx = ScreenEffects.new()
	check(_fx.setup(_cfg), "screen_fx tuning")
	tree.root.add_child(_fx)
	_v = Vitals.new()
	_v.setup(ContentDB.tuning("vitals"))
	for need in Vitals.NEEDS:
		_v.set(need, 100.0)
	_v.health = 100.0


func after_each() -> void:
	_fx.free()


func test_rules() -> void:
	var below := float(_cfg.thirst_below)
	check_eq(ScreenEffects.desat_of(below, _cfg), 0.0, "at the threshold: none")
	check_near(ScreenEffects.desat_of(below * 0.5, _cfg), float(_cfg.desat_max) * 0.5, 1e-6, "half")
	check_near(ScreenEffects.desat_of(0.0, _cfg), float(_cfg.desat_max), 1e-6, "full at 0")
	var lasts := float(_cfg.blink_s)
	check_near(ScreenEffects.blink_of(lasts * 0.5, _cfg), float(_cfg.blink_max), 1e-6, "mid-blink")
	check_eq(ScreenEffects.blink_of(lasts * 1.01, _cfg), 0.0, "eyes open between blinks")
	var every := float(_cfg.blink_every_s)
	check_near(
		ScreenEffects.blink_of(every + lasts * 0.5, _cfg), float(_cfg.blink_max), 1e-6, "repeats"
	)
	var hz := float(_cfg.pulse_hz)
	check_near(ScreenEffects.pulse_of(0.0, _cfg), float(_cfg.pulse_min), 1e-6, "pulse low")
	check_near(ScreenEffects.pulse_of(0.5 / hz, _cfg), float(_cfg.pulse_max), 1e-6, "pulse high")


func test_follows_the_vitals() -> void:
	_fx.show_vitals(_v, 0.1)
	check(not _fx.visible, "all fine: hidden")
	check_eq([_fx.desat, _fx.dark, _fx.red], [0.0, 0.0, 0.0])
	_v.thirst = 0.0
	_v.health = float(_cfg.health_below) - 1.0
	_fx.show_vitals(_v, 0.1)
	check(_fx.visible and _fx.desat > 0.0 and _fx.red > 0.0, "thirst and health effects on")
	_v.rest = float(_cfg.rest_below) - 1.0
	_v.asleep = true
	_fx.show_vitals(_v, float(_cfg.blink_every_s) - 0.2 + float(_cfg.blink_s) * 0.5)
	check_eq(_fx.dark, 0.0, "no blink while asleep")
	_v.asleep = false
	_fx.show_vitals(_v, float(_cfg.blink_every_s))
	check(_fx.dark > 0.0, "low rest blinks")
	for need in Vitals.NEEDS:
		_v.set(need, 100.0)
	_v.health = 100.0
	_fx.show_vitals(_v, 0.1)
	check(not _fx.visible, "recovered: hidden")


func test_haze_comes_and_goes_slowly() -> void:
	_fx.haze_to = 1.0
	_fx.show_vitals(_v, 0.5)
	check_near(_fx.haze, ScreenEffects.HAZE_PER_S * 0.5, 1e-5, "thickens")
	check(_fx.visible, "shown")
	_fx.haze_to = 0.0
	_fx.show_vitals(_v, 5.0)
	check_eq([_fx.haze, _fx.visible], [0.0, false], "gone, and the screen copy with it")
