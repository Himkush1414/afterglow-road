extends TestCase
## Vitals core (13 §2, §3, §12, Q-169, T-13-1, T-13-4): start values, drain
## times and their modifiers, damage while a need is empty, regeneration
## above the thresholds, sub-steps, and the world-rule multipliers.
## Expectations come from the "vitals" tuning group.

var _cfg := {}
var _v: Vitals


func before_each() -> void:
	_cfg = ContentDB.tuning("vitals")
	_v = Vitals.new()
	check(_v.setup(_cfg), ", ".join(_v.errors))


## Every need comfortably above its thresholds, health below the top.
func _comfortable() -> void:
	var top := float(_cfg.max)
	for need in Vitals.NEEDS:
		_v.set(need, top)
	_v.health = top / 2.0


func _gmin(gh: float) -> float:
	return gh * Vitals.GMIN_PER_GH


func test_setup_needs_every_key_and_takes_the_start_values() -> void:
	for v in Vitals.VALUES:
		check_near(_v.get(v), float(_cfg.start[v]), 1e-6, "start " + v)
	var broken := _cfg.duplicate(true)
	broken.erase("thirst_per_gh")
	(broken.zero_hp_per_gh as Dictionary).erase("rest")
	var v := Vitals.new()
	check(not v.setup(broken), "incomplete group refused")
	check(v.errors.has("vitals: missing thirst_per_gh"), "names the key")
	check(v.errors.has("vitals: missing zero_hp_per_gh.rest"), "names the need")


func test_idle_drain_empties_hunger_and_thirst_on_time() -> void:  # T-13-1
	var top := float(_cfg.max)
	_comfortable()
	var hunger_gh := top / float(_cfg.hunger_per_gh)
	var thirst_gh := top / float(_cfg.thirst_per_gh)
	_v.advance(_gmin(thirst_gh - 0.2))
	check(_v.thirst > 0.0, "thirst not empty 0.2 gh early")
	_v.advance(_gmin(0.4))
	check_near(_v.thirst, 0.0, 1e-6, "thirst empty 0.2 gh late")
	var hunger_left := top - float(_cfg.hunger_per_gh) * (thirst_gh + 0.2)
	check_near(_v.hunger, maxf(hunger_left, 0.0), 1e-3, "hunger on its own rate")
	_comfortable()
	_v.advance(_gmin(hunger_gh - 1.0))
	check(_v.hunger > 0.0, "hunger not empty 1 gh early")
	_v.advance(_gmin(2.0))
	check_near(_v.hunger, 0.0, 1e-6, "hunger empty 1 gh late")


func test_sprinting_doubles_and_working_and_sleep_scale_the_drain() -> void:
	var top := float(_cfg.max)
	var cases := [
		["sprinting", float(_cfg.drain_sprinting_mult)],
		["working", float(_cfg.drain_working_mult)],
		["asleep", float(_cfg.drain_asleep_mult)],
	]
	for c: Array in cases:
		_comfortable()
		_v.sprinting = c[0] == "sprinting"
		_v.working = c[0] == "working"
		_v.asleep = c[0] == "asleep"
		_v.advance(_gmin(1.0))
		var m: float = c[1]
		check_near(top - _v.hunger, float(_cfg.hunger_per_gh) * m, 1e-4, c[0] + ": hunger")
		check_near(top - _v.thirst, float(_cfg.thirst_per_gh) * m, 1e-4, c[0] + ": thirst")
		var rest_drop := 0.0 if c[0] == "asleep" else float(_cfg.rest_per_gh)
		check_near(top - _v.rest, rest_drop, 1e-4, c[0] + ": rest drains only awake")
	_comfortable()
	_v.asleep = false
	_v.sprinting = true
	_v.working = true
	var both := float(_cfg.drain_sprinting_mult) * float(_cfg.drain_working_mult)
	check_near(_v.drain_factor(), both, 1e-6, "sprinting and working multiply")
	_v.asleep = true
	check_near(_v.drain_factor(), float(_cfg.drain_asleep_mult), 1e-6, "asleep replaces both")


func test_cold_speeds_up_hunger_only() -> void:
	var top := float(_cfg.max)
	_comfortable()
	_v.warmth = float(_cfg.cold_below) - 1.0
	_v.advance(_gmin(1.0))
	var cold := float(_cfg.hunger_per_gh) * float(_cfg.cold_hunger_mult)
	check_near(top - _v.hunger, cold, 1e-4, "hunger times the cold multiplier")
	check_near(top - _v.thirst, float(_cfg.thirst_per_gh), 1e-4, "thirst unchanged")


func test_empty_needs_cost_health() -> void:  # T-13-4
	var top := float(_cfg.max)
	for need in Vitals.NEEDS:
		_comfortable()
		_v.health = top
		_v.set(need, 0.0)
		var gh := 2.0 if need == "thirst" else 1.0
		_v.advance(_gmin(gh))
		var cost := float(_cfg.zero_hp_per_gh[need]) * gh
		check_near(top - _v.health, cost, 1e-3, need + " at 0 for %s gh" % gh)
	_comfortable()
	_v.health = 1.0
	_v.thirst = 0.0
	_v.advance(_gmin(10.0))
	check_eq(_v.health, 0.0, "health stops at 0")


func test_regeneration_needs_every_need_above_its_threshold() -> void:
	_comfortable()
	var before := _v.health
	_v.advance(_gmin(1.0))
	var regen := float(_cfg.regen_hp_per_gh)
	check_near(_v.health - before, regen, 1e-4, "regenerates awake")
	_comfortable()
	_v.asleep = true
	before = _v.health
	_v.advance(_gmin(1.0))
	check_near(_v.health - before, regen * float(_cfg.regen_asleep_mult), 1e-4, "faster asleep")
	for need in Vitals.NEEDS:
		_comfortable()
		_v.set(need, float(_cfg.regen_above[need]))
		check_near(_v.health_rate(), 0.0, 1e-6, need + " on its threshold: no regeneration")
	_comfortable()
	_v.health = float(_cfg.max)
	check_near(_v.health_rate(), 0.0, 1e-6, "full health: no regeneration")


func test_one_long_advance_equals_many_short_ones() -> void:
	var a := Vitals.new()
	var b := Vitals.new()
	check(a.setup(_cfg) and b.setup(_cfg), "set up")
	for v: Vitals in [a, b]:
		v.hunger = float(_cfg.hunger_per_gh) * 1.1  # empties inside a sub-step
		v.working = true
	var total := 20.0 * float(_cfg.step_gmin)
	a.advance(total)
	for i in 20:
		b.advance(float(_cfg.step_gmin))
	for v in Vitals.VALUES:
		check_near(a.get(v), b.get(v), 1e-6, "same " + v)
	check_eq(a.hunger, 0.0, "hunger emptied on the way")


func test_world_rules_scale_drain_and_damage() -> void:
	var top := float(_cfg.max)
	_comfortable()
	_v.drain_mult = 2.0
	_v.advance(_gmin(1.0))
	check_near(top - _v.hunger, float(_cfg.hunger_per_gh) * 2.0, 1e-4, "hunger drain scaled")
	check_near(top - _v.rest, float(_cfg.rest_per_gh), 1e-4, "rest drain not scaled")
	_comfortable()
	_v.health = top
	_v.drain_mult = 1.0
	_v.damage_mult = 0.5
	_v.warmth = 0.0
	_v.advance(_gmin(1.0))
	check_near(top - _v.health, float(_cfg.zero_hp_per_gh.warmth) * 0.5, 1e-3, "damage scaled")


func test_hurt_takes_scaled_damage_and_stops_at_zero() -> void:
	var top := float(_cfg.max)
	_v.health = top
	_v.damage_mult = 0.5
	_v.hurt(10.0)
	check_near(_v.health, top - 5.0, 1e-6, "half the damage")
	_v.hurt(top * 4.0)
	check_eq(_v.health, 0.0, "not below 0")


func test_run_to_follows_the_clock_but_not_backwards() -> void:
	var top := float(_cfg.max)
	_comfortable()
	_v.run_to(600.0)
	check_near(_v.hunger, top, 1e-6, "the first call only takes the time")
	_v.run_to(600.0 + Vitals.GMIN_PER_GH)
	check_near(top - _v.hunger, float(_cfg.hunger_per_gh), 1e-4, "one game hour")
	var hunger := _v.hunger
	_v.run_to(100.0)  # a load moved the clock back
	check_near(_v.hunger, hunger, 1e-6, "no drain backwards")
	_v.run_to(100.0 + Vitals.GMIN_PER_GH)
	check_near(hunger - _v.hunger, float(_cfg.hunger_per_gh), 1e-4, "runs on from there")


func test_save_round_trip_clamps_and_keeps_missing_values() -> void:
	var top := float(_cfg.max)
	_v.health = top / 3.0
	_v.wetness = 0.25
	var saved := _v.to_save()
	check_eq(saved.keys().size(), Vitals.VALUES.size(), "every value saved")
	var w := Vitals.new()
	check(w.setup(_cfg), "set up")
	w.load_save(saved)
	check_eq(w.to_save(), saved, "restored")
	w.load_save({"health": top * 2.0, "wetness": -1, "thirst": "bad"})
	check_near(w.health, top, 1e-6, "clamped to the top")
	check_near(w.wetness, 0.0, 1e-6, "wetness clamped to 0..1")
	check_near(w.thirst, float(saved.thirst), 1e-6, "not a number: kept")
	w.load_save({})
	check_near(w.hunger, float(saved.hunger), 1e-6, "missing: kept")


func test_add_stays_within_the_range() -> void:
	var top := float(_cfg.max)
	_v.thirst = top - 5.0
	_v.add("thirst", 20.0)
	check_near(_v.thirst, top, 1e-6, "no overfill")
	_v.add("hunger", -top * 2.0)
	check_eq(_v.hunger, 0.0, "not below 0")


## A thermal model and calm, dry conditions at the warmest hour.
func _with_climate() -> Thermal:
	var th := Thermal.new()
	check(th.setup(ContentDB.tuning("thermal")), ", ".join(th.errors))
	_v.thermal = th
	_v.climate = Thermal.Conditions.new()
	_v.climate.hours = float(ContentDB.tuning("thermal").peak_hour)
	return th


func test_no_thermal_model_no_warmth_or_wetness_change() -> void:
	var warmth := _v.warmth
	var wetness := _v.wetness
	_v.rain_on = 1.0
	_v.advance(_gmin(1.0))
	check_near(_v.warmth, warmth, 1e-6, "warmth kept")
	check_near(_v.wetness, wetness, 1e-6, "wetness kept")


func test_warmth_follows_the_clamped_rate_and_cold() -> void:
	var top := float(ContentDB.tuning("thermal").warmth_max_pgh)
	_with_climate()
	_v.climate.garment_c = 1e4  # far above comfort: the rate is at its cap
	_v.warmth = 0.0
	_v.advance(_gmin(1.0))
	check_near(_v.warmth, top, 1e-4, "gain at the cap")
	_v.climate.garment_c = -1e4
	_v.warmth = float(_cfg.max)
	_v.cold_mult = 1.5
	_v.advance(_gmin(1.0))
	check_near(float(_cfg.max) - _v.warmth, top * 1.5, 1e-4, "loss at the cap, times the cold")
	check(_v.felt_c < 0.0, "felt temperature recorded")


func test_wet_feels_colder() -> void:
	var th := _with_climate()
	_v.climate.wetness = 0.0
	_v.climate.garment_c = float(ContentDB.tuning("thermal").comfort_c) - th.felt_c(_v.climate)
	var dry := Vitals.new()
	check(dry.setup(_cfg), "set up")
	dry.thermal = th
	dry.climate = Thermal.Conditions.new()
	dry.climate.hours = _v.climate.hours
	dry.climate.garment_c = _v.climate.garment_c
	for v: Vitals in [_v, dry]:
		v.warmth = float(_cfg.max) / 2.0
	_v.wetness = 1.0
	dry.wetness = 0.0
	_v.advance(float(_cfg.step_gmin))  # one sub-step
	dry.advance(float(_cfg.step_gmin))
	check_near(dry.warmth, float(_cfg.max) / 2.0, 1e-4, "dry at comfort: no change")
	check(_v.warmth < dry.warmth, "wet: colder")


func test_rain_wets_and_drying_dries_in_steps() -> void:
	var cfg := ContentDB.tuning("thermal")
	_with_climate()
	_v.climate.garment_c = 0.0
	_v.wetness = 0.0
	_v.rain_on = 1.0
	_v.advance(float(cfg.rain_soak_gmin) / 2.0)
	check_near(_v.wetness, 0.5, 1e-4, "half soaked")
	_v.rain_on = 0.0
	_v.dry_mult = 2.0
	_v.advance(float(cfg.dry_gmin) / 4.0)
	check_near(_v.wetness, 0.0, 1e-4, "dried twice as fast")


func test_the_climate_clock_moves_with_the_steps() -> void:
	_with_climate()
	_v.climate.hours = 23.5
	_v.advance(_gmin(1.5))
	check_near(_v.climate.hours, 1.0, 1e-4, "past midnight")


func test_status_effects_act_on_drain_and_health() -> void:
	var fx := StatusEffects.new()
	check(fx.setup(ContentDB.tuning("effects")), ", ".join(fx.errors))
	var defs: Dictionary = ContentDB.tuning("effects").defs
	var sick := ""
	var heal := ""
	for id: String in defs:
		if (defs[id] as Dictionary).has("thirst_drain_mult"):
			sick = id
		if (defs[id] as Dictionary).has("heal_hp"):
			heal = id
	var top := float(_cfg.max)
	_comfortable()
	_v.hunger = float(_cfg.regen_above.hunger)  # no regeneration in the way
	_v.health = top
	_v.effects = fx
	_v.run_to(0.0)
	fx.apply(sick, 0.0, 600.0)
	_v.run_to(_gmin(1.0))
	var d: Dictionary = defs[sick]
	var drain := float(_cfg.thirst_per_gh) * float(d.thirst_drain_mult)
	check_near(top - _v.thirst, drain, 1e-4, "thirst drains faster")
	check_near(top - _v.health, float(d.get("hp_per_gh", 0.0)), 1e-4, "health lost per hour")
	fx.remove(sick)
	_comfortable()
	_v.hunger = float(_cfg.regen_above.hunger)  # no regeneration in the way
	_v.health = top / 2.0
	fx.start(heal, _gmin(1.0), _v.gmin_real_s)
	_v.run_to(_gmin(3.0))
	check_near(_v.health, top / 2.0 + float(defs[heal].heal_hp), 1e-3, "heals its amount")


func test_rest_rises_asleep_by_the_sleep_quality() -> void:
	var top := float(_cfg.max)
	var per_gh := float(_cfg.rest_asleep_per_gh)
	_comfortable()
	_v.rest = 0.0
	_v.asleep = true
	_v.sleep_quality = 0.5
	_v.advance(_gmin(2.0))
	check_near(_v.rest, per_gh * 0.5 * 2.0, 1e-4, "half quality, 2 gh")
	_comfortable()
	_v.rest = 0.0
	_v.sleep_quality = 1.0
	_v.advance(_gmin(8.0))
	check_near(_v.rest, minf(per_gh * 8.0, top), 1e-4, "8 gh: capped at the maximum")
	var m := float(_cfg.drain_asleep_mult)
	check_near(top - _v.hunger, float(_cfg.hunger_per_gh) * m * 8.0, 1e-3, "hunger over 8 gh")
	check_near(top - _v.thirst, float(_cfg.thirst_per_gh) * m * 8.0, 1e-3, "thirst over 8 gh")
