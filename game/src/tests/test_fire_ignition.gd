extends TestCase
## Lighting (09 §3.2) with made-up numbers: chance modifiers in order, the
## clamp, hold time in wind; light attempts are seeded per fire and attempt,
## lose the tinder by chance, count attempts and save them.

const CFG := {
	"igniters":
	{
		"spark": {"hold_s": 3.0, "chance": 60.0, "wind_points": 2.0, "stamina": 5.0},
		"flame": {"hold_s": 1.0, "chance": 100.0, "wind_points": 0.0, "stamina": 0.0},
	},
	"tinders": {"fluff": {"points": 5.0, "wet": 0.5}},
	"wind_hold": 0.1,
	"wind_free_ms": 2.0,
	"wet": 0.6,
	"rain_above": 0.4,
	"rain_points": 20.0,
	"min_chance": 10.0,
	"max_chance": 95.0,
	"tinder_loss": 0.4,
	"flame": "flame",
	"carry_item": "fluff",
	"carry_hold_s": 1.5,
	"carry_gmin": 2.0,
}
const FIRE := {
	"types": {"pit": {"capacity_gmin": 100.0, "classes": ["T", "K", "F", "H"], "max_heat": 3}},
	"kindling_max": 2,
	"heat_by_fuel": [[10.0, 2]],
	"heat_above": 3,
	"kindling_heat": 2,
	"embers_heat": 1,
	"hot_fuel_heat": 2,
	"embers_gmin": 8.0,
	"relight_s": 2.0,
	"charcoal_per_gmin": 25.0,
	"charcoal_max": 3,
	"charcoal_item": "",
	"rate_wind": 0.1,
	"rate_rain": 1.0,
	"rain_out_per_heat": 0.25,
	"rain_out_gmin": 5.0,
	"wet_gain_gmin": 10.0,
	"dry_gmin": 60.0,
	"douse_liters": 1.0,
	"smother_max_heat": 2,
	"warmth_c": [0.0, 2.0, 6.0, 12.0],
	"warmth_radius_m": [0.0, 1.0, 2.0, 4.0],
	"warmth_enclosure": 0.5,
	"warmth_enclosed_radius": 2.0,
	"dries_gmin": [0.0, 0.0, 30.0, 10.0],
	"burn_core_m": 0.5,
	"burn_min_heat": 2,
	"burn_hp_s": 3.0,
	"cook_station": "pit",
	"char_gmin": 30.0,
	"pot_item": "pot",
	"boil_recipe": "",
	"cook_min_heat": 2,
}

var _fires: Array[FireSource] = []
var _bark := ItemDef.new()


func before_each() -> void:
	_bark.id = &"fluff"
	_bark.fuel_gmin = 2.0
	_bark.fuel_class = &"T"


func after_each() -> void:
	for f in _fires:
		f.free()
	_fires.clear()


func _ign() -> Ignition:
	var i := Ignition.new()
	check(i.setup(CFG), ", ".join(i.errors))
	return i


func _laid() -> FireSource:
	var f := FireSource.new()
	_fires.append(f)
	f.setup(FIRE, "pit")
	f.add(_bark)
	return f


func test_chance_rows() -> void:
	var i := _ign()
	# [igniter, w_eff, wetness, rain_load, tinder, expected %] (hand-computed)
	var rows := [
		["spark", 0.0, 0.0, 0.0, "", 60.0],
		["spark", 2.0, 0.0, 0.0, "", 60.0],  # wind up to the free limit costs nothing
		["spark", 6.0, 0.0, 0.0, "", 52.0],  # 60 − 2·4
		["spark", 6.0, 0.5, 0.0, "", 36.4],  # 52 × (1 − 0.6·0.5)
		["spark", 6.0, 0.5, 0.0, "fluff", 44.0],  # 52 × 0.75 + 5
		["spark", 6.0, 0.5, 0.5, "fluff", 24.0],  # 39 − 20 + 5
		["spark", 0.0, 1.0, 0.5, "", 10.0],  # 60 × 0.4 − 20 = 4 -> min 10
		["flame", 12.0, 0.0, 0.0, "fluff", 95.0],  # 105 -> max 95
		["nothing", 0.0, 0.0, 0.0, "", 0.0],
	]
	for r: Array in rows:
		check_near(i.chance(r[0], r[1], r[2], r[3], r[4]), r[5], 1e-6, str(r))
	check_near(i.hold_s("spark", 0.0), 3.0, 1e-6, "calm hold")
	check_near(i.hold_s("spark", 5.0), 4.5, 1e-6, "hold × (1 + 0.1·5)")
	check_near(i.stamina("spark"), 5.0, 1e-6, "stamina")
	check(i.is_igniter("flame") and not i.is_igniter("fluff"), "igniters")
	check_eq(i.flame(), "flame")
	check(not Ignition.new().setup({}), "missing tuning refused")


func test_attempts_are_seeded_and_counted() -> void:
	var a := _laid()
	var b := _laid()
	var ra: Array = []
	var rb: Array = []
	for n in 6:
		ra.append(a.try_light(50.0, 0.0, 0.0, 7) if a.state == FireSource.State.LAID else "lit")
		rb.append(b.try_light(50.0, 0.0, 0.0, 7) if b.state == FireSource.State.LAID else "lit")
	check_eq(ra, rb, "same fire id, same attempts, same results")
	check(ra.has("fire.caught") or ra.has("fire.failed"), "attempts happened")
	var sure := _laid()
	check_eq(sure.try_light(100.0, 0.0, 4.0, 1), "fire.caught", "100% catches")
	check_eq(sure.state, FireSource.State.IGNITING, "igniting")
	check_eq(sure.last_gmin, 4.0, "from the given minute")
	check_eq(sure.try_light(100.0, 0.0, 4.0, 1), "", "only a laid fire")
	var never := _laid()
	check_eq(never.try_light(0.0, 0.0, 0.0, 2), "fire.failed", "0% fails")
	check(not never.tinder.is_empty(), "loss 0 keeps the tinder")
	check_eq(never.try_light(0.0, 1.0, 0.0, 2), "fire.failed", "fails again")
	check(never.tinder.is_empty(), "loss 1 loses the tinder")
	check_eq(never.try_light(100.0, 0.0, 0.0, 2), "fire.needs_tinder", "no tinder")
	check_eq(never.attempts, 2, "attempts counted, not the refused one")
	var copy := _laid()
	copy.load_save(never.to_save(), func(_id: StringName) -> ItemDef: return null)
	check_eq(copy.attempts, 2, "attempts saved")


func test_tinder_loss_follows_its_chance() -> void:
	var lost := 0
	for uid in 200:
		var f := _laid()
		f.try_light(0.0, 0.4, 0.0, uid)
		lost += 1 if f.tinder.is_empty() else 0
	check(lost > 50 and lost < 110, "about 40%% of 200 failures lose the tinder: %d" % lost)


func test_igniter_in_hand_and_its_cost() -> void:
	var ign := _ign()
	var spark_def := ItemDef.new()
	spark_def.id = &"spark"
	var spark := ItemStack.new()
	spark.def = spark_def
	spark.dur = 2
	check_eq(ign.igniter_of(spark, 0.0), "spark", "an igniter with uses left")
	check_eq(ign.igniter_of(null, 0.0), "", "empty hands")
	var bark := ItemStack.new()
	bark.def = _bark
	check_eq(ign.igniter_of(bark, 0.0), "", "not an igniter")
	bark.lit_until = 10.0
	check_eq(ign.igniter_of(bark, 9.0), "flame", "a burning stack is the flame")
	check_eq(ign.igniter_of(bark, 10.0), "", "burnt out")
	check(not ign.pay(bark, 9.0), "the flame costs nothing")
	check_eq(bark.dur, -1, "no durability taken from the flame")
	var torch := ItemStack.new()
	torch.def = _flame_def()
	torch.dur = 0
	torch.lit_until = 10.0
	check(not ign.pay(torch, 9.0), "a lit tool with no durability is not used up")
	check_eq(torch.dur, 0, "the lit tool keeps its durability")
	check(not ign.pay(spark, 0.0), "first use leaves one")
	check_eq(spark.dur, 1, "one durability per attempt")
	check(ign.pay(spark, 0.0), "the last use reports used up")
	check_eq(spark.dur, 0, "none left")
	check_eq(ign.igniter_of(spark, 0.0), "", "a used-up igniter lights nothing")
	var unlit := ItemStack.new()
	unlit.def = _flame_def()
	check_eq(ign.igniter_of(unlit, 0.0), "", "the flame id alone is no igniter")


func test_carried_flame() -> void:
	var ign := _ign()
	check_near(ign.carry_hold_s(), 1.5, 1e-6, "hold time")
	var fire := _laid()
	var sticks := ItemStack.new()
	sticks.def = _bark
	sticks.n = 3
	check(not ign.can_take_flame(sticks, fire, 0.0), "a laid fire gives no flame")
	fire.try_light(100.0, 0.0, 0.0, 7)
	check(not ign.can_take_flame(sticks, fire, 0.0), "an igniting fire gives no flame")
	fire.state = FireSource.State.BURNING
	check(ign.can_take_flame(sticks, fire, 0.0), "a burning fire lights the carry item")
	check(not ign.can_take_flame(sticks, null, 0.0), "no fire")
	var other := ItemStack.new()
	other.def = _flame_def()
	check(not ign.can_take_flame(other, fire, 0.0), "only the carry item")
	var lit := ign.take_flame(sticks, 5.0)
	check(lit != sticks, "one unit split off a larger stack")
	check_eq([lit.n, sticks.n], [1, 2], "one lit, two left")
	check_near(lit.lit_until, 7.0, 1e-6, "burns for carry_gmin")
	check_eq(sticks.lit_until, -1.0, "the rest stays unlit")
	check_eq(ign.igniter_of(lit, 6.0), "flame", "the lit unit is the flame igniter")
	check(not ign.can_take_flame(lit, fire, 6.0), "already burning")
	check(ign.can_take_flame(lit, fire, 7.0), "burnt out: can be lit again")
	var one := ItemStack.new()
	one.def = _bark
	check(ign.take_flame(one, 1.0) == one, "a single unit is lit in place")
	check_near(one.lit_until, 3.0, 1e-6, "lit in place for carry_gmin")


func test_of_a_stack_of_matches_one_is_used() -> void:
	var cfg := CFG.duplicate(true)
	cfg.igniters["match"] = {
		"hold_s": 1.0, "chance": 50.0, "wind_points": 1.0, "stamina": 0.0, "single": true
	}
	var ign := Ignition.new()
	check(ign.setup(cfg), ", ".join(ign.errors))
	var s := ItemStack.new()
	s.def = ItemDef.new()
	s.def.id = &"match"
	s.n = 2
	check_eq(ign.igniter_of(s, 0.0), "match", "it lights")
	check(not ign.pay(s, 0.0), "one is left")
	check_eq(s.n, 1)
	check(ign.pay(s, 0.0), "the last one is used up")


static func _flame_def() -> ItemDef:
	var d := ItemDef.new()
	d.id = &"flame"
	return d
