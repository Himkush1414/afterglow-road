extends TestCase
## The title card of special places: when it speaks, and that it goes.

const PLACES := [
	{"id": "one", "map": [100.0, 100.0], "r_m": 20.0, "title": "ONE", "line": "first"},
	{"id": "two", "map": [400.0, 100.0], "r_m": 30.0, "title": "TWO"},
]

var _world: WorldData
var _card: PlaceNotice


func before_each() -> void:
	_world = WorldData.new()
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))
	_card = PlaceNotice.new()
	tree.root.add_child(_card)
	_card.setup(_world, PLACES, Callable())


func after_each() -> void:
	_card.free()
	_world.free()


func _at(x: float) -> Vector3:
	return _world.map_to_world(Vector3(x, 0.0, 100.0))


func test_speaks_inside_the_circle_only() -> void:
	_card.look(_at(200.0), 0.5)
	check_eq(_card.shown_title(), "", "between the places")
	_card.look(_at(115.0), 0.5)
	check_eq(_card.shown_title(), "ONE", "in the first")
	_card.look(_at(390.0), 0.5)
	check_eq(_card.shown_title(), "TWO", "in the second")


func test_goes_by_itself() -> void:
	_card.look(_at(100.0), 0.5)
	for k in 100:
		_card.advance(0.1)
	check_eq(_card.shown_title(), "", "gone")
	check_eq(PlaceNotice.ease_in(0.0, 0.0), 0.0, "starts invisible")
	check_eq(PlaceNotice.ease_in(3.0, 0.0), 1.0, "full in the middle")


func test_does_not_repeat_at_the_edge() -> void:
	_card.look(_at(115.0), 0.5)
	for k in 100:
		_card.advance(0.1)
	_card.look(_at(123.0), 0.5)
	_card.look(_at(115.0), 0.5)
	check_eq(_card.shown_title(), "", "walking along the edge")
	_card.look(_at(200.0), 0.5)
	_card.look(_at(115.0), 0.5)
	check_eq(_card.shown_title(), "", "back after a moment")
	_card.look(_at(200.0), 0.5)
	_card.look(_at(200.0), PlaceNotice.AGAIN_S)
	_card.look(_at(115.0), 0.5)
	check_eq(_card.shown_title(), "ONE", "back after a long time")
