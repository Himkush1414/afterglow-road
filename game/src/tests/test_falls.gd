extends TestCase
## Falling water: the shape of a sheet, what a fall is made of, its mist.

var _falls: Falls


func before_each() -> void:
	_falls = Falls.new()
	tree.root.add_child(_falls)
	_falls.set_process(false)


func after_each() -> void:
	_falls.free()


func test_a_sheet_goes_from_the_crest_into_the_pool() -> void:
	var box := Falls.sheet(4.0, 2.5).get_aabb()
	check_near(box.size.x, 4.0, 0.01, "as wide as the water")
	check_near(box.end.y, 0.03, 0.01, "from the crest")
	check_near(box.position.y, 0.03 - 2.5 - Falls.SINK_M, 0.01, "into the pool")
	check_near(box.end.z, Falls.LEAD_M, 0.01, "it begins before the crest")
	check(box.position.z < -Falls.reach_m(2.5) * 0.8, "and leaps forward")


func test_a_fall_looks_where_the_stream_goes() -> void:
	var one := {"at": Vector3(10, 50, 20), "dir": Vector2(1, 0), "drop_m": 3.0, "width_m": 4.0}
	_falls.build([one])
	var node := _falls.get_child(0) as Node3D
	check_eq(node.position, Vector3(10, 50, 20))
	var ahead := -node.basis.z
	check_near(ahead.x, 1.0, 0.001, "along the map's x")
	var foam := node.get_child(1) as Node3D
	check_near(foam.global_position.y, 47.04, 0.001, "foam lies on the lower water")
	check(foam.global_position.x > 10.5, "ahead of the crest")


func test_mist_only_near_and_not_on_low_steps() -> void:
	var low := {"at": Vector3.ZERO, "dir": Vector2(0, 1), "drop_m": 0.5, "width_m": 2.0}
	var high := {"at": Vector3(30, 0, 0), "dir": Vector2(0, 1), "drop_m": 4.0, "width_m": 5.0}
	_falls.build([low, high])
	check_eq(_falls.mist.size(), 1, "the low one has none")
	check(not _falls.mist[0].emitting, "still at first")
	_falls.show_mist(Vector3(30, 2, 10))
	check(_falls.mist[0].emitting and _falls.mist[0].visible, "near")
	_falls.show_mist(Vector3(30, 2, 10 + Falls.MIST_M * 2.0))
	check(not _falls.mist[0].emitting and not _falls.mist[0].visible, "far")


func test_where_the_stream_surface_ends_at_a_crest() -> void:
	check(Water.is_fall(2.0, 1.5), "a fall")
	check(not Water.is_fall(0.4, 1.5), "a ripple")
	check(not Water.is_fall(2.0, 8.0), "a rapid runs on")
