extends TestCase
## Getting used to shade and light.

const CFG := {"gain": 0.4, "dark_s": 4.0, "bright_s": 2.0}

var _e: EyeLight


func before_each() -> void:
	_e = EyeLight.new()
	_e.cfg = CFG
	_e.cover_at = func(x: float, _z: float) -> float: return 1.0 if x < 0.0 else 0.0


func _wait(at: Vector3, seconds: float, day := 1.0) -> float:
	var f := 0.0
	for i in int(seconds * 20.0):
		f = _e.factor(0.05, at, day)
	return f


func test_it_starts_used_to_where_one_stands() -> void:
	check_near(_e.factor(0.016, Vector3(-50, 0, 0), 1.0), 1.4, 1e-4)
	var other := EyeLight.new()
	other.cfg = CFG
	other.cover_at = _e.cover_at
	check_near(other.factor(0.016, Vector3(50, 0, 0), 1.0), 1.0, 1e-4)


func test_stepping_into_the_open_dazzles_for_a_moment() -> void:
	_wait(Vector3(-50, 0, 0), 1.0)
	check(_e.factor(0.05, Vector3(50, 0, 0), 1.0) > 1.38, "still used to the shade")
	check_near(_wait(Vector3(50, 0, 0), 2.0), 1.0 + 0.4 * exp(-1.0), 0.02, "after bright_s")
	check_near(_wait(Vector3(50, 0, 0), 12.0), 1.0, 0.01, "used to the light")


func test_at_night_and_without_numbers_nothing_happens() -> void:
	check_near(_wait(Vector3(-50, 0, 0), 5.0, 0.0), 1.0, 1e-4)
	_e.cfg = {}
	check_eq(_e.factor(0.05, Vector3(-50, 0, 0), 1.0), 1.0)


func test_a_single_tree_is_no_shade() -> void:
	_e.cover_at = func(x: float, z: float) -> float:
		return 1.0 if Vector2(x, z).length() < 2.0 else 0.0
	check_near(_e.shade_at(Vector3.ZERO), 0.0, 0.01)
