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


## A body at map `map`, 1 m above the ground, tracked by the stumps.
func _body(map: Vector2) -> Node3D:
	var b := Node3D.new()
	tree.root.add_child(b)
	var at := _world.map_to_world(Vector3(map.x, 0.0, map.y))
	b.global_position = Vector3(at.x, _world.height_at(at.x, at.z) + 1.0, at.z)
	_stumps.track(b)
	return b


func test_near_stumps_get_colliders() -> void:
	if not _setup():
		return
	var a := _id(Vector2i(0, 0), 0)
	var b := _id(Vector2i(0, 0), 1)
	var far := _id(Vector2i(0, 0), 2)
	_stumps.add(a, Vector2(20.0, 30.0), 0.0, 0.2, &"pine")
	_stumps.add(b, Vector2(26.0, 30.0), 0.0, 0.35, &"pine")
	_stumps.add(far, Vector2(60.0, 30.0), 0.0, 0.3, &"pine")
	var body := _body(Vector2(22.0, 30.0))
	_stumps.update(body)
	var ids := _stumps.colliders_of(body)
	ids.sort()
	check_eq(ids, [a, b], "the two within reach, not the far one")
	var col := _stumps.collider_of(body, b)
	if check(col != null, "a collider for b"):
		var cyl := (col.get_child(0) as CollisionShape3D).shape as CylinderShape3D
		check_near(cyl.radius, 0.35, 1e-5, "trunk radius")
		check_near(cyl.height, Stumps.STAND_IN_HEIGHT_M, 1e-5, "stump height")
		var at := _world.world_to_map(col.global_position)
		check(Vector2(at.x, at.z).distance_to(Vector2(26.0, 30.0)) < 0.01, "at the stump")
	# Moving reselects; a new stump near the body gets one at the next update.
	var at := _world.map_to_world(Vector3(58.0, 0.0, 30.0))
	body.global_position = Vector3(at.x, body.global_position.y, at.z)
	_stumps.update(body)
	check_eq(_stumps.colliders_of(body), [far], "only the far one now")
	var near := _id(Vector2i(0, 0), 3)
	_stumps.add(near, Vector2(57.0, 31.0), 0.0, 0.2, &"pine")
	_stumps.update(body)
	check(_stumps.colliders_of(body).has(near), "a new stump gets one")
	_stumps.untrack(body)
	check(_stumps.colliders_of(body).is_empty(), "untracked: none")
	body.free()


func test_a_freed_body_loses_its_colliders() -> void:
	if not _setup():
		return
	_stumps.add(_id(Vector2i(0, 0), 0), Vector2(20.0, 30.0), 0.0, 0.2, &"pine")
	var body := _body(Vector2(21.0, 30.0))
	var before := _stumps.get_child_count()
	body.free()
	await tree.physics_frame
	await tree.physics_frame
	await tree.process_frame
	check_eq(_stumps.get_child_count(), before - Stumps.POOL, "its pool is gone")
