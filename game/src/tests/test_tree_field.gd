extends TestCase
## TreeField on the sample world (three trees, one 512 m tile): records,
## billboard buffers, tile selection and streaming.

const TIERS := [40.0, 120.0, 450.0, 2400.0]

var _world: WorldData
var _field: TreeField


func before_each() -> void:
	_world = WorldData.new()
	_field = TreeField.new()
	tree.root.add_child(_field)
	# else it follows the camera of the title screen once that has loaded
	_field.set_process(false)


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


func test_records_decode() -> void:
	if not _setup():
		return
	var raw := _field.chunk_records(Vector2i(0, 0))
	check_eq(raw.size(), 2 * TreeField.RECORD_BYTES, "two trees in chunk (0, 0)")
	var r := TreeField.decode(raw, Vector2i(0, 0), 0)
	check_eq(r.model, 0)
	check_eq(r.map, Vector2(20.0, 30.0))
	check(r.scale >= 0.75 and r.scale <= 1.25, "scale in range")
	check_eq(_field.chunk_records(Vector2i(3, 3)).size(), 0, "a chunk without trees")
	check_eq(TreeField.record_hash(5, 7), TreeField.record_hash(5, 7))
	check(TreeField.record_hash(5, 7) != TreeField.record_hash(5, 8), "records differ")


func test_tile_buffer_places_billboards_on_the_ground() -> void:
	if not _setup():
		return
	var result := _field.tile_buffer(Vector2i(0, 0))
	var buf: PackedFloat32Array = result[0]
	check_eq(result[1], 3, "all three sample trees")
	check_eq(buf.size(), 3 * TreeField.STRIDE)
	var r := TreeField.decode(_field.chunk_records(Vector2i(0, 0)), Vector2i(0, 0), 0)
	var pos := _world.grid_to_world(Vector3(20.0, 0.0, 30.0))
	check_near(buf[3], pos.x, 1e-3, "x")
	check_near(buf[11], pos.z, 1e-3, "z")
	check_near(buf[7], _world.height_at(pos.x, pos.z), 1e-3, "on the ground (stand-in bottom 0)")
	check_near(buf[0], 8.0 * r.scale, 1e-4, "stand-in side = max(height, 2 x crown) x scale")
	check_eq(buf[1], 0.0)
	check(buf[12] >= 0.0 and buf[12] <= 1.0, "phase 0..1")
	check(buf[13] >= -1.0 and buf[13] <= 1.0, "tint -1..1")
	check_eq(buf[15], 0.0, "stand-in atlas cell")
	check_eq(_field.tile_buffer(Vector2i(0, 0)), result, "deterministic")


func test_a_thick_trunk_never_hangs_over_a_slope() -> void:
	if not check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), "the sample map"):
		return
	var lowered := 0
	for i in 400:
		var at := _world.grid_to_world(Vector3(20.0 + (i % 20) * 23.0, 0.0, 20.0 + (i / 20) * 23.0))
		var here := _world.height_at(at.x, at.z)
		check_eq(TrunkColliders.foot_y(_world, at, 0.3), here, "a thin one stands on the ground")
		var y := TrunkColliders.foot_y(_world, at, 2.5)
		check(y <= here, "never above the ground")
		for d: Vector2 in [Vector2(6, 0), Vector2(-6, 0), Vector2(0, 6), Vector2(0, -6)]:
			var low := _world.height_at(at.x + d.x, at.z + d.y)
			check(y <= low + 0.75 + 1e-3, "its foot reaches the ground on every side")
		lowered += int(y < here - 0.01)
	check(lowered > 0, "some places are steep enough to need it")


func test_tiles_follow_the_far_range() -> void:
	if not _setup():
		return
	var centre := _world.grid_to_world(Vector3(256.0, 0.0, 256.0))
	check_eq(_field.tiles_within(centre, _field.reach_m()), [Vector2i(0, 0)])
	var edge := _world.grid_to_world(Vector3(256.0, 0.0, 512.0 + 2399.0))
	check_eq(_field.tiles_within(edge, _field.reach_m()), [Vector2i(0, 0)], "just inside")
	var far := _world.grid_to_world(Vector3(256.0, 0.0, 512.0 + 2401.0))
	check_eq(_field.tiles_within(far, _field.reach_m()), [], "just outside")


func test_streaming_builds_and_frees_a_tile() -> void:
	if not _setup():
		return
	var centre := _world.grid_to_world(Vector3(256.0, 0.0, 256.0))
	for i in 300:
		_field.update_for(centre)
		if _field.is_settled() and not _field.built_tiles().is_empty():
			break
		await tree.process_frame
	check_eq(_field.built_tiles(), [Vector2i(0, 0)])
	check_eq(_field.instances, 3)
	_field.update_for(_world.grid_to_world(Vector3(256.0, 0.0, 512.0 + 2400.0 + 400.0)))
	check_eq(_field.built_tiles(), [], "freed beyond the range + keep margin")
	check_eq(_field.instances, 0)


func test_mid_tier_chunks_reach_into_the_t2_range() -> void:
	if not _setup():
		return
	var centre := _world.grid_to_world(Vector3(256.0, 0.0, 256.0))
	check_eq(_field.mid_chunks(centre).size(), 16, "all 16 chunks of the sample reach into T2")
	check_eq(_field.chunk_buffers(Vector2i(0, 0)), {}, "no models in the sample: no T2 instances")
	_field.tiers_m = [40.0, 300.0, 450.0, 2400.0]
	var chunks := _field.mid_chunks(centre)
	check(not chunks.has(Vector2i(1, 1)), "a chunk wholly inside T1 is left out")
	check(chunks.has(Vector2i(0, 0)), "a chunk reaching past T1 is kept")
	_field.tiers_m = [40.0, 120.0, 120.0, 2400.0]
	check_eq(_field.mid_chunks(centre), [], "an empty T2 range has no chunks")


func test_near_slot_sorted_by_distance() -> void:
	var buf := PackedFloat32Array()
	for tag: float in [5.0, 1.0, 3.0]:
		var row := PackedFloat32Array()
		row.resize(TreeField.STRIDE)
		row.fill(tag)
		buf.append_array(row)
	var slot: Array = [buf, 3, PackedFloat32Array([5.0, 1.0, 3.0])]
	TreeField._sort_slot(slot)
	check_eq(slot[2], PackedFloat32Array([1.0, 3.0, 5.0]), "distances ascending")
	var out: PackedFloat32Array = slot[0]
	for n in 3:
		var first := out[n * TreeField.STRIDE]
		var last := out[(n + 1) * TreeField.STRIDE - 1]
		check_eq(first, (slot[2] as PackedFloat32Array)[n], "row %d moved with its distance" % n)
		check_eq(last, first, "row %d kept whole" % n)


func test_near_cut_covers_every_visible_tree() -> void:
	if not _setup():
		return
	# No fade band in this tuning: a tier keeps nothing past its end, and a
	# tree within it of the eye is within end + offset of the build point.
	check_eq(_field.near_cut_m(TreeField.T0, 2.5), 42.5, "T0 end + offset")
	check_eq(_field.near_cut_m(TreeField.T1, 0.0), 120.0, "T1 end")


func test_t2_casters_ring_ends_at_the_shadow_distance() -> void:
	if not _setup():
		return
	check(not _field.t2_ring(), "no T2 shadows: no ring")
	check(_field.near_window(TreeField.T2).y < _field.near_window(TreeField.T2).x, "empty window")
	_field.t2_shadows = true
	_field.shadow_distance_m = 100.0
	check(not _field.t2_ring(), "shadows end inside T1: no ring")
	_field.shadow_distance_m = 200.0
	check(_field.t2_ring(), "shadows reach into T2: ring")
	check_eq(_field.near_cut_m(TreeField.T2, 3.0), 203.0, "cut at the shadow distance + offset")
	var w := _field.near_window(TreeField.T2)
	check_near(w.x, 120.0 - TreeField.NEAR_SLACK_M, 1e-4, "from the T1 end less the slack")
	check_near(w.y, 200.0 + TreeField.NEAR_SLACK_M, 1e-4, "to the shadow distance plus the slack")
	_field.shadow_distance_m = 900.0
	check_eq(_field.near_cut_m(TreeField.T2, 0.0), 450.0, "never past the T2 end")
