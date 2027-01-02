extends TestCase
## Terrain node: setup from the world files, re-selection thresholds, the
## widened culling volume, and the node inside the running game.

var _world: WorldData
var _terrain: Terrain
var _cam: Camera3D


func before_each() -> void:
	_world = WorldData.new()
	_terrain = Terrain.new()
	_cam = Camera3D.new()
	tree.root.add_child(_terrain)
	tree.root.add_child(_cam)


func after_each() -> void:
	_cam.free()
	_terrain.free()
	_world.free()


func _setup(dir: String) -> bool:
	if not check(_world.load_dir(dir), "load %s: %s" % [dir, ", ".join(_world.errors)]):
		return false
	return check(_terrain.setup(_world), "setup %s: %s" % [dir, ", ".join(_terrain.errors)])


func test_setup_on_both_worlds() -> void:
	for dir: String in [WorldData.default_dir(), ContentDB.SAMPLE_ROOT + "/world"]:
		if not _setup(dir):
			continue
		check(_terrain.is_ready(), "draw node added")
		var mat := _terrain.draw_node()
		var tex: Texture2D = (mat.material_override as ShaderMaterial).get_shader_parameter(
			"height_tex"
		)
		check_eq(tex.get_width(), _world.samples - 1, "height texture drops the last column")
		var y := _world.height_at(0.0, 0.0) + 2.0
		_cam.look_at_from_position(Vector3(0.0, y, 0.0), Vector3(10.0, y - 1.0, 0.0))
		check(_terrain.update_for(_cam), "first update selects")
		check(_terrain.instances > 0, "%s: patches selected" % dir)
		check_eq(mat.multimesh.visible_instance_count, _terrain.instances)


func test_the_patch_has_no_more_quads_than_are_drawn() -> void:
	for quads: int in [16, 32]:
		var mesh := Terrain.patch_mesh(quads)
		check_eq(mesh.surface_get_array_index_len(0), quads * quads * 6, "%d a side" % quads)
		check_near(mesh.get_aabb().end.x, 1.0, 1e-4, "one wide")
		check_near(mesh.get_aabb().end.z, 1.0, 1e-4, "one deep")
	if not _setup(WorldData.default_dir()):
		return
	var side: Variant = Quality.value("terrain_quads")
	var want := int(side) if side != null else TerrainLod.PATCH_QUADS
	var drawn := _terrain.draw_node().multimesh.mesh as ArrayMesh
	check_eq(drawn.surface_get_array_index_len(0), want * want * 6, "as the preset says")
	var mat := _terrain.draw_node().material_override as ShaderMaterial
	check_eq(mat.get_shader_parameter("mesh_quads"), float(want), "and the shader knows it")


func test_reselects_only_past_the_thresholds() -> void:
	if not _setup(WorldData.default_dir()):
		return
	var y := _world.height_at(0.0, 0.0) + 2.0
	var at := Vector3(0.0, y, 0.0)
	_cam.look_at_from_position(at, at + Vector3(1.0, 0.0, 0.0))
	_terrain.update_for(_cam)
	_cam.global_position = at + Vector3(3.9, 0.0, 0.0)
	check(not _terrain.update_for(_cam), "3.9 m is below the move threshold")
	_cam.rotate_y(deg_to_rad(4.5))
	check(not _terrain.update_for(_cam), "4.5 degrees is below the turn threshold")
	_cam.global_position = at + Vector3(4.1, 0.0, 0.0)
	check(_terrain.update_for(_cam), "4.1 m from the last selection")
	_cam.rotate_y(deg_to_rad(5.5))
	check(_terrain.update_for(_cam), "5.5 degrees from the last selection")
	check_eq(_terrain.selections, 3)


func test_culling_volume_holds_what_the_camera_sees_after_small_moves() -> void:
	# Points inside the frustum of a camera moved < 4 m and turned < 5 degrees
	# must be inside the planes of the original selection.
	_cam.fov = 75.0
	_cam.far = 3000.0
	_cam.look_at_from_position(Vector3(10.0, 50.0, -20.0), Vector3(400.0, 0.0, 300.0))
	var planes := Terrain.culling_planes(_cam)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var outside := 0
	for i in 200:
		var moved := Transform3D(_cam.global_transform)
		moved = moved.rotated_local(Vector3.UP, deg_to_rad(rng.randf_range(-4.9, 4.9)))
		moved.origin += Vector3(rng.randf(), rng.randf(), rng.randf()).normalized() * 3.9
		# a point inside the moved camera's own frustum (vertical fov kept)
		var size := _cam.get_viewport().get_visible_rect().size
		var ty := tan(deg_to_rad(_cam.fov) * 0.5)
		var tx := ty * size.x / size.y
		var z := rng.randf_range(_cam.near, _cam.far)
		var local := Vector3(rng.randf_range(-tx, tx), rng.randf_range(-ty, ty), -1.0) * z
		var p := moved * local
		for pl in planes:
			if pl.distance_to(p) > 0.0:
				outside += 1
				break
	check_eq(outside, 0, "points seen after a small move lie outside the culling volume")


func test_the_game_sets_up_its_terrain() -> void:
	check_eq(await App.start_game("slot_1", true), OK)
	await tree.process_frame
	var game := Game.current
	if not check(game != null, "game scene running"):
		return
	check(game.terrain.is_ready(), "terrain draw node in the game")


func test_surface_rules_follow_the_tuning() -> void:
	for dir: String in [WorldData.default_dir(), ContentDB.SAMPLE_ROOT + "/world"]:
		if not _setup(dir):
			continue
		var cfg := ContentDB.tuning("terrain")
		var layers: Array = cfg.layers
		var mat := _terrain.draw_node().material_override as ShaderMaterial
		var table: PackedInt32Array = mat.get_shader_parameter("biome_layer")
		for key: String in cfg.biome_layer:
			check_eq(table[int(key)], layers.find(cfg.biome_layer[key]), "biome %s" % key)
		var slope: PackedInt32Array = mat.get_shader_parameter("slope_layer")
		check_eq(slope[0], layers.find(cfg.slope_layers[0].layer), "first slope layer")
		check_eq(mat.get_shader_parameter("dirt_layer"), layers.find(cfg.dirt_layer))
		check_eq(mat.get_shader_parameter("snow_biome"), int(cfg.get("snow_biome", -1)))
		var have_all := true
		for name: String in layers:
			for kind: String in ["ah", "nra"]:
				have_all = (
					have_all
					and ResourceLoader.exists(
						(
							"%s/%s/%s%s_%s.png"
							% [
								ContentDB.root,
								Terrain.TEXTURE_DIR,
								Terrain.TEXTURE_PREFIX,
								name,
								kind
							]
						)
					)
				)
		check_eq(_terrain.layer_count(), layers.size() if have_all else 0, "%s layers" % dir)
		check_eq(mat.get_shader_parameter("use_mask"), _world.hashes.has("mask.bin"))
		_terrain.set_wetness(2.0)
		check_eq(mat.get_shader_parameter("wetness"), 1.0, "wetness clamped")


func test_layer_shares_follow_the_layer_order() -> void:
	var shares := Terrain.layer_shares(["a", "b", "c"], {"b": 0.5, "x": 1.0})
	check_eq(shares.size(), Terrain.MAX_LAYERS, "one per slot")
	check_eq(Array(shares).slice(0, 4), [0.0, 0.5, 0.0, 0.0], "listed layers only")


func test_layer_tints_follow_the_layer_order() -> void:
	var tints := Terrain.layer_tints(
		["moss", "clay"], {"clay": [0.5, 1.0, 1.5], "other": [0, 0, 0]}
	)
	check_eq(tints.size(), Terrain.MAX_LAYERS, "one for each slot of the shader")
	check_eq(tints[0], Vector3.ONE, "not listed: as painted")
	check_eq(tints[1], Vector3(0.5, 1.0, 1.5), "listed")


func test_layer_images_keep_a_shared_compressed_format() -> void:
	var make := func(compressed: bool) -> Image:
		var img := Image.create_empty(16, 16, true, Image.FORMAT_RGBA8)
		img.fill(Color(0.4, 0.5, 0.2, 0.5))
		if compressed:
			img.compress(Image.COMPRESS_S3TC)
		return img
	var packed: Array[Image] = [make.call(true), make.call(true)]
	var format := packed[0].get_format()
	Terrain.same_format(packed)
	check_eq(packed[0].get_format(), format, "both compressed: kept")
	var mixed: Array[Image] = [make.call(true), make.call(false)]
	Terrain.same_format(mixed)
	for img in mixed:
		check_eq(img.get_format(), Image.FORMAT_RGBA8, "mixed: unpacked")
		check(img.has_mipmaps(), "mixed: mipmaps made")


func test_layer_tile_sizes_fall_back_to_the_shared_one() -> void:
	var tiles := Terrain.layer_tiles(["a", "b"], {"tile_m": 3.0, "layer_tile_m": {"b": 5.0}})
	check_eq(tiles.size(), Terrain.MAX_LAYERS)
	check_eq([tiles[0], tiles[1]], [3.0, 5.0])


func test_patch_rules_name_layers_and_leave_unused_slots_off() -> void:
	var p := Terrain.patch_params(
		["floor", "moss"],
		[{"in": "floor", "layer": "moss", "size_m": 4.0, "cover": 0.25, "edge": 0.1}]
	)
	var unused := PackedInt32Array()
	unused.resize(Terrain.MAX_PATCHES - 1)
	unused.fill(-1)
	check_eq(p.patch_in, PackedInt32Array([0]) + unused)
	check_eq(p.patch_count, 1, "the shader looks at no empty slot")
	check_eq(p.patch_layer, PackedInt32Array([1]) + unused)
	check((p.patch_shape[0] as Vector3).is_equal_approx(Vector3(4.0, 0.25, 0.1)), "patch shape")


func test_ground_noise_is_spread_evenly() -> void:
	# A patch rule covering a quarter of the ground must cover about a quarter.
	var data := Terrain.noise_image(128).get_data()
	for channel in 2:
		var above := 0
		for i in 128 * 128:
			if data[i * 4 + channel] > 191:
				above += 1
		check_near(above / float(128 * 128), 0.25, 0.03, "channel %d" % channel)


func test_far_plants_start_where_the_near_ones_end() -> void:
	var cfg := {
		"from_share": 0.5,
		"to_share": 1.0,
		"layers": {"b": {"colour": "#ffffff", "share": 0.6}},
	}
	var p := Terrain.cover_params(["a", "b"], cfg, 40)
	check_eq(p.cover_from_m, 20.0, "from half the plants' radius")
	check_eq(p.cover_to_m, 40.0, "to all of it")
	var cover: PackedVector4Array = p.layer_cover
	check_eq(cover[0], Vector4.ZERO, "a layer without plants stays bare")
	check(absf(cover[1].w - 0.6) < 0.001, "the share of the second: %s" % cover[1])
	check_eq(Terrain.cover_params(["a"], {}, 40).cover_to_m, 0.0, "off without data")


func test_a_picture_with_mipmaps_is_used_as_it_is() -> void:
	var img := Image.create_empty(16, 16, false, Image.FORMAT_RGB8)
	var plain := ImageTexture.create_from_image(img)
	var made := Terrain.with_mipmaps(plain)
	check(made != plain, "a copy")
	check(made.get_image().has_mipmaps(), "that has them")
	check_eq(Terrain.with_mipmaps(made), made, "no second copy")
