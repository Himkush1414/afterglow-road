extends TestCase
## The air of a kind of land.

const CFG := {
	"biomes": [8.0],
	"reach_m": 40.0,
	"seconds": 3.0,
	"visibility_m": 300.0,
	"colour": "#5F7A74",
	"tint": 0.8,
	"exposure": 0.7
}

var _h: PlaceHaze


func before_each() -> void:
	_h = PlaceHaze.new()
	_h.cfg = CFG
	_h.biome_at = func(x: float, _z: float) -> int: return 8 if x < 0.0 else 2


func test_starts_as_the_land_one_stands_in() -> void:
	check(_h.follow(0.016, Vector3(-200, 0, 0)), "told once")
	check_near(_h.amount, 1.0, 1e-6)
	check(not _h.follow(0.016, Vector3(-200, 0, 0)), "nothing new to tell")


func test_comes_and_goes_slowly() -> void:
	_h.follow(0.016, Vector3(70, 0, 0))
	check_near(_h.amount, 0.0, 1e-6)
	check_near(_h.density(3.0), 0.0, 1e-9)
	check_near(_h.light(), 1.0, 1e-9)
	_h.follow(0.05, Vector3(20, 0, 0))
	_h.follow(0.05, Vector3(-30, 0, 0))
	check(_h.amount > 0.0 and _h.amount < 0.05, "no jump: %.3f" % _h.amount)
	for i in 400:
		_h.follow(0.05, Vector3(-60, 0, 0))
	check_near(_h.amount, 1.0, 0.01)
	check_near(_h.density(3.0), 0.01, 0.0002)
	check_near(_h.light(), 0.7, 0.005)


func test_the_edge_of_the_land_has_part_of_it() -> void:
	var share := _h.share_at(Vector3(5, 0, 0))
	check(share > 0.2 and share < 0.8, "half in, half out: %.2f" % share)


func test_open_ground_and_the_air_above_are_clear() -> void:
	var wood := Vector3(-200, 0, 0)
	_h.ground_at = func(_x: float, _z: float) -> float: return 0.0
	check_near(_h.share_at(wood), 1.0, 1e-6)
	check_near(_h.share_at(wood + Vector3.UP * 80.0), 0.0, 1e-6, "above the crowns")
	_h.cover_at = func(_x: float, _z: float) -> float: return 0.0
	check_near(_h.share_at(wood), 0.0, 1e-6, "a clearing")


func test_who_is_moved_far_away_takes_no_haze_along() -> void:
	_h.follow(0.016, Vector3(-200, 0, 0))
	check(_h.follow(0.016, Vector3(500, 0, 0)), "told at once")
	check_near(_h.amount, 0.0, 1e-6)


func test_colour_follows_the_day() -> void:
	_h.follow(0.016, Vector3(-200, 0, 0))
	var day := _h.colour(Color(0.7, 0.75, 0.8))
	var night := _h.colour(Color(0.02, 0.02, 0.03))
	check(day.g > day.r, "takes the colour of the haze")
	check(night.get_luminance() < 0.05, "stays dark at night")


func test_without_numbers_nothing_happens() -> void:
	var none := PlaceHaze.new()
	check(not none.follow(1.0, Vector3.ZERO), "nothing to tell")
	check_near(none.light(), 1.0, 1e-9)
	check_near(none.density(3.0), 0.0, 1e-9)
