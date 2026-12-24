extends TestCase
## Smoke of an open fire in a closed room (09 §3.5, T-09-10): it fills the
## storey while everything is shut and leaves through an open door.

const PLACES := preload("res://src/tests/test_fire_place.gd")
const BUILT := preload("res://src/tests/test_build_system.gd")
const T := Structure.Place
const CFG := {"smoke_fill_s": 60.0, "smoke_clear_s": 5.0, "warmth_enclosure": 0.7}

var _b: BUILT
var _fires: PLACES
var _fire: FirePlace
var _smoke: SmokyRooms
var _at: Vector3
var _around := ["timber", 1.0]


func before_each() -> void:
	_b = BUILT.new()
	_b.tree = tree
	_b.before_each()
	_fires = PLACES.new()
	_fires.tree = tree
	_fires.before_each()
	_around = ["timber", 1.0]
	_b._put("base", Vector4i(0, 0, 0, T.TILE))
	_b._put("door_wall", Vector4i(0, 0, 0, T.NORTH))
	_b._put("door", Vector4i(0, 0, 0, T.HANGS_NORTH))
	_at = _b._b.structures[0].xform * Vector3(1, 0, 1)
	_fire = _fires._place()
	_fire.global_position = _at
	_smoke = SmokyRooms.new()
	_smoke.setup(CFG, _b._b, func(_p: Vector3) -> Array: return _around)
	tree.root.add_child(_smoke)


func after_each() -> void:
	_smoke.free()
	_fires.after_each()
	_b.after_each()


func _burn() -> void:
	_fire.fire.state = FireSource.State.BURNING


func _wait(seconds: int, pos := _at) -> float:
	for i in seconds:
		_smoke.advance(1.0, pos)
	return _smoke.thickness


func test_rooms_are_storeys_with_a_floor() -> void:
	var s := _b._b.structures[0]
	check_eq(_b._b.room_at(_at), [s, 0])
	check_eq(_b._b.room_at(s.xform * Vector3(1, 0, 3)), [], "beside the house")
	check(_b._b.is_shut(s, 0), "its door is shut")
	check(_b._b.is_shut(s, 1), "nothing open upstairs")
	_b._put("window_wall", Vector4i(0, 0, 0, T.WEST))
	check(not _b._b.is_shut(s, 0), "a window without a shutter")


func test_t_09_10_smoke_fills_a_shut_room_and_leaves_by_the_door() -> void:
	_burn()
	check(_wait(50) > 0.7, "getting thick")
	check(_smoke.thickness < 1.0, "not full before a minute")
	check_eq(_wait(1, _at + Vector3(30, 0, 0)), 0.0, "none outside")
	check_eq(_wait(12), 1.0, "full after a minute")
	var s := _b._b.structures[0]
	_b._b.leaf_of(s, s.at(Vector4i(0, 0, 0, T.HANGS_NORTH))).gather()
	check(_wait(1) < 1.0, "clearing at once")
	check_eq(_wait(4), 0.0, "clear within 5 s of opening the door")
	check(_smoke.rooms.is_empty(), "nothing kept")


func test_what_makes_no_smoke_indoors() -> void:
	check_eq(_wait(70), 0.0, "a cold fire")
	_burn()
	_fire.vented = true
	check_eq(_wait(70), 0.0, "a hearth with its flue")
	_fire.vented = false
	_around = ["timber", 0.5]
	check_eq(_wait(70), 0.0, "half the walls are missing")
	_around = ["", 0.3]
	check_eq(_wait(70), 0.0, "no roof")
	_around = ["timber", 1.0]
	check_eq(_wait(70), 1.0, "the same fire in a closed room")
	_fire.fire.state = FireSource.State.EMBERS
	check_eq(_wait(5), 0.0, "embers no longer feed it")


func test_without_numbers_it_is_off() -> void:
	_smoke.setup({}, _b._b, func(_p: Vector3) -> Array: return _around)
	_burn()
	check_eq(_wait(70), 0.0)
