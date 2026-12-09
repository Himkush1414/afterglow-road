extends TestCase
## The land search for a pack dropped in water (13 §7, Q-174f).


func _flat(_x: float, _z: float) -> float:
	return 1.0


func test_nearest_ring_with_land_wins() -> void:
	var lake := func(p: Vector3) -> bool: return Vector2(p.x, p.z).length() < 9.0
	var at := Game.land_near(Vector3.ZERO, _flat, lake)
	var r := Vector2(at.x, at.z).length()
	check(r >= 9.0 and r < 11.0, "first ring past the shore: %.2f" % r)
	check_near(at.y, 1.0, 1e-6, "on the ground")


func test_land_all_around_and_none() -> void:
	var dry := func(_p: Vector3) -> bool: return false
	var at := Game.land_near(Vector3(5, 0, 5), _flat, dry)
	check_near(Vector2(at.x - 5.0, at.z - 5.0).length(), 2.0, 1e-4, "the first ring")
	var sea := func(_p: Vector3) -> bool: return true
	check_eq(Game.land_near(Vector3(5, 3, 5), _flat, sea), Vector3(5, 3, 5), "no land: stays")


func test_one_side_shore() -> void:
	var west_sea := func(p: Vector3) -> bool: return p.x < 6.5
	var at := Game.land_near(Vector3.ZERO, _flat, west_sea)
	check(at.x >= 6.5, "on the land side: %s" % at)
	check(at.length() < 8.5, "near: %s" % at)
