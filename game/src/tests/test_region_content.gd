extends TestCase
## Region content: the region file is read (hash-checked through its index),
## cliff faces are drawn per type and collide on the static-world and
## wind-blocker layers, placed on the slope their row describes.

var _world: WorldData
var _streamer: Streamer
var _body: Node3D


func before_each() -> void:
	_world = WorldData.new()
	_streamer = Streamer.new()
	_body = Node3D.new()
	tree.root.add_child(_streamer)
	tree.root.add_child(_body)


func after_each() -> void:
	_body.free()
	_streamer.free()
	_world.free()


func _active_region(dir: String, region: Vector2i) -> Region:
	if not check(_world.load_dir(dir), ", ".join(_world.errors)):
		return null
	_streamer.setup(_world)
	_streamer.track(_body)
	var m := Vector3(
		(region.x + 0.5) * WorldData.REGION_M, 0.0, (region.y + 0.5) * WorldData.REGION_M
	)
	_body.global_position = _world.grid_to_world(m)
	for i in 100:
		_streamer.update()
		if _streamer.state_of(region) == Region.State.ACTIVE:
			break
	check_eq(_streamer.state_of(region), Region.State.ACTIVE, "region loaded")
	return _streamer.region_node(region)


func test_the_sample_region_reads_its_file_and_builds_its_cliff() -> void:
	var region := _active_region(ContentDB.SAMPLE_ROOT + "/world", Vector2i(0, 0))
	if region == null:
		return
	check(region.objects.has("node") and region.objects.has("cliff"), "objects read")
	var draws := region.cliff_draws()
	if not check(draws.size() == 1, "one cliff cell"):
		return
	check_eq(draws[0].multimesh.instance_count, 1)
	var body := region.get_node("Cliffs") as StaticBody3D
	check_eq(body.collision_layer, (1 << 1) | (1 << 8), "static world + wind blocker layers")
	check_eq(body.get_child_count(), 1, "one shape per face")
	var row: Array = region.objects.cliff.face_a[0]
	# the shape uses the instance's transform (the headless renderer keeps no instance data)
	var xf := (body.get_child(0) as CollisionShape3D).transform
	check_near(xf.basis.z.angle_to(_expected_normal(row)), 0.0, 1e-4, "face normal = slope normal")
	var off := xf * Vector3(0.0, RockKit.STAND_IN_M.y * 0.5, 0.0)
	off -= _world.map_to_world(Vector3(row[1], row[2], row[3]))
	var normal := xf.basis.z.normalized()
	check(off.cross(normal).length() < 1e-3, "centre straight over the point")
	check_near(off.dot(normal), RockKit.FACE_LIFT_M, Region.FACE_DEPTH_M + 1e-3, "at its depth")
	await _check_solid_where_drawn(region, xf)


## A ray meets the scaled and turned body where it meets the mesh as drawn.
func _check_solid_where_drawn(region: Region, xf: Transform3D) -> void:
	await tree.physics_frame
	await tree.physics_frame
	var mesh := region.cliff_draws()[0].multimesh.mesh.generate_triangle_mesh()
	var place := region.global_transform * xf
	for at: Vector2 in [Vector2(0.0, 3.0), Vector2(2.6, 4.4), Vector2(-3.1, 1.2)]:
		var from := Vector3(at.x, at.y, 4.0)
		var to := Vector3(at.x, at.y, -4.0)
		var drawn := mesh.intersect_segment(from, to)
		var hit := _body.get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(place * from, place * to, 1 << 1)
		)
		if check(not drawn.is_empty() and not hit.is_empty(), "both hit at %s" % at):
			var gap := (place * (drawn.position as Vector3)).distance_to(hit.position)
			check(gap < 0.01, "%.3f m apart at %s" % [gap, at])


func test_every_cliff_face_differs_but_stays_itself() -> void:
	var up := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.0))
	var a := Region.loosened(up, [1, 100.0, 5.0, 40.0, 0, 90])
	check_eq(a, Region.loosened(up, [1, 100.0, 5.0, 40.0, 0, 90]), "the same every time")
	check(not a.is_equal_approx(Region.loosened(up, [2, 108.0, 5.0, 40.0, 0, 90])), "its own")
	var size := a.basis.get_scale()
	check_near(size.x, size.z, 1e-5, "the same scale all ways")
	check(size.x >= Region.FACE_SCALE.x and size.x <= Region.FACE_SCALE.y, "in the range")
	check(a.basis.z.normalized().is_equal_approx(Vector3.BACK), "it still faces outward")
	var big := Region.loosened(up, [1, 100.0, 5.0, 40.0, 0, 90, 5.5])
	check_near(big.basis.get_scale().x, 5.5, 1e-4, "a size of its own")
	check(big.basis.z.normalized().is_equal_approx(Vector3.BACK), "a big one too")


func test_cliff_transform_math() -> void:
	if not check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), "load"):
		return
	# facing map east (yaw 90), leaning 60 degrees
	var xf := Region.cliff_transform(_world, [0, 100.0, 10.0, 100.0, 90, 60])
	check(
		xf.basis.z.is_equal_approx(Vector3(sin(deg_to_rad(60.0)), 0.5, 0.0)),
		"normal %s" % xf.basis.z
	)
	check(xf.basis.y.is_equal_approx(Vector3(-0.5, sin(deg_to_rad(60.0)), 0.0)), "up the slope")
	check(is_equal_approx(xf.basis.determinant(), 1.0), "a rotation")


func test_active_world_cliff_counts_match_the_file() -> void:
	if ContentDB.root == ContentDB.SAMPLE_ROOT:
		return
	# the region with the most cliff rows (the boundary scarp)
	if not check(_world.load_dir(WorldData.default_dir()), "load"):
		return
	var best := Vector2i(-1, -1)
	var most := 0
	var index: Dictionary = JSON.parse_string(_world.read_text("regions/index.json"))
	for name: String in index.files:
		var doc: Dictionary = JSON.parse_string(
			_world.read_indexed_bytes("regions", name).get_string_from_utf8()
		)
		var n := 0
		for rows: Array in (doc.objects.get("cliff", {}) as Dictionary).values():
			n += rows.size()
		if n > most:
			most = n
			best = Vector2i(int(name.split("_")[0]), int(name.split("_")[1].trim_suffix(".json")))
	var region := _active_region(WorldData.default_dir(), best)
	if region == null:
		return
	var drawn := 0
	for d in region.cliff_draws():
		drawn += d.multimesh.instance_count
	check_eq(drawn, most, "every cliff row drawn in %s" % best)
	check_eq(region.get_node("Cliffs").get_child_count(), most, "and collides")


func test_a_changed_region_file_loads_empty_with_an_error() -> void:
	var dir := "user://region_test_copy"
	DirAccess.make_dir_recursive_absolute(dir + "/regions")
	var src := ContentDB.SAMPLE_ROOT + "/world"
	for f: String in [
		"meta.json", "height.bin", "biome.bin", "regions/index.json", "regions/0_0.json"
	]:
		DirAccess.copy_absolute(src + "/" + f, dir + "/" + f)
	var f := FileAccess.open(dir + "/regions/0_0.json", FileAccess.READ_WRITE)
	f.seek(3)
	f.store_8(0x20)
	f.close()
	var region := _active_region(dir, Vector2i(0, 0))
	if region != null:
		check(region.objects.is_empty(), "no objects from a changed file")
	for p: String in [
		"meta.json", "height.bin", "biome.bin", "regions/index.json", "regions/0_0.json"
	]:
		DirAccess.remove_absolute(dir + "/" + p)
	DirAccess.remove_absolute(dir + "/regions")
	DirAccess.remove_absolute(dir)


func _expected_normal(row: Array) -> Vector3:
	var yaw := deg_to_rad(float(row[4]))
	var s := deg_to_rad(float(row[5]))
	return Vector3(sin(yaw) * sin(s), cos(s), -cos(yaw) * sin(s))


## A cliff face can stand clear of its slope, so no side of it may be open.
func test_the_cliff_faces_are_closed_all_round() -> void:
	for type_id: String in ["cliff_face_1", "cliff_face_2", "cliff_face_3", "cliff_face_4"]:
		if not ResourceLoader.exists(
			ContentDB.root.path_join(RockKit.MODEL_DIR).path_join("rock_%s.glb" % type_id)
		):
			check(true, "no model in this content")
			continue
		check_eq(_open_edges(RockKit.shared().mesh(type_id)), 0, "%s: open edges" % type_id)


func _open_edges(mesh: Mesh) -> int:
	var sides := {}
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for t in range(0, index.size(), 3):
			for k in 3:
				var a := at[index[t + k]].snappedf(0.002)
				var b := at[index[t + (k + 1) % 3]].snappedf(0.002)
				var key := [a, b] if a < b else [b, a]
				sides[key] = int(sides.get(key, 0)) + 1
	return sides.values().filter(func(n: int) -> bool: return n == 1).size()
