extends TestCase
## Structure (16 §3): one key per wall, places in the grid, what a slot
## refuses, stairs that fill two cells, and the save round trip.

const T := Structure.Place

var _s: Structure


func before_each() -> void:
	_s = Structure.new()


func _def(slot: String, id := "") -> PieceDef:
	var d := PieceDef.new()
	d.id = StringName(id if id != "" else slot)
	d.slot = StringName(slot)
	d.hp = 200
	d.stages = 1
	d.support_base = 100.0 if id == "foundation" else -1.0
	return d


func _near(a: Vector3, b: Vector3) -> bool:
	return a.distance_to(b) < 1e-4


func test_places_in_the_grid() -> void:
	check(_near(Structure.place(Vector4i(0, 0, 0, T.TILE)).origin, Vector3(1, 0, 1)), "tile")
	check(_near(Structure.place(Vector4i(1, 2, 1, T.NORTH)).origin, Vector3(3, 3, 4)), "north")
	var west := Structure.place(Vector4i(1, 2, 0, T.WEST))
	check(_near(west.origin, Vector3(2, 0, 5)), "west")
	check(absf(west.basis.x.z) > 0.999, "a west wall runs along z")
	check(_near(Structure.place(Vector4i(2, 1, 2, T.CORNER)).origin, Vector3(4, 6, 2)), "corner")


func test_a_direction_is_where_it_rises() -> void:
	for dir in 4:
		var rise := -Structure.place(Vector4i(0, 0, 0, T.ROOF), dir).basis.z
		var way := Structure.WAYS[dir]
		check(_near(rise, Vector3(way.x, 0, way.y)), "direction %d: %s" % [dir, rise])


func test_the_grid_turns_with_its_structure() -> void:
	_s.xform = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(100, 10, 50))
	var got := _s.world_place(Vector4i(0, 0, 0, T.TILE)).origin
	check(_near(got, Vector3(101, 10, 49)), str(got))


func test_a_slot_takes_its_kind_once() -> void:
	var wall := _def("edge")
	var key := Vector4i(0, 0, 0, T.NORTH)
	check(_s.put(wall, key) != null)
	check_eq(_s.refusal(wall, key), "taken")
	check_eq(_s.refusal(wall, Vector4i(0, 0, 0, T.TILE)), "slot")
	check_eq(_s.refusal(_def("free"), key), "slot", "free pieces have no slot")
	check_eq(_s.refusal(wall, Vector4i(0, 0, 0, T.WEST)), "")
	_s.remove(_s.at(key))
	check_eq(_s.refusal(wall, key), "", "free again")


func test_stairs_fill_two_cells_and_need_their_opening() -> void:
	var stairs := _def("cell_stairs")
	var tile := _def("cell_floor")
	var east := 1
	check(_s.put(stairs, Vector4i(0, 0, 0, T.STAIRS), east) != null)
	check_eq(_s.pieces.size(), 2)
	check_eq(_s.all().size(), 1, "one piece")
	check_eq(_s.refusal(stairs, Vector4i(1, 0, 0, T.STAIRS), east), "taken")
	check_eq(_s.refusal(tile, Vector4i(1, 0, 1, T.TILE)), "taken", "no tile over the stairs")
	check_eq(_s.refusal(tile, Vector4i(2, 0, 1, T.TILE)), "")
	_s.remove(_s.at(Vector4i(1, 0, 0, T.STAIRS)))
	check(_s.pieces.is_empty(), "both cells free")
	_s.put(tile, Vector4i(1, 0, 1, T.TILE))
	check_eq(_s.refusal(stairs, Vector4i(0, 0, 0, T.STAIRS), east), "taken", "a tile in the way")


func test_no_more_than_the_limit() -> void:
	var tile := _def("cell_floor")
	for i in Structure.MAX_PIECES:
		_s.put(tile, Vector4i(i, 0, 1, T.TILE))
	check_eq(_s.refusal(tile, Vector4i(-1, 0, 1, T.TILE)), "full")


func test_foundations_lie_on_the_ground_and_floors_above() -> void:
	var base := _def("cell_floor", "foundation")
	check_eq(_s.refusal(base, Vector4i(0, 0, 0, T.TILE)), "")
	check_eq(_s.refusal(base, Vector4i(0, 0, 1, T.TILE)), "slot")
	check_eq(_s.refusal(_def("cell_floor"), Vector4i(0, 0, 0, T.TILE)), "slot")


func test_save_round_trip() -> void:
	var defs := {&"edge": _def("edge"), &"cell_stairs": _def("cell_stairs")}
	var wall := _s.put(defs[&"edge"], Vector4i(-3, 4, 1, T.WEST), 0, [{"item": "peg", "qty": 4}], 7)
	wall.hp = 55.0
	wall.state = {"open": true}
	_s.put(defs[&"cell_stairs"], Vector4i(0, 0, 0, T.STAIRS), 2, [], 8)
	var saved: Array = JSON.parse_string(JSON.stringify(_s.to_save()))
	var back := Structure.new()
	check(back.load_save(saved, func(id: StringName) -> PieceDef: return defs[id]).is_empty())
	check_eq(JSON.parse_string(JSON.stringify(back.to_save())), saved)
	check_eq(back.at(Vector4i(-3, 4, 1, T.WEST)).hp, 55.0)
	check(back.at(Vector4i(0, 1, 0, T.STAIRS)) != null, "stairs fill both cells again")


func test_unknown_pieces_give_back_what_was_paid() -> void:
	_s.put(_def("edge", "gone"), Vector4i(0, 0, 0, T.NORTH), 0, [{"item": "peg", "qty": 4}])
	var back := Structure.new()
	var lost := back.load_save(_s.to_save(), func(_id: StringName) -> PieceDef: return null)
	check_eq(lost, [{"item": "peg", "qty": 4}])
	check(back.pieces.is_empty())
