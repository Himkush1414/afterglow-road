extends TestCase
## Fire grill (09 §3.5) with made-up items, recipes and numbers: what goes
## on, cooking at the recipe time, charcoal later, taking off; pots boil
## dirty water clean.

const CFG := {
	"cook_station": "pit",
	"char_gmin": 30.0,
	"charcoal_item": "coal",
	"pot_item": "pot",
	"boil_recipe": "k_boil",
}

var _items := {}


func _item(id: String, spoil_gh := 0.0) -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.stack = 10
		if spoil_gh > 0.0:
			d.effect = {"kind": "food", "spoil_gh": spoil_gh}
		_items[id] = d
	return _items[id]


func _recipe(id: String, input: String, qty: int, station: String, unit: String) -> RecipeDef:
	return (
		RecipeDef
		. from_dict(
			{
				"id": id,
				"output": "done_" + input,
				"qty": 1,
				"station": station,
				"tool_class": [],
				"inputs": [[{"item": input, "qty": qty}]],
				"time": 10.0,
				"time_unit": unit,
				"unlock": ["start"],
				"byproducts": [],
			}
		)
	)


func _grill(slots := 2) -> FireCooking:
	for id: String in ["raw_a", "raw_b", "raw_c", "raw_d"]:
		_item(id, 1.0)
	_item("done_raw_a", 2.0)
	_item("coal")
	_item("pot").effect = {"kind": "container", "liters": 2.0}
	var recipes := [
		_recipe("k_a", "raw_a", 1, "pit", "gmin"),
		_recipe("k_b", "raw_b", 2, "pit", "gmin"),
		_recipe("k_c", "raw_c", 1, "hand", "gmin"),
		_recipe("k_d", "raw_d", 1, "pit", "s"),
		_recipe("k_boil", "dirty", 2, "pit", "gmin"),
	]
	var g := FireCooking.new()
	check(
		g.setup(
			CFG, slots, recipes, func(id: StringName) -> ItemDef: return _items.get(String(id)), 1
		),
		", ".join(g.errors)
	)
	return g


func test_setup_needs_its_keys() -> void:
	var g := FireCooking.new()
	check(not g.setup({}, 1, [], func(_id: StringName) -> ItemDef: return null), "refused")
	check_eq(g.errors.size(), 5, "every key reported")


func test_only_grill_recipes_take_food() -> void:
	var g := _grill()
	check(g.recipe_for(&"raw_a") != null, "one piece, the fire station, game minutes")
	check(g.recipe_for(&"raw_b") == null, "two pieces: not a grill recipe")
	check(g.recipe_for(&"raw_c") == null, "another station")
	check(g.recipe_for(&"raw_d") == null, "not in game minutes")
	check(not g.put(0, ItemStack.of(_item("raw_c"))), "no recipe: refused")


func test_put_takes_one_piece_into_an_empty_slot() -> void:
	var g := _grill()
	var s := ItemStack.of(_item("raw_a"), 3)
	check(g.put(0, s), "on the grill")
	check_eq(s.n, 2, "one piece taken")
	check_eq((g.grill[0].stack as ItemStack).n, 1, "one piece on the slot")
	check(not g.put(0, s), "the slot is taken")
	check(not g.put(2, s), "no such slot")
	check(g.put(1, s), "the second slot")
	check_eq(s.n, 1, "another piece taken")


func test_cooks_at_the_recipe_time_then_chars() -> void:
	var g := _grill()
	g.put(0, ItemStack.of(_item("raw_a")))
	g.cook(9.0, 109.0)
	check_eq((g.grill[0].stack as ItemStack).def.id, &"raw_a", "still raw at 9")
	g.cook(2.0, 111.0)
	var done: ItemStack = g.grill[0].stack
	check_eq(done.def.id, &"done_raw_a", "cooked at 10")
	check_near(done.t0, 110.0, 1e-6, "fresh from the minute it cooked")
	g.cook(28.0, 139.0)
	check_eq((g.grill[0].stack as ItemStack).def.id, &"done_raw_a", "still cooked at 39")
	g.cook(1.0, 140.0)
	check_eq((g.grill[0].stack as ItemStack).def.id, &"coal", "charcoal at 10 + 30")
	var off := g.take(0)
	check(off != null and off.def.id == &"coal", "taken off")
	check(g.grill[0].is_empty(), "the slot is free")
	check(g.take(0) == null, "nothing left to take")


func test_one_long_span_goes_straight_to_charcoal() -> void:
	var g := _grill()
	g.put(0, ItemStack.of(_item("raw_a")))
	g.cook(50.0, 50.0)
	check_eq((g.grill[0].stack as ItemStack).def.id, &"coal", "past both times at once")


func test_only_the_pot_item_goes_on_the_pot_slot() -> void:
	var g := _grill()
	check(not g.put_pot(0, ItemStack.of(_item("raw_a"))), "not a pot")
	var pot := ItemStack.of(_item("pot"))
	check(g.put_pot(0, pot), "the pot goes on")
	check_eq(pot.n, 0, "taken from the hand")
	check(not g.put_pot(0, ItemStack.of(_item("pot"))), "the slot is taken")
	check(not g.put_pot(1, ItemStack.of(_item("pot"))), "no such slot")
	check(g.recipe_for(&"dirty") == null, "the boil recipe is not a grill recipe")


func test_a_pot_of_dirty_water_boils_clean() -> void:
	var g := _grill()
	var pot := ItemStack.of(_item("pot"))
	pot.liters = 1.5
	g.put_pot(0, pot)
	g.cook(9.0, 9.0)
	check(not (g.pots[0].stack as ItemStack).clean, "still dirty at 9")
	g.cook(1.0, 10.0)
	var off := g.take_pot(0)
	check(off.clean, "clean at the recipe time")
	check_near(off.liters, 1.5, 1e-6, "no water lost")
	check(g.take_pot(0) == null, "the slot is free")


func test_an_empty_pot_does_not_boil_and_taking_off_resets() -> void:
	var g := _grill()
	g.put_pot(0, ItemStack.of(_item("pot")))
	g.cook(20.0, 20.0)
	check_eq(float(g.pots[0].gmin), 0.0, "an empty pot gathers no time")
	var pot := g.take_pot(0)
	pot.liters = 1.0
	g.put_pot(0, pot)
	g.cook(6.0, 26.0)
	pot = g.take_pot(0)
	g.put_pot(0, pot)
	g.cook(6.0, 32.0)
	check(not (g.pots[0].stack as ItemStack).clean, "taking it off lost the first 6")


func test_save_and_load_round_trip() -> void:
	var g := _grill()
	g.put(1, ItemStack.of(_item("raw_a")))
	var pot := ItemStack.of(_item("pot"))
	pot.liters = 1.0
	g.put_pot(0, pot)
	g.cook(4.0, 104.0)
	var saved := g.to_save()
	var h := _grill()
	h.load_save(saved)
	check_eq(h.to_save(), saved, "round trip")
	check(h.grill[0].is_empty(), "the empty slot stays empty")
	h.cook(6.0, 110.0)
	check_eq((h.grill[1].stack as ItemStack).def.id, &"done_raw_a", "cooks on from 4")
	check((h.pots[0].stack as ItemStack).clean, "boils on from 4")


func test_load_drops_unknown_slots() -> void:
	var g := _grill()
	g.put(0, ItemStack.of(_item("raw_a")))
	g.put(1, ItemStack.of(_item("raw_a")))
	g.put_pot(0, ItemStack.of(_item("pot")))
	var saved := g.to_save()
	saved.grill[0].recipe = "k_gone"
	saved.grill[1].stack.id = "gone"
	saved.pots[0].stack.id = "raw_a"
	var h := _grill()
	h.load_save(saved)
	check(h.grill[0].is_empty(), "unknown recipe: empty")
	check(h.grill[1].is_empty(), "unknown item: empty")
	check(h.pots[0].is_empty(), "not the pot item: empty")
	h.load_save({})
	check_eq(h.to_save(), {"grill": [null, null], "pots": [null]}, "an old save without cooking")
