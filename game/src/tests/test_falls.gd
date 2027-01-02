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
	var box := Falls.sheet(Falls.paths_of(4.0, 2.5)).get_aabb()
	check_near(box.size.x, 4.0, 0.4, "as wide as the water")
	check_near(box.end.y, 0.03, 0.01, "from the crest")
	check_near(box.position.y, -2.5 - Falls.SINK_M, 0.01, "into the pool")
	check_near(box.end.z, Falls.LEAD_M, 0.01, "it begins before the crest")
	check(box.position.z < -0.8, "and leaps forward")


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


func test_falls_over_ground_are_made_when_one_comes_near() -> void:
	var ground := func(_x: float, z: float) -> float: return 49.0 if z < 0.0 else 45.0
	var near := {"at": Vector3(0, 50, 0), "dir": Vector2(0, 1), "drop_m": 4.0, "width_m": 4.0}
	var far := near.duplicate()
	far.at = Vector3(5000, 50, 0)
	_falls.build([far, near], ground)
	check_eq(_falls.get_child(1).get_child_count(), 0, "nothing yet")
	_falls.make_near(Vector3(0, 50, 30))
	_falls.finish()
	check(_falls.get_child(1).has_node("Rock"), "the near one stands on its rock")
	check_eq(_falls.mist.size(), 1, "with its mist")
	_falls.make_near(Vector3(0, 50, 30))
	_falls.finish()
	check_eq(_falls.get_child(0).get_child_count(), 0, "the far one waits")


func test_a_high_fall_is_seen_from_far_and_has_large_rock() -> void:
	check_eq(Falls.gone_m(4.0), Falls.GONE_M)
	check(Falls.gone_m(180.0) > 5000.0, "for kilometres")
	check_eq(Falls.grain_of(6.0), 1.0, "a low one has rock of natural size")
	var ground := func(_x: float, z: float) -> float: return 199.0 if z < 0.0 else 38.0
	var high := {"at": Vector3(0, 200, 0), "dir": Vector2(0, 1), "drop_m": 160.0, "width_m": 14.0}
	_falls.build([high], ground)
	_falls.make_near(Vector3(0, 60, 3000))
	_falls.finish()
	var rock := _falls.get_child(0).get_node("Rock") as MultiMeshInstance3D
	var box := rock.multimesh.mesh.get_aabb()
	check(box.position.y < -159.0 and box.size.x > 40.0, "down to the pool, and wide")
	var water := (_falls.get_child(0).get_child(2) as MeshInstance3D).mesh.get_aabb()
	check_near(water.position.y, -160.0 - Falls.SINK_M, 0.1, "the water reaches the pool")
	_falls.show_mist(Vector3(0, 60, 900))
	check(_falls.mist[0].emitting, "its mist is seen from afar")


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


func test_the_water_runs_over_ground_in_its_way_to_the_pool() -> void:
	# a slope of 45 degrees from half a metre before the crest
	var under := func(_x: float, z: float) -> float: return minf(-0.3, z + 0.5)
	for path in Falls.paths_of(4.0, 6.0, under):
		var foot := path[-1]
		check_near(foot.y, -6.0 - Falls.SINK_M, 0.01, "reaches the pool")
		check(foot.z < -6.0, "at the end of the slope: %.1f" % foot.z)
		for p in path.slice(2, -1):
			check(p.y > float(under.call(p.x, p.z)), "over the ground at %.1f" % p.z)


func test_a_lake_ends_at_the_crest_it_hangs_over() -> void:
	var square: PackedVector2Array = [
		Vector2(0, 0), Vector2(40, 0), Vector2(40, 40), Vector2(0, 40)
	]
	var flat := func(_x: float, _z: float) -> float: return 9.5
	check_eq(Water.held_outline(square, 10.0, flat), square, "a shore that holds stays")
	var ledge := func(x: float, _z: float) -> float: return 9.5 if x < 31.0 else 2.0
	for turned: bool in [false, true]:
		var poly := square.duplicate()
		if turned:
			poly.reverse()
		var out := Water.held_outline(poly, 10.0, ledge)
		var far := 0.0
		for p in out:
			far = maxf(far, p.x)
		check(far < 31.6 and far > 29.0, "ends at the crest: %.1f" % far)


func test_strands_beside_the_pool_end_with_the_others() -> void:
	# at the right the ground stays high for ever
	var under := func(x: float, _z: float) -> float: return -0.4 if x > 1.0 else -9.0
	var paths := Falls.paths_of(4.0, 3.0, under)
	var middle := -paths[Falls.COLUMNS / 2][-1].z
	for path in paths:
		check(
			-path[-1].z < middle + 1.0, "ends at %.1f, the middle at %.1f" % [-path[-1].z, middle]
		)


func test_a_free_fall_has_open_space_behind_it() -> void:
	var wall := func(_x: float, z: float) -> float: return 49.0 if z < 0.0 else 48.0
	var one := {"at": Vector3(0, 50, 0), "dir": Vector2(0, 1), "drop_m": 40.0, "width_m": 20.0}
	one["free"] = true
	_falls.build([one], wall)
	_falls.make_near(Vector3(0, 50, 30))
	while _falls.get_child(0).get_child_count() == 0:
		await tree.process_frame
		_falls.make_near(Vector3(0, 50, 30))
	var sheets := 0
	for part: Node in _falls.get_child(0).get_children():
		var mesh := part as MeshInstance3D
		if mesh != null and mesh.get_aabb().size.y > 30.0:
			sheets += 1
			check_near(mesh.get_aabb().position.y, -40.0 - Falls.SINK_M, 0.1, "down to the pool")
	check_eq(sheets, Falls.FREE_SHEETS.size(), "one sheet behind the other")
