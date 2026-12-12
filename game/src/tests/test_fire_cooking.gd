extends TestCase
## Fire grill (09 §3.5) with made-up items, recipes and numbers: what goes
## on, cooking at the recipe time, charcoal later, taking off.

const CFG := {"cook_station": "pit", "char_gmin": 30.0, "charcoal_item": "coal"}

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
	var recipes := [
		_recipe("k_a", "raw_a", 1, "pit", "gmin"),
		_recipe("k_b", "raw_b", 2, "pit", "gmin"),
		_recipe("k_c", "raw_c", 1, "hand", "gmin"),
		_recipe("k_d", "raw_d", 1, "pit", "s"),
	]
	var g := FireCooking.new()
	check(
		g.setup(
			CFG, slots, recipes, func(id: StringName) -> ItemDef: return _items.get(String(id))
		),
		", ".join(g.errors)
	)
	return g


func test_setup_needs_its_keys() -> void:
	var g := FireCooking.new()
	check(not g.setup({}, 1, [], func(_id: StringName) -> ItemDef: return null), "refused")
	check_eq(g.errors.size(), 3, "every key reported")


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
