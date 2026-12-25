extends TestCase
## Support (16 §4) with the numbers of the plan's table: how high walls stack,
## how far floors reach (T-16-1), what falls when something goes (T-16-2),
## wet cement, and the time for a full structure.

const T := Structure.Place
const TIMBER := Vector2(20.0, 30.0)
const CEMENT := Vector2(10.0, 18.0)

var _s: Structure


func before_each() -> void:
	_s = Structure.new()
	_s.put(_def("cell_floor", Vector2.ZERO, 100.0), Vector4i(0, 0, 0, T.TILE))


func _def(slot: String, cost: Vector2, base := -1.0, stages := 1) -> PieceDef:
	var d := PieceDef.new()
	d.id = StringName(slot)
	d.slot = StringName(slot)
	d.support_base = base
	d.support_v = cost.x
	d.support_h = cost.y
	d.stages = stages
	return d


func _value(def: PieceDef, key: Vector4i) -> float:
	return Support.value_at(_s, Support.values(_s), def, key)


## Puts pieces at first + step * n while they stand; their values.
func _build(def: PieceDef, first: Vector4i, step: Vector4i) -> Array:
	var got := []
	var key := first
	while got.size() < 20 and _value(def, key) > 0.0:
		got.append(_value(def, key))
		check(_s.put(def, key) != null, str(key))
		key += step
	return got


func test_t_16_1_walls_stack() -> void:
	var up := Vector4i(0, 0, 1, 0)
	var timber := _build(_def("edge", TIMBER), Vector4i(0, 0, 0, T.NORTH), up)
	check_eq(timber, [80.0, 60.0, 40.0, 20.0], "timber: 4 high")
	var cement := _build(_def("edge", CEMENT), Vector4i(0, 0, 0, T.WEST), up)
	check_eq(cement.size(), 9, "cement: 9 high")


func test_t_16_1_floors_reach() -> void:
	_s.put(_def("edge", TIMBER), Vector4i(0, 0, 0, T.NORTH))
	var out := _build(_def("cell_floor", TIMBER), Vector4i(0, 0, 1, T.TILE), Vector4i(0, 1, 0, 0))
	check_eq(out, [60.0, 30.0], "timber: 2 tiles")
	_s.put(_def("edge", CEMENT), Vector4i(0, 0, 0, T.WEST))
	var far := _build(_def("cell_floor", CEMENT), Vector4i(-1, 0, 1, T.TILE), Vector4i(-1, 0, 0, 0))
	check_eq(far, [80.0, 62.0, 44.0, 26.0, 8.0], "cement: 5 tiles")


func test_values_agree_with_what_was_promised() -> void:
	var wall := _s.put(_def("edge", TIMBER), Vector4i(0, 1, 0, T.NORTH))
	_s.put(_def("cell_floor", TIMBER), Vector4i(0, 1, 1, T.TILE))
	_s.put(_def("cell_floor", TIMBER), Vector4i(0, 2, 1, T.TILE))
	_s.put(_def("cell_roof", TIMBER), Vector4i(0, 0, 1, T.ROOF))
	var have := Support.values(_s)
	check_eq(have[wall.key], 80.0)
	check_eq(have[Vector4i(0, 1, 1, T.TILE)], 60.0)
	check_eq(have[Vector4i(0, 2, 1, T.TILE)], 30.0)
	check_eq(have[Vector4i(0, 0, 1, T.ROOF)], 60.0)


func test_foundations_side_by_side_keep_their_value() -> void:
	var base := _def("cell_floor", Vector2(-1.0, -1.0), 100.0)  # as in the piece table
	for i in 3:
		_s.put(base, Vector4i(i + 1, 0, 0, T.TILE))
	var have := Support.values(_s)
	for i in 4:
		check_eq(have[Vector4i(i, 0, 0, T.TILE)], 100.0)


func test_a_door_hangs_in_its_wall() -> void:
	var door := _def("door", Vector2(-1.0, -1.0))
	var key := Vector4i(0, 0, 0, T.HANGS_NORTH)
	check_eq(_value(door, key), 0.0, "no wall")
	_s.put(_def("edge", TIMBER), Vector4i(0, 0, 0, T.NORTH))
	check_eq(_value(door, key), 80.0)


func test_t_16_2_what_loses_its_hold_falls_in_waves() -> void:
	var wall := _s.put(_def("edge", TIMBER), Vector4i(0, 0, 0, T.NORTH))
	var near := _s.put(_def("cell_floor", TIMBER), Vector4i(0, 0, 1, T.TILE))
	var far := _s.put(_def("cell_floor", TIMBER), Vector4i(0, 1, 1, T.TILE))
	var upper := _s.put(_def("edge", TIMBER), Vector4i(0, 0, 1, T.NORTH))
	var other := _s.put(_def("edge", TIMBER), Vector4i(0, 0, 0, T.WEST))
	check(Support.falling(_s).is_empty(), "all of it stands")
	_s.remove(other)
	check(Support.falling(_s).is_empty(), "the other wall still holds")
	_s.remove(wall)
	var waves := Support.falling(_s)
	if check_eq(waves.size(), 2):
		check(near in waves[0] and far in waves[0] and waves[0].size() == 2, "both tiles")
		check_eq(waves[1], [upper], "then the wall on them")


func test_wet_cement_stands_but_holds_nothing() -> void:
	var wet := _s.put(_def("edge", CEMENT, -1.0, 2), Vector4i(0, 0, 0, T.NORTH))
	wet.stage = 1
	var tile := _def("cell_floor", TIMBER)
	check_eq(Support.values(_s)[wet.key], 90.0)
	check_eq(_value(tile, Vector4i(0, 0, 1, T.TILE)), 0.0)
	wet.stage = 2
	check_eq(_value(tile, Vector4i(0, 0, 1, T.TILE)), 70.0, "cured")


func test_a_full_structure_is_worked_out_quickly() -> void:
	var base := _def("cell_floor", Vector2.ZERO, 100.0)
	var wall := _def("edge", TIMBER)
	var tile := _def("cell_floor", TIMBER)
	for i in 10:
		for j in 10:
			_s.put(base, Vector4i(i, j, 0, T.TILE))
			for k in 2:
				_s.put(wall, Vector4i(i, j, k, T.NORTH))
				_s.put(wall, Vector4i(i, j, k, T.WEST))
			_s.put(tile, Vector4i(i, j, 1, T.TILE))
	check_eq(_s.all().size(), Structure.MAX_PIECES)
	var best := INF
	# other work on the machine can only make it slower: the best run counts
	for n in 60:
		if best < 20.0:
			break
		var from := Time.get_ticks_usec()
		var have := Support.values(_s)
		best = minf(best, (Time.get_ticks_usec() - from) / 1000.0)
		check_eq(have.size(), Structure.MAX_PIECES)
	print("support of %d pieces: %.2f ms" % [Structure.MAX_PIECES, best])
	check(best < 20.0, "%.2f ms" % best)
