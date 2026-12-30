extends TestCase
## Where a chosen piece goes (16 §2, §3): new buildings and their ground
## (T-16-8), joining a grid, the nearest free place, turning, reasons.

const T := Structure.Place
const EYE := Vector3(1.0, 1.6, 6.0)

var _snap: BuildSnap
var _s: Structure
var _slope := 0.0


func before_each() -> void:
	_slope = 0.0
	_snap = BuildSnap.new()
	_snap.height_at = func(x: float, _z: float) -> float: return x * _slope
	_s = Structure.new()
	_s.put(_def("cell_floor", 0.2, 100.0), Vector4i(0, 0, 0, T.TILE))


func _def(slot: String, height := 3.0, base := -1.0, opening := "") -> PieceDef:
	var d := PieceDef.new()
	d.id = StringName(slot)
	d.slot = StringName(slot)
	d.size_m = Vector3(2.0, height, 0.2)
	d.support_base = base
	d.support_v = 20.0
	d.support_h = 30.0
	d.stages = 1
	d.opening = StringName(opening)
	return d


func _look(def: PieceDef, at: Vector3, turns := 0, eye := EYE) -> BuildSnap.Spot:
	return _snap.find([_s] as Array[Structure], {_s: Support.values(_s)}, def, eye, at, turns)


func test_t_16_8_a_foundation_needs_fairly_even_ground() -> void:
	var base := _def("cell_floor", 0.5, 100.0)
	var far := Vector3(40, 0, 40)
	_slope = tan(deg_to_rad(10.0))
	var spot := _look(base, far + Vector3(0, far.x * _slope, 0), 0, far + Vector3(0, 9, 4))
	check(spot.structure == null, "a new building")
	check_eq(spot.reason, "", "10 degrees")
	var high := (far.x + 1.0) * _slope
	check_near(spot.pose.origin.y, high + BuildSnap.TOP_M, 0.01)
	_slope = tan(deg_to_rad(45.0))
	spot = _look(base, far + Vector3(0, far.x, 0), 0, far + Vector3(0, 45, 4))
	check_eq(spot.reason, BuildSnap.UNEVEN, "45 degrees")


func test_the_grid_of_a_new_building_starts_under_its_foundation() -> void:
	var base := _def("cell_floor", 0.5, 100.0)
	var spot := _look(base, Vector3(40, 0, 40), 2, Vector3(40, 2, 44))
	var grid := Structure.new()
	grid.xform = spot.xform
	check(grid.world_place(spot.key).is_equal_approx(spot.pose), "the same place")
	check_near(spot.pose.basis.get_euler().y, -2.0 * BuildSnap.YAW_STEP, 1e-4, "clockwise")


func test_a_foundation_near_a_building_joins_it() -> void:
	var spot := _look(_def("cell_floor", 0.5, 100.0), Vector3(2.8, 0, 1.2))
	check_eq(spot.structure, _s)
	check_eq(spot.key, Vector4i(1, 0, 0, T.TILE))


func test_a_wall_goes_to_the_side_one_looks_at() -> void:
	var wall := _def("edge")
	check_eq(_look(wall, Vector3(1, 0.2, 2.0)).key, Vector4i(0, 1, 0, T.NORTH), "the near side")
	check_eq(_look(wall, Vector3(0.1, 0.2, 1.0)).key, Vector4i(0, 0, 0, T.WEST), "the left side")
	_s.put(wall, Vector4i(0, 1, 0, T.NORTH))
	var next := _look(wall, Vector3(1, 0.2, 2.0))
	check(next.reason == "" and next.key != Vector4i(0, 1, 0, T.NORTH), "not where one stands")
	var turned := _look(wall, Vector3(1, 0.2, 2.0), 1)
	check(turned.reason == "" and turned.key != next.key, "rotate goes to another place")


func test_nothing_holds_it() -> void:
	var tile := _look(_def("cell_floor", 0.2), Vector3(1, 3.0, 1))
	check_eq(tile.reason, BuildSnap.NO_SUPPORT)
	_s.put(_def("edge"), Vector4i(0, 0, 0, T.NORTH))
	tile = _look(_def("cell_floor", 0.2), Vector3(1, 3.0, 1))
	check_eq([tile.reason, tile.key], ["", Vector4i(0, 0, 1, T.TILE)])


func test_wet_cement_carries_nothing_yet() -> void:
	var wall := _def("edge")
	var poured := _s.at(Vector4i(0, 0, 0, T.TILE))
	poured.def.stages = 2
	poured.stage = 1
	check_eq(_look(wall, Vector3(1.0, 0.2, 2.0)).reason, BuildSnap.WET, "it says so")
	poured.stage = 2
	check_eq(_look(wall, Vector3(1.0, 0.2, 2.0)).reason, "", "set")


func test_roofs_rise_away_and_turn_by_quarters() -> void:
	_s.put(_def("edge"), Vector4i(0, 0, 0, T.NORTH))
	var roof := _def("cell_roof", 2.0)
	check_eq(_look(roof, Vector3(1, 4.0, 1)).dir, 0, "north, away from the eye")
	check_eq(_look(roof, Vector3(1, 4.0, 1), 1).dir, 1)
	check_eq(_look(roof, Vector3(1, 4.0, 1), -1).dir, 3)


func test_a_door_wants_a_doorway() -> void:
	var door := _def("door", 2.1)
	_s.put(_def("edge", 3.0, -1.0, "window"), Vector4i(0, 0, 0, T.WEST))
	check(_look(door, Vector3(1, 1, 2)) == null, "no doorway anywhere")
	_s.put(_def("edge", 3.0, -1.0, "door"), Vector4i(0, 1, 0, T.NORTH))
	check_eq(_look(door, Vector3(1, 1, 2)).key, Vector4i(0, 1, 0, T.HANGS_NORTH))


func test_what_stands_in_the_way() -> void:
	_snap.barred = func(_def: PieceDef, _pose: Transform3D) -> String: return BuildSnap.BLOCKED
	check_eq(_look(_def("edge"), Vector3(1, 0.2, 2.0)).reason, BuildSnap.BLOCKED)


func test_a_look_costs_little() -> void:
	var wall := _def("edge")
	for i in 8:
		for j in 8:
			_s.put(_def("cell_floor", 0.2, 100.0), Vector4i(i, j, 0, T.TILE))
			_s.put(wall, Vector4i(i, j, 0, T.NORTH))
	var have := {_s: Support.values(_s)}
	var best := INF
	for n in 5:
		var from := Time.get_ticks_usec()
		_snap.find([_s] as Array[Structure], have, wall, Vector3(8, 1.6, 12), Vector3(8, 1, 7))
		best = minf(best, (Time.get_ticks_usec() - from) / 1000.0)
	print("a look for a place: %.2f ms" % best)
	check(best < 5.0, "%.2f ms" % best)
