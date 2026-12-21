extends TestCase
## TreeShake: the damped swing of a struck tree and its numbers.

const CFG := {"move_m": 0.03, "ref_radius_m": 0.2, "hz": 5.0, "damping": 6.0}

var _shake: TreeShake


func before_each() -> void:
	_shake = TreeShake.new()


func after_each() -> void:
	_shake.free()


func test_a_strike_shakes_and_dies_down() -> void:
	check(_shake.setup(CFG), "numbers")
	check(not _shake.busy(), "still before a strike")
	_shake.strike(Vector3(1, 0, 2), Vector2(0, 3), 0.2)
	check(_shake.busy(), "shaking")
	check_eq(_shake.swing_at(0.0), 0.0, "starts at rest, no jump")
	var left := Vector2(0, 3).rotated(-PI / 2.0).normalized()
	check(_shake._dir.dot(left) > 0.8 * _shake._dir.length(), "mostly across the view")
	check(_shake._dir.y > 0.0, "and away from the hitter")
	check(_shake.swing_at(0.05) > 0.6, "first with the blow")
	check(_shake.swing_at(0.15) < -0.3, "then back")
	check(absf(_shake.swing_at(0.65)) < 0.03, "nearly still after 0.65 s")
	_shake._process(2.0)
	check(not _shake.busy(), "still again")


func test_thin_trunks_move_more_than_thick_ones() -> void:
	_shake.setup(CFG)
	var moves: Array[float] = []
	for radius: float in [0.02, 0.2, 2.0]:
		_shake.strike(Vector3.ZERO, Vector2.RIGHT, radius)
		moves.append(_shake._dir.length())
	check_near(moves[0], 0.03 * TreeShake.MAX_SHARE, 1e-6, "thin, limited")
	check_near(moves[1], 0.03, 1e-6, "reference")
	check_near(moves[2], 0.03 * TreeShake.MIN_SHARE, 1e-6, "thick, still seen")


func test_without_numbers_nothing_moves() -> void:
	check(not _shake.setup({"hz": 5.0}), "refused")
	_shake.strike(Vector3.ZERO, Vector2.RIGHT, 0.2)
	check(not _shake.busy(), "no shake")
