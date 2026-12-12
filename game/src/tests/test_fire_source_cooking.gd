extends TestCase
## A fire's grill and pot slots (09 §3.5) with the made-up numbers of
## test_fire_source: slots by type, only the hot minutes cook, saved with
## the fire.

const SRC := preload("res://src/tests/test_fire_source.gd")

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
	check(f.setup(SRC.CFG, "pit"), ", ".join(f.errors))
	return f


func _laid(fuel_pieces: int) -> FireSource:
	var f := _fire()
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("twig", 5.0, "K"))
	f.add(_item("twig", 5.0, "K"))
	for i in fuel_pieces:
		f.add(_item("wood", 20.0, "F"))
	return f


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


func test_cooking_is_saved_with_the_fire() -> void:
	var item_of := func(id: StringName) -> ItemDef: return _items.get(String(id))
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
	_item("done_raw", 0.0, "")
	var f := _laid(1)
	check(f.setup_cooking([recipe], item_of), "cooking")
	f.cooking.put(1, ItemStack.of(_item("raw", 0.0, "")))
	f.ignite(0.0)
	f.advance_to(20.0)
	var saved := f.to_save()
	var g := _fire()
	check(g.setup_cooking([recipe], item_of), "cooking")
	check(g.load_save(saved, item_of), "loads")
	check_eq(g.to_save(), saved, "round trip with the grill")
	f.advance_to(30.0)
	g.advance_to(30.0)
	check_eq((g.cooking.grill[1].stack as ItemStack).def.id, &"done_raw", "cooked on after loading")
	check_eq(g.to_save(), f.to_save(), "the same as never saved")


func test_a_type_without_slots_has_none() -> void:
	var f := FireSource.new()
	_fires.append(f)
	var cfg := SRC.CFG.duplicate(true)
	cfg.types.pit.erase("grill")
	cfg.types.pit.erase("pot")
	check(f.setup(cfg, "pit"), ", ".join(f.errors))
	check(f.setup_cooking([], func(_id: StringName) -> ItemDef: return null), "set up")
	check_eq([f.cooking.grill.size(), f.cooking.pots.size()], [0, 0], "no slots")
