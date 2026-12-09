extends TestCase
## Status effects (13 §5, Q-171): timed instances on game minutes, reset on
## re-application, expiry, seeded independent rolls, save round trip.

var _fx: StatusEffects


func before_each() -> void:
	_fx = StatusEffects.new()
	check(_fx.setup(ContentDB.tuning("effects")), ", ".join(_fx.errors))


func test_setup_needs_its_keys() -> void:
	var fx := StatusEffects.new()
	check(not fx.setup({}), "refused")
	check(fx.errors.has("effects: missing roll_key"), "names the key")


func test_instances_run_on_game_minutes_and_reset() -> void:
	_fx.apply("a", 100.0, 60.0)
	check(_fx.is_active("a", 100.0), "active at once")
	check(_fx.is_active("a", 159.0), "still active")
	check(not _fx.is_active("a", 160.0), "ended")
	check_near(_fx.left_gmin("a", 130.0), 30.0, 1e-6, "time left")
	_fx.apply("a", 150.0, 60.0)
	check(_fx.is_active("a", 200.0), "re-applied: the timer restarts")
	_fx.apply("b", 150.0, 5.0)
	check_eq(_fx.active(152.0), ["a", "b"] as Array[String], "both, sorted")
	_fx.expire(156.0)
	check_eq(_fx.to_save().size(), 1, "expired instance dropped")
	_fx.remove("a")
	check_eq(_fx.active(156.0), [] as Array[String], "removed")
	check_eq(_fx.left_gmin("a", 156.0), 0.0, "none left")


## Rolls depend on the world and save seeds: fixed here, restored after.
func test_seeded_rolls_hit_at_their_chance() -> void:
	var seeds := [Rng.world_seed, Rng.save_seed]
	Rng.world_seed = 1
	Rng.save_seed = 2
	var chance := 0.4
	var hits := 0
	for i in 1000:
		if _fx.roll(chance):
			hits += 1
	check_eq(_fx.rolls, 1000, "every roll counted")
	# 1,000 rolls: one standard deviation is about 0.016; allow four.
	check_near(hits / 1000.0, chance, 0.06, "rate near the chance")
	var again := StatusEffects.new()
	again.setup(ContentDB.tuning("effects"))
	var same := 0
	for i in 1000:
		if again.roll(chance):
			same += 1
	check_eq(same, hits, "the same seed gives the same rolls")
	check(not _fx.roll(0.0), "chance 0 never hits")
	check(_fx.roll(1.0), "chance 1 always hits")
	Rng.world_seed = seeds[0]
	Rng.save_seed = seeds[1]


func test_save_round_trip() -> void:
	_fx.apply("b", 10.0, 5.0)
	_fx.apply("a", 10.0, 50.0)
	_fx.roll(0.5)
	var saved := _fx.to_save()
	check_eq(saved, [{"id": "a", "ends_gmin": 60.0}, {"id": "b", "ends_gmin": 15.0}], "sorted")
	var other := StatusEffects.new()
	other.setup(ContentDB.tuning("effects"))
	other.load_save(saved, _fx.rolls)
	check_eq(other.to_save(), saved, "instances restored")
	check_eq(other.rolls, 1, "roll counter restored")
	other.load_save([{"id": 3}, "x", {"id": "c", "ends_gmin": 9}], null)
	check_eq(other.to_save(), [{"id": "c", "ends_gmin": 9.0}], "malformed entries skipped")
	check_eq(other.rolls, 0, "no counter: 0")


## The first definition id that has `field`, or "".
func _with(field: String) -> String:
	var defs: Dictionary = ContentDB.tuning("effects").defs
	for id: String in defs:
		if (defs[id] as Dictionary).has(field):
			return id
	return ""


func test_durations_from_the_definitions() -> void:
	var defs: Dictionary = ContentDB.tuning("effects").defs
	for id: String in defs:
		var d: Dictionary = defs[id]
		var want := (
			float(d.duration_gh) * 60.0 if d.has("duration_gh") else float(d.duration_s) / 2.0
		)
		check_near(_fx.duration_gmin(id, 2.0), want, 1e-6, id)
	check_eq(_fx.duration_gmin("no_such_effect", 2.0), 0.0, "unknown")
	var id := _with("duration_gh")
	_fx.start(id, 10.0, 2.0)
	check_near(_fx.left_gmin(id, 10.0), _fx.duration_gmin(id, 2.0), 1e-6, "start uses it")


func test_rates_are_prorated_and_a_heal_adds_its_amount() -> void:
	var defs: Dictionary = ContentDB.tuning("effects").defs
	check_eq(_fx.rates(0.0, 5.0, 2.0), {"thirst_mult": 1.0, "damage_pgh": 0.0, "heal_pgh": 0.0})
	var sick := _with("thirst_drain_mult")
	var d: Dictionary = defs[sick]
	_fx.apply(sick, 0.0, 2.5)  # covers half of a 5-minute step
	var r := _fx.rates(0.0, 5.0, 2.0)
	var half_mult := 1.0 + (float(d.thirst_drain_mult) - 1.0) / 2.0
	check_near(float(r.thirst_mult), half_mult, 1e-6, "drain multiplier, half the step")
	check_near(float(r.damage_pgh), float(d.get("hp_per_gh", 0.0)) / 2.0, 1e-6, "damage, half")
	_fx.remove(sick)
	var heal := _with("heal_hp")
	_fx.start(heal, 0.0, 2.0)
	var lasts := _fx.duration_gmin(heal, 2.0)
	var total := 0.0
	var t := 0.0
	while t < lasts + 10.0:
		total += float(_fx.rates(t, 1.5, 2.0).heal_pgh) * 1.5 / 60.0
		t += 1.5
	check_near(total, float(defs[heal].heal_hp), 1e-4, "the whole amount, no more")
	_fx.remove(heal)
	var smoke := _with("hp_per_real_s")
	_fx.apply(smoke, 0.0, 100.0)
	var per_gh := float(defs[smoke].hp_per_real_s) * 2.0 * 60.0
	check_near(float(_fx.rates(0.0, 5.0, 2.0).damage_pgh), per_gh, 1e-6, "real-second damage")
