extends TestCase
## TrunkColliders on the sample world: capsules for the nearest trees,
## selection following a body, and a body that cannot walk through a trunk.

const TIERS := [40.0, 120.0, 450.0, 2400.0]
## Map position of the first sample tree.
const TREE := Vector2(20.0, 30.0)
const BODY_R := 0.3

var _world: WorldData
var _field: TreeField


func before_each() -> void:
	_world = WorldData.new()
	_field = TreeField.new()
	tree.root.add_child(_field)


func after_each() -> void:
	_field.free()
	_world.free()


func _setup() -> bool:
	if not check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors)):
		return false
	var defs: Array = (
		JSON
		. parse_string(FileAccess.get_file_as_string(ContentDB.SAMPLE_ROOT + "/data/trees.json"))
		. trees
	)
	return check(
		_field.setup(_world, defs, {}, TIERS, ContentDB.SAMPLE_ROOT), ", ".join(_field.errors)
	)


func _marker(map: Vector2) -> Node3D:
	var n := Node3D.new()
	_field.add_child(n)
	n.global_position = _world.grid_to_world(Vector3(map.x, 0.0, map.y))
	return n


## Sample trees within RADIUS_M of a map position, read from the records.
func _trees_within(at: Vector2) -> int:
	var n := 0
	for c: Vector2i in [Vector2i(0, 0), Vector2i(1, 1)]:
		var raw := _field.chunk_records(c)
		for i in raw.size() / TreeField.RECORD_BYTES:
			var r := TreeField.decode(raw, c, i)
			n += int((r.map as Vector2).distance_to(at) <= TrunkColliders.RADIUS_M)
	return n


func test_the_nearest_trees_get_capsules() -> void:
	if not _setup():
		return
	var body := _marker(TREE + Vector2(2.0, 0.0))
	_field.trunks.track(body)
	var cols := _field.trunks.colliders_of(body)
	check(_trees_within(TREE + Vector2(2.0, 0.0)) > 0, "the sample has a tree in range")
	check_eq(cols.size(), _trees_within(TREE + Vector2(2.0, 0.0)), "one capsule per tree")
	var r := TreeField.decode(_field.chunk_records(Vector2i(0, 0)), Vector2i(0, 0), 0)
	var id := _world.tree_chunk_index(Vector2i(0, 0)) << TreeField.RECORD_BITS
	var first: StaticBody3D = null
	for b in cols:
		if b.get_meta(&"tree_id") == id:
			first = b
	if not check(first != null, "the first tree has a capsule"):
		return
	check_eq(first.collision_layer, 1 << 4, "physics layer 5")
	var shape := (first.get_child(0) as CollisionShape3D).shape as CapsuleShape3D
	check_near(shape.radius, 0.15 * r.scale, 1e-4, "trunk radius x scale")
	check_near(shape.height, 8.0 * r.scale, 1e-4, "height x scale")
	var at := _world.grid_to_world(Vector3(TREE.x, 0.0, TREE.y))
	check_near(first.global_position.x, at.x, 1e-3, "x")
	check_near(first.global_position.z, at.z, 1e-3, "z")
	var bottom := first.global_position.y - shape.height * 0.5
	check_near(bottom, _world.height_at(at.x, at.z), 1e-3, "stands on the ground")


func test_the_selection_follows_the_body() -> void:
	if not _setup():
		return
	var body := _marker(Vector2(400.0, 400.0))
	_field.trunks.track(body)
	check_eq(_field.trunks.colliders_of(body).size(), 0, "no tree within 14 m")
	body.global_position = _world.grid_to_world(Vector3(TREE.x + 2.0, 0.0, TREE.y))
	_field.trunks.update(body)
	check(_field.trunks.colliders_of(body).size() > 0, "capsules after moving to the trees")
	var far := TrunkColliders.RADIUS_M + 0.5
	body.global_position = _world.grid_to_world(Vector3(TREE.x + far, 0.0, TREE.y))
	_field.trunks.update(body)
	var still := _field.trunks.colliders_of(body).size()
	body.global_position += Vector3(0.4, 0.0, 0.0)
	_field.trunks.update(body)
	check_eq(_field.trunks.colliders_of(body).size(), still, "no new selection within 1 m")
	_field.trunks.untrack(body)
	check_eq(_field.trunks.colliders_of(body).size(), 0, "untracked")


## Walks a capsule body 6 m toward the first tree from 3 m away; returns its
## final horizontal distance to the trunk centre.
func _walk_into_trunk(body: CharacterBody3D) -> float:
	var at := _world.grid_to_world(Vector3(TREE.x, 0.0, TREE.y))
	var start := _world.grid_to_world(Vector3(TREE.x - 3.0, 0.0, TREE.y))
	start.y = _world.height_at(at.x, at.z) + 1.5
	body.global_position = start
	await tree.physics_frame
	var dir := Vector3(at.x - start.x, 0.0, at.z - start.z).normalized()
	for i in 90:
		body.velocity = dir * 4.0
		body.move_and_slide()
		await tree.physics_frame
	var p := body.global_position
	return Vector2(p.x - at.x, p.z - at.z).length()


func test_a_body_cannot_walk_through_a_trunk() -> void:
	if not _setup():
		return
	var body := CharacterBody3D.new()
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	body.collision_layer = 1 << 5
	body.collision_mask = 1 << 4
	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = BODY_R
	capsule.height = 1.8
	col.shape = capsule
	body.add_child(col)
	_field.add_child(body)
	_field.trunks.track(body)
	var r := TreeField.decode(_field.chunk_records(Vector2i(0, 0)), Vector2i(0, 0), 0)
	var contact := 0.15 * float(r.scale) + BODY_R
	var d: float = await _walk_into_trunk(body)
	check(d >= contact - 0.02, "stopped at the trunk (%.3f m, contact %.3f m)" % [d, contact])
	check(d <= contact + 0.1, "reached the trunk (%.3f m)" % d)
	# Control: without the pool the same walk passes the trunk.
	_field.trunks.untrack(body)
	await tree.process_frame  # the freed capsules leave the space
	d = await _walk_into_trunk(body)
	check(d > 2.0, "walks on without colliders (%.3f m)" % d)


func test_the_main_axis_of_a_lying_trunk() -> void:
	# Rings of a 4 m trunk (radius 0.2 m) lying at 30 degrees around (1, -0.5).
	var axis := Vector3(cos(PI / 6.0), 0.0, sin(PI / 6.0))
	var side := axis.cross(Vector3.UP)
	var verts := PackedVector3Array()
	for k in 9:
		for j in 8:
			var a := TAU * j / 8.0
			var ring := side * cos(a) * 0.2 + Vector3.UP * (0.2 + sin(a) * 0.2)
			verts.append(Vector3(1.0, 0.0, -0.5) + axis * (k / 8.0 * 4.0 - 2.0) + ring)
	var got := TrunkColliders.lying_axis(verts)
	var dir: Vector2 = got[0]
	check_near(absf(dir.dot(Vector2(axis.x, axis.z))), 1.0, 1e-4, "along the trunk")
	check_near(got[1], 4.0, 1e-3, "length")
	check((got[2] as Vector2).is_equal_approx(Vector2(1.0, -0.5)), "centre %s" % str(got[2]))
	check_eq(TrunkColliders.lying_axis(PackedVector3Array()), [], "no vertices")


func test_a_lying_trunk_without_a_model_gets_no_capsule() -> void:
	if not check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors)):
		return
	var d: Dictionary = (
		JSON
		. parse_string(FileAccess.get_file_as_string(ContentDB.SAMPLE_ROOT + "/data/trees.json"))
		. trees
	)[0]
	d.height_m = 0.5
	d.canopy_r_m = 0.0
	if not check(_field.setup(_world, [d], {}, TIERS, ContentDB.SAMPLE_ROOT)):
		return
	var body := _marker(TREE + Vector2(2.0, 0.0))
	_field.trunks.track(body)
	check_eq(_field.trunks.colliders_of(body).size(), 0, "sample has no models")


## Every trunk body is a chop target; a strike on one that holds a tree
## reports the tree, the power and where the hit came from; a free body
## reports nothing (14 §2, 06 §A5.2).
func test_a_struck_trunk_reports_its_tree() -> void:
	if not _setup():
		return
	var body := _marker(TREE + Vector2(2.0, 0.0))
	_field.trunks.track(body)
	var got: Array = []
	_field.trunks.chopped.connect(
		func(id: int, p: float, from: Vector3) -> void: got.append([id, p, from])
	)
	var id := _world.tree_chunk_index(Vector2i(0, 0)) << TreeField.RECORD_BITS
	var held: StaticBody3D = null
	var free: StaticBody3D = null
	for b: Node in _field.trunks.get_children():
		if b is StaticBody3D and b.get_meta(&"tree_id") == id:
			held = b
		elif b is StaticBody3D and b.get_meta(&"tree_id") == -1:
			free = b
	if not check(held != null and free != null, "a body with the tree and a free one"):
		return
	var t := ToolTarget.of(held)
	check(t != null and t.tool_class == &"chop", "a chop target")
	t.struck.emit(10.0, Vector3(1, 2, 3))
	check_eq(got, [[id, 10.0, Vector3(1, 2, 3)]], "tree, power and hitter")
	ToolTarget.of(free).struck.emit(10.0, Vector3.ZERO)
	check_eq(got.size(), 1, "a free body reports nothing")


## A freed tracked body loses its capsules without script errors.
func test_a_freed_body_loses_its_capsules() -> void:
	if not _setup():
		return
	var body := _marker(TREE + Vector2(2.0, 0.0))
	_field.trunks.track(body)
	body.free()
	for _i in 3:
		await tree.physics_frame
	check_eq(_field.trunks._pools.size(), 0, "its pool is gone")


## A four-sided trunk from a foot of radius 0.4 at the origin to a ring of
## radius 0.2 around (0.5, 2, -0.3), with a twig above it.
func _leaning_mesh() -> ArrayMesh:
	var v := PackedVector3Array()
	for ring: Array in [[Vector3.ZERO, 0.4], [Vector3(0.5, 2.0, -0.3), 0.2]]:
		for k in 4:
			v.append(ring[0] + Vector3(ring[1], 0.0, 0.0).rotated(Vector3.UP, k * PI / 2.0))
	v.append_array([Vector3(0.5, 2.5, 0.0), Vector3(3.0, 2.6, 0.0), Vector3(3.0, 2.7, 0.0)])
	var index := PackedInt32Array()
	for k in 4:
		var n := (k + 1) % 4
		index.append_array([k, n, k + 4, n, n + 4, k + 4])
	index.append_array([8, 9, 10])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return mesh


func test_a_read_that_was_waited_for_is_forgotten() -> void:
	if not _setup():
		return
	var trunks := _field.trunks
	var c := Vector2i(0, 0)
	trunks._tasks[c] = WorkerThreadPool.add_task(trunks._read_task.bind(c), false, "trunk chunk")
	check(not trunks._chunk(c).is_empty(), "the trees of the read")
	check(trunks._tasks.is_empty(), "no finished task is asked about again")


func test_the_trunk_line_of_a_leaning_model() -> void:
	var line := TrunkColliders.trunk_line(_leaning_mesh())
	if not check_eq(line.size(), 2, "lean and radius"):
		return
	check((line[0] as Vector2).distance_to(Vector2(0.25, -0.15)) < 1e-4, "lean %s" % line[0])
	check_near(line[1], 0.2, 1e-4, "radius of the ring above the foot")
	check_eq(TrunkColliders.trunk_line(null), [], "no model")


func test_a_leaning_trunk_is_hit_where_it_is_drawn() -> void:
	if not _setup():
		return
	for size: Array in _field.trunks._sizes:
		if not size.is_empty():
			size[3] = [TrunkColliders.trunk_line(_leaning_mesh())]
	var body := _marker(TREE + Vector2(2.0, 0.0))
	_field.trunks.track(body)
	var r := TreeField.decode(_field.chunk_records(Vector2i(0, 0)), Vector2i(0, 0), 0)
	var foot := _world.grid_to_world(Vector3(TREE.x, 0.0, TREE.y))
	foot.y = _world.height_at(foot.x, foot.z)
	var drawn := foot + Basis(Vector3.UP, r.yaw) * Vector3(0.5, 2.0, -0.3) * float(r.scale)
	await tree.physics_frame
	await tree.physics_frame
	var side := Vector3(-0.3, 0.0, -0.5).normalized().rotated(Vector3.UP, r.yaw)
	var hit := ToolHit.new().cast(body.get_world_3d().direct_space_state, drawn + side * 1.5, -side)
	var id := _world.tree_chunk_index(Vector2i(0, 0)) << TreeField.RECORD_BITS
	if check(not hit.is_empty(), "a swing at the drawn trunk hits"):
		check_eq((hit.collider as Object).get_meta(&"tree_id"), id, "that tree")
		var off := (hit.point as Vector3).distance_to(drawn)
		check_near(off, 0.2 * r.scale, 0.03, "on its outer surface")


## A trunk of the content that is thick enough stops a body at what is drawn,
## from every side, foot and all.
func test_thick_trunks_are_as_solid_as_they_are_drawn() -> void:
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	# A wide foot on one side only: a wall at x 2 below, at x 1 above.
	var at := PackedVector3Array(
		[Vector3(2, 0, -1), Vector3(2, 0, 1), Vector3(1, 2, 1), Vector3(9, 5, 0), Vector3(9, 5, 1)]
	)
	arrays[Mesh.ARRAY_VERTEX] = at
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 2, 3, 4])
	var bark := Color(0, 0, 0)
	var leaf := Color(0, 1, 1)
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([bark, bark, bark, leaf, leaf])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var faces := TrunkColliders.trunk_shape(mesh).get_faces()
	check_eq(faces, at.slice(0, 3), "the trunk without the branch")
	check(TrunkColliders.trunk_shape(null) == null, "nothing without a model")
