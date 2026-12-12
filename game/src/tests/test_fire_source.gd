extends TestCase
## Fire source core (09 §3.1, §3.3, §4, §11) with made-up items and numbers:
## stages burn in order for their fuel minutes, heat follows the fuel,
## embers relight, charcoal follows the F minutes, refusals, save and load.

const CFG := {
	"types":
	{
		"pit":
		{
			"capacity_gmin": 100.0,
			"classes": ["T", "K", "F", "H"],
			"max_heat": 3,
			"grill": 2,
			"pot": 1,
		}
	},
	"kindling_max": 2,
	"heat_by_fuel": [[10.0, 2], [50.0, 3]],
	"heat_above": 4,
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

var _items := {}
var _fires: Array[FireSource] = []


func after_each() -> void:
	for f in _fires:
		f.free()
	_fires.clear()


func _item(id: String, gmin: float, cls: String) -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.fuel_gmin = gmin
		d.fuel_class = StringName(cls)
		_items[id] = d
	return _items[id]


func _fire() -> FireSource:
	var f := FireSource.new()
	_fires.append(f)
	check(f.setup(CFG, "pit"), ", ".join(f.errors))
	return f


func _laid(fuel_pieces: int) -> FireSource:
	var f := _fire()
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("twig", 5.0, "K"))
	f.add(_item("twig", 5.0, "K"))
	for i in fuel_pieces:
		f.add(_item("wood", 20.0, "F"))
	return f


func test_setup_refuses_missing_data() -> void:
	var f := FireSource.new()
	_fires.append(f)
	check(not f.setup({}, "pit"), "empty tuning")
	check(not f.setup(CFG, "oven"), "unknown type")


func test_stages_burn_in_order_then_embers_then_out() -> void:
	var f := _laid(2)
	check_eq(f.state, FireSource.State.LAID, "laid")
	check(f.ignite(0.0), "lit")
	check_eq(f.heat_level(), 1, "a tinder flame")
	f.advance_to(1.9)
	check_eq(f.state, FireSource.State.IGNITING, "tinder still burning")
	f.advance_to(2.0)
	check_eq(f.state, FireSource.State.BURNING, "kindling caught after the tinder")
	check_eq(f.heat_level(), 3, "40 fuel minutes: level 3")
	f.advance_to(12.0)
	check(f.kindling.is_empty(), "kindling burned for its 10 minutes")
	check_near(f.fuel_gmin(), 40.0, 1e-6, "fuel untouched while kindling burns")
	f.advance_to(32.0)
	check_eq(f.heat_level(), 3, "20 fuel minutes left: level 3")
	f.advance_to(45.0)
	check_eq(f.heat_level(), 2, "7 fuel minutes left: level 2")
	f.advance_to(52.0)
	check_eq(f.state, FireSource.State.EMBERS, "embers at no fuel")
	check_eq(f.heat_level(), 1, "embers heat")
	f.advance_to(59.9)
	check_eq(f.state, FireSource.State.EMBERS, "embers last their minutes")
	f.advance_to(60.0)
	check_eq(f.state, FireSource.State.OUT, "then out")
	check_eq(f.charcoal, 1, "40 F minutes / 25 = 1 charcoal")
	check_eq(f.take_charcoal(), 1, "taken")
	check_eq(f.charcoal, 0, "the ash is empty")


func test_one_long_advance_equals_steps() -> void:
	var a := _laid(3)
	var b := _laid(3)
	a.ignite(0.0)
	b.ignite(0.0)
	a.advance_to(100.0)
	for i in 100:
		b.advance_to(float(i + 1))
	check_eq(a.to_save(), b.to_save(), "same state")
	check_eq(a.state, FireSource.State.OUT, "burned out in one go")
	check_eq(a.charcoal, 2, "60 F minutes")


func test_charcoal_is_capped() -> void:
	var f := _laid(5)
	f.ignite(0.0)
	f.advance_to(500.0)
	check_eq(f.charcoal, 3, "100 F minutes = 4, capped at 3")


func test_without_kindling_the_flame_dies_with_the_tinder() -> void:
	var f := _fire()
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("wood", 20.0, "F"))
	check(f.ignite(0.0), "lit")
	f.advance_to(5.0)
	check_eq(f.state, FireSource.State.LAID, "stays laid")
	check(f.tinder.is_empty(), "tinder consumed")
	check_near(f.fuel_gmin(), 20.0, 1e-6, "fuel untouched")
	check(not f.ignite(5.0), "no tinder: cannot light")


func test_wind_and_rain_speed_the_burn() -> void:
	var f := _laid(1)
	f.ignite(0.0)
	f.advance_to(2.0)
	f.advance_to(12.0)
	f.advance_to(17.0, 5.0, 0.5)  # rate 1 + 0.5 + 0.5 = 2
	check_near(f.fuel_gmin(), 10.0, 1e-6, "10 fuel minutes in 5 game minutes")


func test_refusals() -> void:
	var f := _fire()
	check_eq(f.add(ItemDef.new()), FireSource.NOT_FUEL, "not a fuel")
	check_eq(f.add(_item("coal", 10.0, "H")), "fire.needs_heat", "H needs a burning fire")
	f.add(_item("bark", 2.0, "T"))
	check_eq(f.add(_item("bark", 2.0, "T")), "fire.full", "one tinder")
	f.add(_item("twig", 5.0, "K"))
	f.add(_item("twig", 5.0, "K"))
	check_eq(f.add(_item("twig", 5.0, "K")), "fire.full", "kindling limit")
	for i in 5:
		check_eq(f.add(_item("wood", 20.0, "F")), FireSource.OK, "fuel %d" % i)
	check_eq(f.add(_item("wood", 20.0, "F")), "fire.full", "capacity")
	f.ignite(0.0)
	f.advance_to(3.0)
	check_eq(f.heat_level(), 3, "capped at the type's maximum")
	f.fuel.pop_back()
	check_eq(f.add(_item("coal", 10.0, "H")), FireSource.OK, "H on a burning fire")


func test_embers_relight_with_kindling() -> void:
	var f := _laid(0)
	f.ignite(0.0)
	f.advance_to(12.0)
	check_eq(f.state, FireSource.State.EMBERS, "embers")
	f.add(_item("wood", 20.0, "F"))
	check(f.relight_left_s < 0.0, "fuel alone does not relight")
	f.add(_item("twig", 5.0, "K"))
	f.tick_real(1.5, 13.0)
	check_eq(f.state, FireSource.State.EMBERS, "not yet")
	f.tick_real(0.5, 13.0)
	check_eq(f.state, FireSource.State.BURNING, "relit after the delay")
	f.advance_to(18.0)
	check(f.kindling.is_empty(), "the kindling burns")
	check_near(f.fuel_gmin(), 20.0, 1e-6, "then the fuel")
	f.advance_to(38.0 + 8.0)
	check_eq(f.state, FireSource.State.OUT, "out")
	f.add(_item("twig", 5.0, "K"))
	check_eq(f.state, FireSource.State.LAID, "adding to the ash lays a new fire")


func test_save_and_load() -> void:
	var f := _laid(2)
	f.ignite(0.0)
	f.advance_to(20.0)
	var saved := f.to_save()
	var g := _fire()
	check(
		g.load_save(saved, func(id: StringName) -> ItemDef: return _items.get(String(id))), "loads"
	)
	check_eq(g.to_save(), saved, "round trip")
	check_eq(g.heat_level(), f.heat_level(), "same heat")
	f.advance_to(70.0)
	g.advance_to(70.0)
	check_eq(g.to_save(), f.to_save(), "burns on the same")
	var h := _fire()
	var none := func(_id: StringName) -> ItemDef: return null
	check(h.load_save(saved, none), "unknown items are dropped")
	check(h.fuel.is_empty() and h.kindling.is_empty(), "nothing unknown kept")
	check(not h.load_save({"state": "boiling"}, none), "an unknown state is refused")


func test_sustained_rain_puts_the_fire_out() -> void:
	var f := _laid(0)
	f.ignite(0.0)
	f.advance_to(2.0)
	check_eq(f.heat_level(), 2, "kindling only: level 2")
	f.advance_to(6.9, 0.0, 0.6)
	check_eq(f.state, FireSource.State.BURNING, "0.6 > 0.25 x 2 for 4.9 minutes")
	f.advance_to(7.0, 0.0, 0.6)
	check_eq(f.state, FireSource.State.OUT, "out after 5 minutes")
	check_near(f.wetness, 1.0, 1e-6, "out wet")
	check_near(f.rain_gmin, 0.0, 1e-6, "counter cleared")
	var light := _laid(0)
	light.ignite(0.0)
	light.advance_to(2.0)
	light.advance_to(7.0, 0.0, 0.5)
	check_eq(light.state, FireSource.State.BURNING, "0.5 is not above 0.25 x 2")
	var steps := _laid(0)
	steps.ignite(0.0)
	steps.advance_to(2.0)
	steps.advance_to(4.5, 0.0, 0.6)
	steps.advance_to(7.0, 0.0, 0.6)
	check_eq(steps.state, FireSource.State.OUT, "split steps add up")
	var gap := _laid(0)
	gap.ignite(0.0)
	gap.advance_to(2.0)
	gap.advance_to(5.0, 0.0, 0.6)
	gap.advance_to(5.5)
	gap.advance_to(8.0, 0.0, 0.6)
	check_eq(gap.state, FireSource.State.BURNING, "a dry spell resets the count")
	check_near(gap.rain_gmin, 2.5, 1e-6, "counting again")
	var embers := _laid(0)
	embers.ignite(0.0)
	embers.advance_to(12.0, 0.0, 0.3)
	check_eq(embers.state, FireSource.State.EMBERS, "0.3 spares level 2")
	embers.advance_to(16.9, 0.0, 0.3)
	check_eq(embers.state, FireSource.State.EMBERS, "embers: 0.3 > 0.25 x 1 for 4.9 min")
	embers.advance_to(17.0, 0.0, 0.3)
	check_eq(embers.state, FireSource.State.OUT, "embers out by rain")
	check_near(embers.wetness, 1.0, 1e-6, "embers out wet")
	var laid := _laid(0)
	laid.advance_to(10.0, 0.0, 1.0)
	check_eq(laid.state, FireSource.State.LAID, "rain does not put out a laid fire")
	check_near(laid.rain_gmin, 0.0, 1e-6, "no count while not burning")
	var saved := _laid(0)
	saved.ignite(0.0)
	saved.advance_to(2.0)
	saved.advance_to(5.0, 0.0, 0.6)
	var copy := _fire()
	copy.load_save(saved.to_save(), func(id: StringName) -> ItemDef: return _items.get(String(id)))
	check_near(copy.rain_gmin, 3.0, 1e-6, "count saved")
	copy.advance_to(7.0, 0.0, 0.6)
	check_eq(copy.state, FireSource.State.OUT, "the saved count carries on")


func test_the_lay_wets_in_rain_and_dries() -> void:
	var f := _laid(0)
	f.advance_to(5.0, 0.0, 0.4)
	check_near(f.wetness, 0.2, 1e-6, "0.4 load for 5 of 10 minutes")
	f.advance_to(20.0, 0.0, 1.0)
	check_near(f.wetness, 1.0, 1e-6, "capped at 1")
	f.advance_to(50.0)
	check_near(f.wetness, 0.5, 1e-6, "dry: 1 per 60 minutes")
	f.advance_to(200.0)
	check_near(f.wetness, 0.0, 1e-6, "not below 0")
	f.advance_to(210.0, 0.0, 0.3)
	check_near(f.wetness, 0.3, 1e-6, "wet again")
	f.ignite(210.0)
	f.advance_to(211.0, 0.0, 0.3)
	check_near(f.wetness, 0.0, 1e-6, "a flame keeps the lay dry")
	f.advance_to(216.0, 0.0, 0.3)
	check_eq(f.state, FireSource.State.BURNING, "burning")
	check_near(f.wetness, 0.0, 1e-6, "still dry while burning in rain")


func _water(liters: float) -> ItemStack:
	var d := ItemDef.new()
	d.id = &"jug"
	d.effect = {"kind": "container", "liters": 2.0}
	var s := ItemStack.new()
	s.def = d
	s.liters = liters
	return s


func test_douse_puts_a_lit_fire_out() -> void:
	var f := _laid(2)
	var jug := _water(1.5)
	check(not f.douse(jug, 0.0), "a laid fire is not doused")
	check_near(jug.liters, 1.5, 1e-6, "no water used")
	f.ignite(0.0)
	f.advance_to(5.0)
	check(not f.douse(_water(0.9), 5.0), "too little water")
	check_eq(f.state, FireSource.State.BURNING, "still burning")
	var not_water := ItemStack.new()
	not_water.def = _item("bark", 2.0, "T")
	check(not f.douse(not_water, 5.0), "not a water container")
	check(not f.douse(null, 5.0), "no container")
	check(f.douse(jug, 6.0), "doused")
	check_eq(f.state, FireSource.State.OUT, "out")
	check_near(f.wetness, 1.0, 1e-6, "wet")
	check_near(jug.liters, 0.5, 1e-6, "one litre used")
	check_near(f.last_gmin, 6.0, 1e-6, "burned up to the douse")
	check(not f.douse(jug, 7.0), "an out fire is not doused again")
	var embers := _laid(0)
	embers.ignite(0.0)
	embers.advance_to(13.0)
	check_eq(embers.state, FireSource.State.EMBERS, "embers")
	check(embers.douse(_water(1.0), 13.0), "embers doused with exactly one litre")
	check_eq(embers.state, FireSource.State.OUT, "embers out")


func test_smother_turns_a_small_fire_to_embers() -> void:
	var hot := _laid(2)
	hot.ignite(0.0)
	hot.advance_to(3.0)
	check_eq(hot.heat_level(), 3, "level 3")
	check(not hot.smother(3.0), "above the smother level")
	check_eq(hot.state, FireSource.State.BURNING, "still burning")
	check(not _laid(0).smother(0.0), "a laid fire is not smothered")
	var f := _laid(0)
	f.ignite(0.0)
	check(not f.smother(1.0), "a tinder flame is not smothered")
	f.advance_to(3.0)
	check_eq(f.heat_level(), 2, "level 2")
	check(f.smother(4.0), "smothered")
	check_eq(f.state, FireSource.State.EMBERS, "embers")
	check_eq(f.kindling.size(), 2, "the unburned sticks stay in the lay")
	check_near(float(f.kindling[0][1]), 3.0, 1e-6, "the first one part burned")
	check_near(f.embers_until_gmin, 12.0, 1e-6, "embers for their minutes from the smother")
	f.advance_to(11.9)
	check_eq(f.state, FireSource.State.EMBERS, "embers last")
	check_near(float(f.kindling[0][1]), 3.0, 1e-6, "embers burn nothing")
	f.advance_to(12.0)
	check_eq(f.state, FireSource.State.OUT, "then out")


func test_warmth_falls_off_with_distance() -> void:
	var f := _laid(3)
	check_eq(f.warmth_at(0.0), 0.0, "a laid fire gives nothing")
	check(f.ignite(0.0), "lit")
	check_near(f.warmth_at(0.5), 1.0, 1e-6, "a tinder flame: the embers row, half way out")
	f.advance_to(2.0)
	check_eq(f.heat_level(), 3, "level 3 on the fuel")
	check_near(f.warmth_at(0.0), 12.0, 1e-6, "full bonus at the centre")
	check_near(f.warmth_at(2.0), 6.0, 1e-6, "half at half the radius")
	check_eq(f.warmth_at(4.0), 0.0, "nothing at the radius")
	check_eq(f.warmth_at(5.0), 0.0, "nothing beyond it")
	check_near(f.warmth_at(2.0, 0.4), 6.0, 1e-6, "open below the enclosure threshold")
	check_near(f.warmth_at(2.0, 0.5), 9.0, 1e-6, "enclosed: the radius doubled")


func test_drying_inside_the_warmth_radius() -> void:
	var f := _laid(3)
	check_eq(f.dries_gmin_at(0.0), 0.0, "a laid fire does not dry")
	check(f.ignite(0.0), "lit")
	check_eq(f.dries_gmin_at(0.5), 0.0, "a tinder flame does not dry")
	f.advance_to(2.0)
	check_eq(f.heat_level(), 3, "level 3 on the fuel")
	check_near(f.dries_gmin_at(1.0), 10.0, 1e-6, "level 3 rate inside the radius")
	check_near(f.dries_gmin_at(3.9), 10.0, 1e-6, "the same rate near its edge")
	check_eq(f.dries_gmin_at(4.0), 0.0, "none at the radius")
	check_near(f.dries_gmin_at(5.0, 0.5), 10.0, 1e-6, "enclosed: the longer radius")


func test_burn_damage_in_the_core() -> void:
	var f := _laid(3)
	check_eq(f.burn_hp_s_at(0.0), 0.0, "a laid fire does not burn")
	check(f.ignite(0.0), "lit")
	check_eq(f.burn_hp_s_at(0.0), 0.0, "a tinder flame is below the burn level")
	f.advance_to(2.0)
	check_eq(f.heat_level(), 3, "level 3 on the fuel")
	check_near(f.burn_hp_s_at(0.0), 3.0, 1e-6, "burns at the centre")
	check_near(f.burn_hp_s_at(0.49), 3.0, 1e-6, "burns inside the core")
	check_eq(f.burn_hp_s_at(0.5), 0.0, "not at the core's edge")


func test_effects_of_several_fires() -> void:
	var a := _laid(3)
	var b := _laid(0)
	var c := _laid(3)
	for f: FireSource in [a, b]:
		check(f.ignite(0.0), "lit")
		f.advance_to(2.0)
	check_eq([a.heat_level(), b.heat_level(), c.heat_level()], [3, 2, 0], "levels 3, 2 and laid")
	b.position = Vector3(2.0, 0.0, 0.0)
	c.position = Vector3(1.0, 0.0, 0.0)
	for f: FireSource in [a, b, c]:
		tree.root.add_child(f)
		check(f.is_in_group(FireSource.GROUP), "joins the fire group")
	var all: Array = [a, b, c]
	var r := FireSource.effects_at(all, Vector3(1.0, 0.0, 0.0))
	check_near(r[0], 9.0 + 3.0, 1e-6, "warmth sums the fires")
	check_near(r[1], 10.0, 1e-6, "the fastest drying wins")
	check_eq(r[2], 0.0, "outside both cores")
	r = FireSource.effects_at(all, Vector3(1.0, 0.0, 0.0), 0.5)
	check_near(r[0], 10.5 + 4.5, 1e-6, "enclosed: both radii longer")
	r = FireSource.effects_at(all, Vector3(0.2, 0.0, 0.0))
	check_near(r[2], 3.0, 1e-6, "in one core: its rate, not a sum")
	r = FireSource.effects_at(all, Vector3(1.0, 0.0, 0.3))
	check(r[0] < 12.0, "distance is measured in 3D")
	check_eq(FireSource.effects_at(all, Vector3(10.0, 0.0, 0.0)), [0.0, 0.0, 0.0], "far away")
	check_eq(FireSource.effects_at([], Vector3.ZERO), [0.0, 0.0, 0.0], "no fires")


func test_cooking_gets_only_the_hot_minutes() -> void:
	var f := _laid(1)
	var raw := _item("raw", 0.0, "")
	_item("done_raw", 0.0, "")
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
				"time": 25.0,
				"time_unit": "gmin",
				"unlock": ["start"],
				"byproducts": [],
			}
		)
	)
	var item_of := func(id: StringName) -> ItemDef: return _items.get(String(id))
	check(f.setup_cooking([recipe], item_of), ", ".join(f.errors))
	check_eq([f.cooking.grill.size(), f.cooking.pots.size()], [2, 1], "the type's slots")
	check(f.cooking.put(0, ItemStack.of(raw)), "on the grill")
	f.advance_to(10.0)
	check(f.ignite(10.0), "lit at 10: the laid minutes do not count")
	f.advance_to(36.9)
	check_eq((f.cooking.grill[0].stack as ItemStack).def.id, &"raw", "the tinder flame is too cool")
	f.advance_to(37.1)
	check_eq((f.cooking.grill[0].stack as ItemStack).def.id, &"done_raw", "25 hot minutes after 12")
	f.advance_to(200.0)
	check_eq(f.state, FireSource.State.OUT, "burned out")
	check_eq((f.cooking.grill[0].stack as ItemStack).def.id, &"done_raw", "only 30 hot minutes")


func test_a_type_without_slots_has_none() -> void:
	var f := FireSource.new()
	_fires.append(f)
	var cfg := CFG.duplicate(true)
	cfg.types.pit.erase("grill")
	cfg.types.pit.erase("pot")
	check(f.setup(cfg, "pit"), ", ".join(f.errors))
	check(f.setup_cooking([], func(_id: StringName) -> ItemDef: return null), "set up")
	check_eq([f.cooking.grill.size(), f.cooking.pots.size()], [0, 0], "no slots")
