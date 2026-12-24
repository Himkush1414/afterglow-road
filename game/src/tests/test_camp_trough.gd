extends TestCase
## The mixing trough as it stands in the world (15 §4.5).

const MIX := preload("res://src/tests/test_trough_mix.gd")

var _t: CampTrough
var _now := 0.0


func before_each() -> void:
	_now = 0.0
	var r := RecipeDef.new()
	r.qty = 4
	r.inputs = [[{"item": "lime", "qty": 1}], [{"item": "rain", "qty": 2}]]
	_t = CampTrough.new()
	check(_t.mix.setup(r, MIX.CFG), "setup")
	_t.clock_now = func() -> float: return _now
	tree.root.add_child(_t)
	_t.setup(Vector3(1.6, 0.5, 0.8))


func after_each() -> void:
	_t.free()


func _fill() -> void:
	_t.mix.stores[&"lime"] = 5
	_t.mix.pour(4.0)
	_t.mix.mix(_now)
	_t.refresh()


func test_the_mix_rises_in_it() -> void:
	check(not _t._surface.visible, "empty")
	_fill()
	var low := _t._surface.position.y
	check(_t._surface.visible and low > 0.1, "a batch shows")
	_t.mix.mix(_now)
	_t.refresh()
	check(_t._surface.position.y > low + 0.05, "a second one is higher")
	check(_t._surface.position.y < 0.5, "and stays under the brim")


func test_a_hammer_clears_what_has_set() -> void:
	_fill()
	check(ToolTarget.of(_t) == null, "nothing to strike while it is wet")
	_now = 120.0
	_t.refresh()
	var target := ToolTarget.of(_t)
	check(target != null and target.tool_class == &"hammer", "a hammer is needed")
	target.struck.emit(1.0, Vector3.ZERO)
	check_near(float(target.about.call().left), 2.0 / 3.0, 0.001)
	target.struck.emit(1.0, Vector3.ZERO)
	check(_t.mix.hardened, "not yet")
	target.struck.emit(1.0, Vector3.ZERO)
	check(not _t.mix.hardened and not _t._surface.visible, "empty again")
	check(_t.target == null, "nothing left to strike")


func test_it_knows_what_lies_in_it() -> void:
	check_eq(_t.contents(), [])
	_fill()
	check_eq(_t.contents(), [{"item": "lime", "qty": 4}])
