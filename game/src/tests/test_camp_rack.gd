extends TestCase
## Drying racks and rain barrels (15 §4, 12 §6): worked out from the clock,
## so looking late gives what looking often gives; saving keeps them.

const DRY_GMIN := 100.0

var _now := 0.0
var _rack: CampRack
var _barrel: CampBarrel


func before_each() -> void:
	_now = 0.0
	_rack = CampRack.new()
	_rack.clock_now = func() -> float: return _now
	_rack.setup(&"frame", [_recipe(&"wet", &"dry")], 3, Vector3(2.0, 1.5, 0.5))
	tree.root.add_child(_rack)
	_barrel = CampBarrel.new()
	_barrel.clock_now = func() -> float: return _now
	tree.root.add_child(_barrel)


func after_each() -> void:
	_rack.free()
	_barrel.free()


func _recipe(from: StringName, to: StringName) -> RecipeDef:
	var r := RecipeDef.new()
	r.station = &"frame"
	r.output = to
	r.qty = 2
	r.time = DRY_GMIN
	r.time_unit = &"gmin"
	r.inputs = [[{"item": String(from), "qty": 1}]]
	return r


func test_only_what_dries_is_hung_and_only_while_there_is_room() -> void:
	check(not _rack.hang(&"stone"), "a stone does not dry")
	for i in 3:
		check(_rack.hang(&"wet"), "place %d" % i)
	check(not _rack.hang(&"wet"), "full")


func test_each_piece_dries_by_itself() -> void:
	_rack.hang(&"wet")
	_now = 60.0
	_rack.hang(&"wet")
	check_near(_rack.next_gmin(), 40.0, 0.001)
	check_eq(_rack.take_dry(), [], "too early")
	_now = 100.0
	check_eq(_rack.take_dry(), [{"item": &"dry", "qty": 2}] as Array[Dictionary])
	check_near(_rack.next_gmin(), 60.0, 0.001, "the other one goes on")
	_now = 500.0
	check_eq(_rack.take_dry().size(), 1)
	check_near(_rack.next_gmin(), -1.0, 0.001, "nothing is left")


func test_a_rack_is_saved_and_gives_back_what_hangs() -> void:
	_rack.hang(&"wet")
	_now = 90.0
	_rack.hang(&"wet")
	var saved := _rack.to_save()
	_rack.load_save(saved + [["gone", 1.0], 5])
	check_eq(_rack.to_save(), saved, "without what the content no longer has")
	_now = 110.0
	check_eq(
		_rack.contents(),
		[{"item": &"dry", "qty": 2}, {"item": "wet", "qty": 1}] as Array[Dictionary]
	)


func test_a_barrel_fills_only_while_it_rains() -> void:
	_barrel.rain_at = func(t: float) -> float: return 1.0 if t > 60.0 and t < 90.0 else 0.0
	_barrel.look_in(0.0)
	_barrel.look_in(60.0)
	check_near(_barrel.liters, 0.0, 0.001, "dry")
	_barrel.look_in(200.0)
	check_near(_barrel.liters, 30.0 * CampBarrel.LITERS_PER_GMIN, 0.01, "half an hour of rain")
	_barrel.rain_at = func(_t: float) -> float: return 1.0
	_barrel.look_in(4000.0)
	check_near(_barrel.liters, _barrel.room_l, 0.001, "never over its rim")
	check_near(_barrel.sip(0.25), 0.25, 0.001)
	check_near(_barrel.liters, _barrel.room_l - 0.25, 0.001)


func test_a_barrel_fills_a_bottle_with_clean_water() -> void:
	var def := ItemDef.new()
	def.effect = {"kind": "container", "liters": 2.0}
	var bottle := ItemStack.of(def)
	check(not _barrel.fill(bottle), "an empty barrel gives nothing")
	_barrel.liters = 1.5
	check(_barrel.fill(bottle), "what there is")
	check_near(bottle.liters, 1.5, 0.001)
	check(bottle.clean, "rain is clean")
	_barrel.load_save({"liters": 5.0, "since": 10.0})
	check_near(float(_barrel.to_save().liters), 5.0, 0.001)
