extends TestCase
## Stumps (06 §A5.5): one instance per stump in its chunk, species and
## variant group, on the ground at the tree, scaled to the trunk radius.

var _world: WorldData
var _stumps: Stumps


func before_each() -> void:
	_world = WorldData.new()
	_stumps = Stumps.new()
	tree.root.add_child(_stumps)


func after_each() -> void:
	_stumps.free()
	_world.free()


func _setup() -> bool:
	if not check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors)):
		return false
	_stumps.setup(_world, ContentDB.SAMPLE_ROOT)
	return true


func _id(chunk: Vector2i, i: int) -> int:
	return (WorldData.tree_chunk_index(chunk) << TreeField.RECORD_BITS) | i


func test_stumps_group_by_chunk_and_stand_on_the_ground() -> void:
	if not _setup():
		return
	var a := _id(Vector2i(0, 0), 0)
	_stumps.add(a, Vector2(20.0, 30.0), 0.5, 0.2, &"pine")
	_stumps.add(_id(Vector2i(0, 0), 1), Vector2(24.0, 30.0), 0.0, 0.3, &"pine")
	_stumps.add(_id(Vector2i(1, 1), 0), Vector2(150.0, 140.0), 0.0, 0.3, &"pine")
	_stumps.add(a, Vector2(20.0, 30.0), 0.5, 0.2, &"pine")
	check_eq(_stumps.count(), 3, "three stumps, the repeat skipped")
	var total := 0
	for key: String in _stumps.groups():
		total += int(_stumps.groups()[key])
		check(
			(
				key.begins_with("%d:" % WorldData.tree_chunk_index(Vector2i(0, 0)))
				or key.begins_with("%d:" % WorldData.tree_chunk_index(Vector2i(1, 1)))
			),
			"a chunk group: %s" % key
		)
	check_eq(total, 3, "one instance per stump")
	check(_stumps.has(a) and not _stumps.has(a + 7), "has")
	var found := false
	for key: String in _stumps.groups():
		for x: Transform3D in _stumps.transforms(key):
			var map := _world.world_to_map(x.origin)
			if Vector2(map.x, map.z).distance_to(Vector2(20.0, 30.0)) < 0.01:
				found = true
				check_near(
					x.origin.y, _world.height_at(x.origin.x, x.origin.z), 1e-4, "on the ground"
				)
				check_near(x.basis.x.length(), 0.2, 1e-4, "scaled to the trunk radius")
				check_near(x.basis.y.length(), 1.0, 1e-4, "not in height")
	check(found, "the first stump is drawn")


func test_the_stand_in_stands_on_the_ground() -> void:
	if not _setup():
		return
	_stumps.add(_id(Vector2i(0, 0), 0), Vector2(20.0, 30.0), 0.0, 0.2, &"pine")
	var node := _stumps.get_child(0) as MultiMeshInstance3D
	var box := node.multimesh.mesh.get_aabb()
	check_near(box.position.y, 0.0, 1e-4, "bottom at 0")
	check_near(box.size.y, Stumps.STAND_IN_HEIGHT_M, 1e-4, "stump height")
