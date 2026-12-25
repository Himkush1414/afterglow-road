extends TestCase
## The stones under a heavy piece on a slope: only where there is a gap, down
## to the ground, none on level ground or on a floor.

const SIZE := Vector3(1.2, 1.6, 1.2)


func _on(slope: float, y := 0.0, size := SIZE) -> MeshInstance3D:
	var height := func(x: float, _z: float) -> float: return -x * slope
	return Footing.build(size, Transform3D(Basis.IDENTITY, Vector3(0, y, 0)), height)


func test_none_where_nothing_is_open() -> void:
	check(_on(0.0) == null, "level ground")
	check(_on(0.3, 0.5) == null, "on a floor above the ground")


func test_the_gap_is_filled_on_the_low_side() -> void:
	var look := _on(0.3)
	if not check(look != null, "stones"):
		return
	var box := look.mesh.get_aabb()
	check(box.position.y < -0.3 * 0.55, "down into the ground")
	check(box.position.y > -0.55, "not much further")
	check(box.end.y <= 0.001, "nothing above the base")
	check(box.end.x > 0.55 and box.position.x > -0.35, "only on the low side")
	look.free()


func test_the_stones_follow_the_shape() -> void:
	for at: Transform3D in Footing.outline(SIZE):
		check_near(at.origin.length(), Footing.outline(SIZE)[0].origin.length(), 1e-4, "round")
	var long := Footing.outline(Vector3(2.0, 1.0, 0.8))
	var most := 0.0
	for at: Transform3D in long:
		most = maxf(most, absf(at.origin.z))
	check(most < 0.5, "a long piece has a long outline")
	var look := _on(0.35)
	var n := look.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() / 3 as int
	check(n < 700, "%d triangles" % n)
	look.free()
