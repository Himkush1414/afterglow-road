extends TestCase
## The mixing trough (15 §4.5, T-15-6) with made-up numbers.

const CFG := {
	"water": ["rain", "tea"],
	"most_units": 8,
	"most_water_l": 4.0,
	"wet_gmin": 120.0,
	"clear_hits": 3
}

var _t: TroughMix


func before_each() -> void:
	_t = _trough()


func _trough() -> TroughMix:
	var r := RecipeDef.new()
	r.qty = 4
	r.inputs = [
		[{"item": "lime", "qty": 1}],
		[{"item": "grit", "qty": 2}],
		[{"item": "rain", "qty": 2}, {"item": "tea", "qty": 2}],
	]
	var t := TroughMix.new()
	check(t.setup(r, CFG), "setup")
	return t


func _stack(id: String, n: int) -> ItemStack:
	var d := ItemDef.new()
	d.id = StringName(id)
	d.stack = 10
	return ItemStack.of(d, n)


func _fill(batches: int) -> void:
	_t.put(_stack("lime", batches))
	_t.put(_stack("grit", 2 * batches))
	_t.pour(2.0 * batches)


func test_it_takes_only_what_the_recipe_needs() -> void:
	check_eq(_t.needs(), {&"lime": 1, &"grit": 2})
	check_eq(_t.put(_stack("wood", 3)), 0, "no use for wood")
	var grit := _stack("grit", 7)
	check_eq([_t.put(grit), grit.n], [7, 0])
	grit = _stack("grit", 7)
	check_eq([_t.put(grit), grit.n], [3, 4], "one stack of each")
	check_eq([_t.take(&"grit"), _t.take(&"grit")], [10, 0], "and out again")
	check_eq([_t.pour(3.0), _t.pour(3.0)], [3.0, 1.0], "the water it holds")


func test_a_batch_uses_its_materials() -> void:
	check_eq(_t.refusal(0.0), TroughMix.MISSING)
	_fill(1)
	_t.water_l = 1.5
	check_eq(_t.refusal(0.0), TroughMix.DRY)
	check(not _t.mix(0.0), "too little water")
	check_eq([_t.stores[&"lime"], _t.units], [1, 0], "nothing used")
	_t.pour(0.5)
	check(_t.mix(0.0), "mixed")
	check_eq([_t.stores, _t.water_l, _t.units], [{}, 0.0, 4], "4 units of one batch")
	_fill(2)
	check(_t.mix(1.0), "a second batch")
	check_eq(_t.refusal(1.0), TroughMix.FULL)


func test_t_15_6_what_is_left_sets_hard() -> void:
	_fill(2)
	_t.mix(10.0)
	_t.mix(100.0)
	check_eq(_t.draw(3, 129.0), 3, "still wet")
	check_eq(_t.ready(129.9), 5)
	check_eq(_t.draw(3, 130.0), 0, "120 minutes after the first batch, not the second")
	check(_t.hardened, "hard")
	_fill(1)
	check_eq(_t.refusal(131.0), TroughMix.HARD)
	check_eq([_t.hit(), _t.hit(), _t.hit()], [false, false, true], "three hits")
	check_eq([_t.units, _t.hardened, _t.hit()], [0, false, false], "empty again")
	check(_t.mix(140.0), "ready for the next")
	check_eq(_t.expires_gmin, 260.0, "with its own time")


func test_an_emptied_trough_starts_a_new_time() -> void:
	_fill(2)
	_t.mix(0.0)
	check_eq(_t.draw(9, 50.0), 4, "all there is")
	_t.mix(50.0)
	check_eq(_t.ready(169.0), 4)


func test_save_and_load() -> void:
	_fill(2)
	_t.mix(0.0)
	_t.advance(200.0)
	_t.hit()
	var saved: Dictionary = JSON.parse_string(JSON.stringify(_t.to_save()))
	saved.stores["old"] = 3
	var back := _trough()
	back.load_save(saved)
	check_eq(back.to_save(), _t.to_save(), "all of it, without what is unknown now")
	check(not back.hit() and back.hit(), "two more hits")
	back.load_save({})
	check_eq([back.units, back.stores], [0, {}], "nothing saved")


func test_setup_refuses_missing_numbers() -> void:
	check(not TroughMix.new().setup(null, CFG))
	check(not TroughMix.new().setup(RecipeDef.new(), {}))
