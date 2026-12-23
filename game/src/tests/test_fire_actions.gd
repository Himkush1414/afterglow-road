extends TestCase
## Quick actions on a fire (09 §5) with made-up items and the numbers of
## test_fire_source and test_fire_ignition: what a tap does by the held
## item, what empty hands take, one lighting attempt and its cost.

const SRC := preload("res://src/tests/test_fire_source.gd")
const IGN := preload("res://src/tests/test_fire_ignition.gd")

var _items := {}
var _fires: Array[FireSource] = []


func after_each() -> void:
	for f in _fires:
		f.free()
	_fires.clear()


func _item(id: String, gmin := 0.0, cls := "") -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.stack = 10
		d.fuel_gmin = gmin
		d.fuel_class = StringName(cls)
		_items[id] = d
	return _items[id]


func _of(id: StringName) -> ItemDef:
	return _items.get(String(id))


## A pit fire with a grill recipe for "raw", the pot item "pot" and "coal".
func _fire() -> FireSource:
	var cfg := SRC.CFG.duplicate(true)
	cfg.charcoal_item = "coal"
	var f := FireSource.new()
	_fires.append(f)
	check(f.setup(cfg, "pit"), ", ".join(f.errors))
	_item("raw")
	_item("done_raw")
	_item("coal")
	_item("pot").effect = {"kind": "container", "liters": 2.0}
	_item("flask").effect = {"kind": "container", "liters": 1.0}
	var recipe := (
		RecipeDef
		. from_dict(
			{
				"id": "k_raw",
				"output": "done_raw",
				"qty": 1,
				"station": "pit",
				"tool_class": [],
				"inputs": [[{"item": "raw", "qty": 1}]],
				"time": 5.0,
				"time_unit": "gmin",
				"unlock": ["start"],
				"byproducts": [],
			}
		)
	)
	check(f.setup_cooking([recipe], _of), ", ".join(f.errors))
	return f


## Lays bark, two twigs and two logs on `f`; lights it and burns to 4 when
## `lit`.
func _lay(f: FireSource, lit: bool) -> void:
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("twig", 5.0, "K"))
	f.add(_item("twig", 5.0, "K"))
	f.add(_item("wood", 20.0, "F"))
	f.add(_item("wood", 20.0, "F"))
	if lit:
		f.ignite(0.0)
		f.advance_to(4.0)


func test_fuel_is_added_from_the_hand() -> void:
	var f := _fire()
	var bark := ItemStack.of(_item("bark", 2.0, "T"), 2)
	var r := FireActions.tap(f, bark, 0.0, _of)
	check(r.done and r.key == "", "added")
	check_eq(bark.n, 1, "one piece used")
	r = FireActions.tap(f, bark, 0.0, _of)
	check(not r.done and r.key == "fire.full", "the tinder slot is taken")
	check_eq(bark.n, 1, "nothing used")


func test_food_needs_a_hot_fire_and_a_free_slot() -> void:
	var f := _fire()
	_lay(f, false)
	var raw := ItemStack.of(_item("raw"), 3)
	check_eq(FireActions.tap(f, raw, 0.0, _of).key, "fire.needs_heat", "a laid fire")
	f.ignite(0.0)
	f.advance_to(4.0)
	check(FireActions.tap(f, raw, 4.0, _of).done, "first slot")
	check(FireActions.tap(f, raw, 4.0, _of).done, "second slot")
	check_eq(raw.n, 1, "two pieces on the grill")
	check_eq(FireActions.tap(f, raw, 4.0, _of).key, "fire.full", "no free slot")


func test_a_pot_goes_on_then_a_second_one_douses() -> void:
	var f := _fire()
	_lay(f, true)
	var pot := ItemStack.of(_item("pot"))
	check(FireActions.tap(f, pot, 4.0, _of).done, "on the pot slot")
	check_eq(pot.n, 0, "out of the hand")
	var full := ItemStack.of(_item("pot"))
	full.liters = 2.0
	check(FireActions.tap(f, full, 4.0, _of).done, "the slot is taken: it douses")
	check_eq(f.state, FireSource.State.OUT, "out")
	check(full.liters < 2.0, "water used")
	var flask := ItemStack.of(_item("flask"))
	flask.liters = 1.0
	check(not FireActions.tap(f, flask, 5.0, _of).done, "nothing to douse")


func test_empty_hands_take_what_is_ready() -> void:
	var f := _fire()
	_lay(f, true)
	FireActions.tap(f, ItemStack.of(_item("raw")), 4.0, _of)
	FireActions.tap(f, ItemStack.of(_item("raw")), 4.0, _of)
	check(not FireActions.tap(f, null, 4.0, _of).done, "raw pieces stay")
	f.cooking.grill[1].gmin = 4.5
	f.advance_to(5.0)
	var r := FireActions.tap(f, null, 5.0, _of)
	check(r.done and (r.give as ItemStack).def.id == &"done_raw", "the cooked piece")
	check(not f.cooking.grill[0].is_empty(), "the raw one is still on")
	var pot := ItemStack.of(_item("pot"))
	pot.liters = 1.0
	pot.clean = true
	f.cooking.put_pot(0, pot)
	r = FireActions.tap(f, null, 5.0, _of)
	check(r.done and (r.give as ItemStack).clean, "a boiled pot")
	f.charcoal = 2
	r = FireActions.tap(f, null, 5.0, _of)
	check(r.done and (r.give as ItemStack).def.id == &"coal", "charcoal")
	check_eq([(r.give as ItemStack).n, f.charcoal], [2, 0], "all of it")


func test_one_lighting_attempt_pays_the_igniter() -> void:
	var cfg := IGN.CFG.duplicate(true)
	cfg.max_chance = 100.0
	cfg.igniters.spark.chance = 200.0
	var ign := Ignition.new()
	check(ign.setup(cfg), ", ".join(ign.errors))
	var f := _fire()
	var spark := ItemStack.of(_item("spark"))
	spark.dur = 2
	check_eq(FireActions.light(f, ign, spark, 0.0, 0.0, 0.0, 7).key, "", "nothing laid")
	check_eq(spark.dur, 2, "no cost")
	f.add(_item("twig", 5.0, "K"))
	check_eq(
		FireActions.light(f, ign, spark, 0.0, 0.0, 0.0, 7).key, "fire.needs_tinder", "no tinder"
	)
	f.add(_item("bark", 2.0, "T"))
	var r := FireActions.light(f, ign, spark, 0.0, 0.0, 0.0, 7)
	check(r.done and r.key == "fire.caught", "caught at a certain chance")
	check_eq(spark.dur, 1, "one use paid")
	var last := ItemStack.of(_item("spark"))
	last.dur = 1
	var g := _fire()
	_lay(g, false)
	FireActions.light(g, ign, last, 0.0, 0.0, 0.0, 8)
	check_eq(last.n, 0, "a used-up igniter leaves the hand")


func test_the_prompt_says_what_a_tap_does() -> void:
	var f := _fire()
	check_eq(FireActions.tap_prompt(f, null), "", "an empty fire has nothing to take")
	var moss := ItemStack.of(_item("moss", 2.0, "T"), 1)
	check_eq(FireActions.tap_prompt(f, moss), "prompt.add_tinder")
	check_eq(FireActions.tap_prompt(f, ItemStack.of(_item("twig", 6.0, "K"), 1)), "prompt.add_fuel")
	check_eq(FireActions.tap_prompt(f, ItemStack.of(_of(&"raw"), 1)), "prompt.cook")
	check_eq(FireActions.tap_prompt(f, ItemStack.of(_of(&"coal"), 1)), "", "no use for it")
	var flask := ItemStack.of(_of(&"flask"), 1)
	flask.liters = 1.0
	check_eq(FireActions.tap_prompt(f, flask), "", "nothing to put out")
	f.state = FireSource.State.BURNING
	check_eq(FireActions.tap_prompt(f, flask), "prompt.douse")
	flask.liters = 0.0
	check_eq(FireActions.tap_prompt(f, flask), "", "an empty flask")
	var pot := ItemStack.of(_of(&"pot"), 1)
	check_eq(FireActions.tap_prompt(f, pot), "prompt.set_pot")
	check(f.cooking.put_pot(0, pot))
	check_eq(FireActions.tap_prompt(f, null), "", "its water is not boiled")
	(f.cooking.pots[0].stack as ItemStack).clean = true
	check_eq(FireActions.tap_prompt(f, null), "prompt.take_pot")
	f.cooking.take_pot(0)
	f.charcoal = 2
	check_eq(FireActions.tap_prompt(f, null), "prompt.take_charcoal")
