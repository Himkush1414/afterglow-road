extends TestCase
## What a fire makes of ore, stone and wood (15 §4.3, §4.4) with made-up
## items: T-15-4 and T-15-5 in their numbers, waiting for heat and room, the
## saved state, and where a tap puts a piece that also burns.

const SRC := preload("res://src/tests/test_fire_source.gd")

var _items := {}
var _fires: Array[FireSource] = []


func after_each() -> void:
	for f in _fires:
		f.free()
	_fires.clear()


func _item(id: String, gmin := 0.0, cls := "", stack := 10) -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.stack = stack
		d.fuel_gmin = gmin
		d.fuel_class = StringName(cls)
		_items[id] = d
	return _items[id]


func _of(id: StringName) -> ItemDef:
	return _items.get(String(id))


func _recipe(
	id: String, station: String, needs: Dictionary, out: String, n: int, t: float
) -> RecipeDef:
	var r := RecipeDef.new()
	r.id = StringName(id)
	r.station = StringName(station)
	r.output = StringName(out)
	r.qty = n
	r.time = t
	r.time_unit = &"gmin"
	for item: String in needs:
		r.inputs.append([{"item": item, "qty": needs[item]}])
	return r


## A lit fire of type "shaft" (hot fuel) or "dome" (heat level 3) with its
## kindling burned, and `fuel` pieces on it.
func _fire(kind: String, fuel: Array[ItemDef]) -> FireSource:
	var cfg := SRC.CFG.duplicate(true)
	cfg.heat_by_fuel = [[30, 2], [240, 3]]
	cfg.types.shaft = {
		"capacity_gmin": 960,
		"classes": ["T", "K", "H"],
		"max_heat": 4,
		"work": {"slots": 1, "min_heat": 2, "hot_fuel": true}
	}
	cfg.types.dome = {
		"capacity_gmin": 960,
		"classes": ["T", "K", "F", "H"],
		"max_heat": 4,
		"work": {"slots": 2, "min_heat": 3, "hot_fuel": false}
	}
	_item("ore")
	_item("bar")
	_item("lime")
	_item("clay")
	_item("wood", 60.0, "F")
	_item("coal", 60.0, "H")
	_item("mix")
	var recipes := [
		_recipe("r_bar", "shaft", {"ore": 3}, "bar", 1, 120.0),
		_recipe("r_coal", "dome", {"wood": 4}, "coal", 3, 90.0),
		_recipe("r_mix", "dome", {"lime": 4, "clay": 1}, "mix", 2, 180.0),
	]
	var f := FireSource.new()
	_fires.append(f)
	check(f.setup(cfg, kind), ", ".join(f.errors))
	check(f.setup_cooking(recipes, _of), ", ".join(f.errors))
	f.state = FireSource.State.BURNING
	for d in fuel:
		f.fuel.append([d.id, d.fuel_gmin, d.fuel_class])
	return f


func _coal(n: int) -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for i in n:
		out.append(_item("coal", 60.0, "H"))
	return out


func _wood(n: int) -> Array[ItemDef]:
	var out: Array[ItemDef] = []
	for i in n:
		out.append(_item("wood", 60.0, "F"))
	return out


func test_t_15_4_ore_and_coal_become_bars() -> void:
	var f := _fire("shaft", _coal(4))
	check_eq(f.work.put(ItemStack.of(_of(&"ore"), 6)), 6)
	f.advance_to(60.0)
	check(f.work.output == null, "half way")
	f.advance_to(121.0)
	check_eq(f.work.output.n, 1)
	f.advance_to(240.5)
	check_eq(f.work.output.n, 2, "two bars in 240 minutes")
	check(f.work.inputs[0] == null, "all ore used")


func test_t_15_4_the_second_bar_waits_for_fuel() -> void:
	var f := _fire("shaft", _coal(2))
	f.work.put(ItemStack.of(_of(&"ore"), 6))
	f.advance_to(400.0)
	check_eq(f.work.output.n, 1, "one bar of two pieces of coal")
	check(f.work.inputs[0] == null, "the second one's ore is in the fire already")
	check(f.work.running != null, "and it waits")
	f.state = FireSource.State.BURNING
	f.fuel = [[&"coal", 60.0, &"H"], [&"coal", 60.0, &"H"]]
	f.advance_to(521.0)
	check_eq(f.work.output.n, 2, "goes on when it is hot again")


func test_t_15_5_lime_and_clay_need_a_big_fire() -> void:
	var f := _fire("dome", _wood(4))
	f.work.put(ItemStack.of(_of(&"lime"), 8))
	f.work.put(ItemStack.of(_of(&"clay"), 2))
	for t in range(10, 200, 10):
		f.advance_to(t)
	f.fuel.append([&"wood", 60.0, &"F"])
	f.fuel.append([&"wood", 60.0, &"F"])
	f.fuel.append([&"wood", 60.0, &"F"])
	for t in range(200, 370, 10):
		f.advance_to(t)
	check_eq(f.work.output.n, 4)
	var small := _fire("dome", _wood(0))
	small.fuel = [[&"wood", 25.0, &"F"]]
	small.work.put(ItemStack.of(_of(&"lime"), 4))
	small.work.put(ItemStack.of(_of(&"clay"), 1))
	small.advance_to(20.0)
	check(small.work.running == null, "not hot enough")


func test_waits_for_room_and_clears() -> void:
	var f := _fire("dome", _wood(8))
	f.work.output = ItemStack.of(_of(&"mix"), 1)
	f.work.put(ItemStack.of(_of(&"wood"), 4))
	f.advance_to(100.0)
	check(f.work.is_blocked(), "something else lies in the way")
	check_eq(f.work.take_output().n, 1)
	f.advance_to(191.0)
	check_eq(f.work.output.def.id, &"coal")
	check(not f.work.is_clear())
	f.work.take_output()
	check(f.work.is_clear())


func test_a_tap_feeds_the_fire_before_the_chamber() -> void:
	var f := _fire("dome", _wood(1))
	var wood := ItemStack.of(_of(&"wood"), 6)
	check_eq(FireActions.tap_prompt(f, wood), "prompt.add_fuel")
	FireActions.tap(f, wood, 0.0, _of)
	check_eq(f.fuel.size(), 2, "120 minutes last for one batch")
	check_eq(FireActions.tap_prompt(f, wood), "prompt.put_in")
	FireActions.tap(f, wood, 0.0, _of)
	check_eq(wood.n, 0)
	check_eq((f.work.inputs[0] as ItemStack).n, 5)
	f.work.inputs = [ItemStack.of(_of(&"lime"), 4), null]
	FireActions.tap(f, ItemStack.of(_of(&"wood"), 1), 0.0, _of)
	check_eq(f.fuel.size(), 3, "beside lime it goes on the fire")
	check(f.work.inputs[1] == null, "and leaves room for the clay")
	f.work.output = ItemStack.of(_of(&"coal"), 3)
	check_eq((FireActions.tap(f, null, 0.0, _of).give as ItemStack).n, 3, "empty hands take it")


func test_saved_and_restored() -> void:
	var f := _fire("shaft", _coal(4))
	f.work.put(ItemStack.of(_of(&"ore"), 7))
	f.advance_to(150.0)
	var saved: Dictionary = str_to_var(var_to_str(f.to_save()))
	var g := _fire("shaft", _coal(0))
	check(g.load_save(saved, _of))
	check_eq(g.work.output.n, 1)
	check_eq((g.work.inputs[0] as ItemStack).n, 1)
	check_near(g.work.gmin, 30.0, 0.01)
	g.advance_to(241.0)
	check_eq(g.work.output.n, 2)
