extends TestCase
## World rules (11 §7, Q-185): presets from tuning, custom values clamped
## with the default preset as fallback, save meta round-trip.

const ON := WorldRules.ON_DEATH

var _cfg: Dictionary
var _r: WorldRules


func before_each() -> void:
	_cfg = ContentDB.tuning("world_rules")
	_r = WorldRules.new()
	check(_r.setup(_cfg), ", ".join(_r.errors))


func _preset(id: String) -> Dictionary:
	return (_cfg.presets as Dictionary)[id]


func test_starts_at_the_default_and_reads_presets() -> void:
	check_eq(_r.difficulty, str(_cfg.default), "default preset")
	check_eq(_r.presets().size(), (_cfg.presets as Dictionary).size())
	for id in _r.presets():
		check(_r.use_preset(id), id)
		for rule: String in _preset(id):
			check_eq(_r.value(rule), _preset(id)[rule], "%s %s" % [id, rule])
	check(not _r.use_preset("no_such_preset"), "unknown preset refused")
	check(not WorldRules.new().setup({}), "missing tuning refused")


func test_custom_values_are_clamped_with_fallbacks() -> void:
	var drain_range: Array = (_cfg.ranges as Dictionary).drain
	var choices: Array = _cfg.on_death_choices
	_r.use_custom({"drain": 99.0, "cold": -1.0, ON: choices[-1], "nonsense": 3.0})
	check_eq(_r.difficulty, WorldRules.CUSTOM)
	check_eq(_r.mult("drain"), float(drain_range[1]), "too high: clamped to the top")
	check_eq(_r.mult("cold"), float((_cfg.ranges as Dictionary).cold[0]), "too low: the bottom")
	check_eq(_r.on_death(), str(choices[-1]), "chosen on-death")
	check(not _r.custom.has("nonsense"), "unknown rule dropped")
	var standard := _preset(str(_cfg.default))
	check_eq(_r.mult("damage"), float(standard.damage), "missing: the default preset's")
	_r.use_custom({ON: "not_a_choice"})
	check_eq(_r.on_death(), str(standard.on_death), "invalid choice: the default's")


func test_meta_round_trip() -> void:
	_r.use_custom({"wear": 1.25})
	var back := WorldRules.new()
	back.setup(_cfg)
	check(back.load_meta(_r.to_meta()), "custom loaded")
	check_eq([back.difficulty, back.mult("wear")], [WorldRules.CUSTOM, 1.25])
	var last: String = _r.presets()[-1]
	_r.use_preset(last)
	check(back.load_meta(_r.to_meta()), "preset loaded")
	check_eq(back.difficulty, last)
	check(not back.load_meta({"difficulty": "gone"}), "unknown: falls back")
	check_eq(back.difficulty, str(_cfg.default))
	check(not back.load_meta({}), "old save without rules: the default")
