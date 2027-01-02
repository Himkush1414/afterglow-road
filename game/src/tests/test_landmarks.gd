extends TestCase
## Landmarks: placing, distance tiers and errors, with a small made-up model.

const DIR := "user://landmark_test"

var _world: WorldData
var _marks: Landmarks


func before_each() -> void:
	_world = WorldData.new()
	_marks = Landmarks.new()
	tree.root.add_child(_marks)
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))


func after_each() -> void:
	_marks.free()
	_world.free()
	if DirAccess.dir_exists_absolute(DIR):
		for f: String in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR.path_join(f))
		DirAccess.remove_absolute(DIR)


## A scene with `tiers` boxes named like the tiers of a model.
func _model(tiers: int) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var scene := Node3D.new()
	for k in tiers:
		var part := MeshInstance3D.new()
		part.name = "big_t%d" % k
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
		part.mesh = mesh
		scene.add_child(part)
		part.owner = scene
	var packed := PackedScene.new()
	packed.pack(scene)
	ResourceSaver.save(packed, DIR + "/big_%d.tscn" % tiers)
	scene.free()


func _item(model: String) -> Dictionary:
	return {
		"id": "big",
		"model": model,
		"bark": "bark",
		"leaf": "leaf",
		"map": [40.0, 60.0],
		"yaw_deg": 90.0,
		"sink_m": 0.5,
		"height_m": 30.0,
		"flex": 0.5,
		"tiers_m": [90.0, 400.0],
	}


func test_an_entry_may_say_its_height_itself() -> void:
	_model(3)
	var far := _item("big_3.tscn")
	far.map = [-4000.0, -2500.0]
	far["y_m"] = 180.0
	_marks.setup(_world, [far], DIR)
	check_eq(_marks.get_child_count(), 1, "outside the map")
	var node := _marks.get_child(0) as Node3D
	check_near(node.position.y, 179.5, 1e-4, "its height less what is sunk")
	check_near(node.position.x, _world.map_to_world(Vector3(-4000, 0, 0)).x, 1e-3)
	check(node.is_in_group(OuterRing.FAR_GROUP), "says that it stands outside")


func test_tier_ranges() -> void:
	check_eq(Landmarks.tier_range([90, 400], 0), Vector2(0, 90), "nearest")
	check_eq(Landmarks.tier_range([90, 400], 1), Vector2(90, 400), "middle")
	check_eq(Landmarks.tier_range([90, 400], 2), Vector2(400, 0), "farthest has no end")


func test_stands_on_the_ground_with_tiers_and_a_solid_shape() -> void:
	_model(3)
	var item := _item("big_3.tscn")
	item.roof_m = 7.0
	_marks.setup(_world, [item], DIR)
	if not check_eq(_marks.get_child_count(), 1, "one landmark"):
		return
	var node := _marks.get_child(0) as Node3D
	check_eq(_marks.roofs.size(), 1, "its crown keeps the rain off")
	check_near(_marks.roofs[0].z, 7.0, 0.001, "as far as it says")
	var at := _world.map_to_world(Vector3(40.0, 0.0, 60.0))
	check_near(node.position.x, at.x, 0.001, "x")
	check_near(node.position.z, at.z, 0.001, "z")
	check_near(node.position.y, _world.height_at(at.x, at.z) - 0.5, 0.001, "sunk a little")
	var parts := node.find_children("*", "MeshInstance3D", true, false)
	check_eq(parts.size(), 4, "three tiers and the near shadow")
	check_eq(node.find_children("*", "StaticBody3D", true, false).size(), 1, "solid")


func test_errors_name_what_is_missing() -> void:
	_model(2)
	check(not _marks.setup(_world, [_item("nowhere.glb")], DIR), "no such model")
	check(_marks.errors[0].contains("nowhere.glb"), "named")
	check(not _marks.setup(_world, [_item("big_2.tscn")], DIR), "too few tiers")
	var bare := _item("big_2.tscn")
	bare.erase("tiers_m")
	check(not _marks.setup(_world, [bare], DIR), "a tree without its distances")
	check(_marks.errors[0].contains("tiers_m"), "named")
	check_eq(_marks.get_child_count(), 0, "nothing placed")


## A box of the material "stone", two metres up.
func _slab() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
	var own := StandardMaterial3D.new()
	own.resource_name = "stone"
	mesh.surface_set_material(0, own)
	var scene := Node3D.new()
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position.y = 2.0
	scene.add_child(part)
	part.owner = scene
	var packed := PackedScene.new()
	packed.pack(scene)
	ResourceSaver.save(packed, DIR + "/slab.tscn")
	scene.free()


func test_an_object_wears_its_looks() -> void:
	_slab()
	var item := {"id": "slab", "model": "slab.tscn", "map": [40.0, 60.0], "gone_m": 200.0}
	item["looks"] = {"stone": {"colour": "#ff0000", "roughness": 0.5}}
	check(_marks.setup(_world, [item], DIR), ", ".join(_marks.errors))
	var shown := _marks.find_children("*", "MeshInstance3D", true, false)
	if not check_eq(shown.size(), 1, "one part"):
		return
	var show := shown[0] as MeshInstance3D
	var look := show.get_surface_override_material(0) as StandardMaterial3D
	check_eq(look.albedo_color, Color.RED, "colour")
	check_near(look.roughness, 0.5, 0.001, "roughness")
	check_near(show.position.y, 2.0, 0.001, "keeps its place in the model")
	check_eq(show.visibility_range_end, 200.0, "gone far away")
	var solid := _marks.find_children("*", "StaticBody3D", true, false)
	if check_eq(solid.size(), 1, "solid"):
		var layers := (solid[0] as StaticBody3D).collision_layer
		check_eq(layers & Region.CLIFF_LAYERS, Region.CLIFF_LAYERS, "it shelters like a cliff")
	item["looks"] = {"wood": {}}
	check(not _marks.setup(_world, [item], DIR), "a material without a look")
	check(_marks.errors[0].contains("stone"), "named")


func test_a_weathered_body_gets_its_surface() -> void:
	var look := {
		"weathered": true,
		"albedo": "a.tres",
		"normal": "n.tres",
		"map_m": 7.0,
		"grain": 1,
		"relief": 0.4,
		"plain": 0.5,
		"second": "#0000ff",
	}
	DirAccess.make_dir_recursive_absolute(DIR)
	for file: String in ["a.tres", "n.tres"]:
		ResourceSaver.save(GradientTexture2D.new(), DIR.path_join(file))
	var made := _marks._look(look, DIR) as ShaderMaterial
	if not check(made != null, ", ".join(_marks.errors)):
		return
	check_eq(made.shader.resource_path, RockKit.WEATHERED_SHADER, "its shader")
	check(made.get_shader_parameter("albedo_height") is GradientTexture2D, "its surface")
	check(made.get_shader_parameter("normal_rough_ao") is GradientTexture2D, "its relief")
	check_eq(made.get_shader_parameter("map_m"), 7.0, "size of the surface")
	check_eq(made.get_shader_parameter("grain"), 1, "way of the grain")
	check_eq(made.get_shader_parameter("plain"), 0.5, "evenness")
	check_eq(made.get_shader_parameter("second_colour"), Color.BLUE, "second colour")
	RockKit.shared().set_wetness(0.75)
	check_eq(made.get_shader_parameter("wetness"), 0.75, "rain wets it")
	RockKit.shared().set_wetness(0.0)


func test_cloth_moves_in_the_wind_and_stops_nobody() -> void:
	_slab()
	var item := {"id": "flag", "model": "slab.tscn", "map": [40.0, 60.0]}
	item["looks"] = {"stone": {"cloth": true, "flies": true, "long_m": 4.0}}
	check(_marks.setup(_world, [item], DIR), ", ".join(_marks.errors))
	var show := _marks.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var look := show.get_surface_override_material(0) as ShaderMaterial
	check_eq(look.shader.resource_path, Landmarks.CLOTH, "its own shader")
	check_eq(look.get_shader_parameter("flies"), true, "it flies")
	check_eq(look.get_shader_parameter("long_m"), 4.0, "its length")
	check(show.extra_cull_margin > 1.0, "still drawn when the wind carries it aside")
	check_eq(_marks.find_children("*", "StaticBody3D", true, false).size(), 0, "not solid")


func test_a_recorded_cloth_gets_its_motion() -> void:
	_slab()
	var image := Image.create_empty(6, 8, false, Image.FORMAT_RGBAH)
	ResourceSaver.save(ImageTexture.create_from_image(image), DIR.path_join("motion.res"))
	var look := {"cloth": true, "flies": true, "long_m": 4.0, "motion": "motion.res"}
	look.merge({"motion_grid": [3, 2], "motion_fps": 20, "high_m": 2.5})
	var item := {"id": "flag", "model": "slab.tscn", "map": [40.0, 60.0], "looks": {"stone": look}}
	check(_marks.setup(_world, [item], DIR), ", ".join(_marks.errors))
	var show := _marks.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mat := show.get_surface_override_material(0) as ShaderMaterial
	check_eq(mat.get_shader_parameter("motion_grid"), Vector2i(3, 2), "its grid")
	check_eq((mat.get_shader_parameter("motion_map") as Texture2D).get_width(), 6, "a point each")
	check_eq(mat.get_shader_parameter("motion_fps"), 20.0, "its pace")
	check_eq(mat.get_shader_parameter("high_m"), 2.5, "its height")


func test_a_tint_may_lighten() -> void:
	check_eq(Landmarks.tint_of({}), Color.WHITE, "as painted")
	var light := Landmarks.tint_of({"tint": "#ff8080", "gain": 1.5}).srgb_to_linear()
	check_near(light.r, 1.5, 1e-3, "over 1")
	check_near(light.g, 1.5 * Color.html("#808080").srgb_to_linear().g, 1e-3, "each share alike")


func test_slates_can_have_a_colour_of_their_own() -> void:
	var look := {"stonework": true, "tint": "#ffeedd", "gain": 0.9}
	check_eq(Landmarks.roof_of(look), Landmarks.tint_of(look), "else like the stone")
	look["roof"] = {"tint": "#8090a0"}
	check_eq(Landmarks.roof_of(look), Landmarks.tint_of({"tint": "#8090a0"}), "their own")


func test_a_mesh_gets_the_marks_of_fire_that_reach_it() -> void:
	var box := AABB(Vector3.ZERO, Vector3(10.0, 10.0, 10.0))
	var found := Landmarks.burns_on(box, [[14, 5, 5, 3], [40, 5, 5, 8], [5, 5, 5, 6]])
	check_eq(found, [Vector4(5, 5, 5, 6), Vector4(14, 5, 5, 3)], "near ones, the largest first")
	var many := range(20).map(func(i: int) -> Array: return [5, 5, 5, 1 + i])
	check_eq(Landmarks.burns_on(box, many).size(), Landmarks.BURNS, "no more than it can show")
	check_eq(Landmarks.burns_on(box, []).size(), 0, "none")


func test_entries_of_one_model_share_its_shape_and_material() -> void:
	_slab()
	var one := {"id": "one", "model": "slab.tscn", "map": [40.0, 60.0]}
	one["looks"] = {"stone": {"colour": "#808080"}}
	var two := one.duplicate()
	two.merge({"id": "two", "map": [70.0, 60.0]}, true)
	check(_marks.setup(_world, [one, two], DIR), ", ".join(_marks.errors))
	var solids := _marks.find_children("*", "CollisionShape3D", true, false)
	if check_eq(solids.size(), 2, "each is solid"):
		check(solids[0].shape == solids[1].shape, "with the same shape")
	var shown := _marks.find_children("*", "MeshInstance3D", true, false)
	var looks := shown.map(
		func(m: MeshInstance3D) -> Material: return m.get_surface_override_material(0)
	)
	check(looks[0] == looks[1], "and the same material")


func test_plants_grow_on_and_round_an_object() -> void:
	_slab()
	var item := {"id": "slab", "model": "slab.tscn", "map": [40.0, 60.0], "sink_m": 0.5}
	item["looks"] = {"stone": {}}
	item["plants"] = [{"of": "cover", "type": "tuft", "at": [[3.0, 1.0], [0.0, 0.0, 2.5]]}]
	check(not _marks.setup(_world, [item], DIR), "a plant nobody knows")
	check(_marks.errors[0].contains("tuft"), "named")
	var blades := {"count": 4, "height_m": [0.1, 0.2], "width_m": 0.01, "spread_m": 0.1}
	blades.merge({"bend": 0.5, "colour": "#405020", "dry_colour": "#605020"})
	_marks.covers = {"cover": {"types": {"tuft": {"variants": 1, "blades": blades}}}}
	check(_marks.setup(_world, [item], DIR), ", ".join(_marks.errors))
	var shown := _marks.find_children("*", "MultiMeshInstance3D", true, false)
	if not check_eq(shown.size(), 1, "one bed"):
		return
	var many := (shown[0] as MultiMeshInstance3D).multimesh
	check_eq(many.instance_count, 2, "both plants")
	var slab := _marks.get_child(0) as Node3D
	var on_ground := slab.transform * Landmarks.plant_spot(slab, [3.0, 1.0], _world)
	check_near(on_ground.y, _world.height_at(on_ground.x, on_ground.z), 0.01, "on the ground")
	check_eq(Landmarks.plant_spot(slab, [0.0, 0.0, 2.5], _world), Vector3(0, 2.5, 0), "on it")


func test_plants_far_away_are_shown_in_their_simpler_form() -> void:
	_slab()
	var item := {"id": "slab", "model": "slab.tscn", "map": [40.0, 60.0], "looks": {"stone": {}}}
	var at := [[1.0, 1.0], [2.0, 1.0], [30.0, 1.0]]
	item["plants"] = [{"of": "cover", "type": "tuft", "near_m": 10, "gone_m": 50, "at": at}]
	var blades := {"count": 8, "height_m": [0.1, 0.2], "width_m": 0.01, "spread_m": 0.1}
	blades.merge({"bend": 0.5, "colour": "#405020", "dry_colour": "#605020"})
	_marks.covers = {"cover": {"types": {"tuft": {"variants": 1, "blades": blades}}}}
	check(_marks.setup(_world, [item], DIR), ", ".join(_marks.errors))
	var shown := _marks.find_children("*", "MultiMeshInstance3D", true, false)
	if not check_eq(shown.size(), 4, "two patches, each near and far"):
		return
	var near := shown[0] as MultiMeshInstance3D
	var far := shown[1] as MultiMeshInstance3D
	check_eq(near.visibility_range_end, 10.0)
	check_eq(far.visibility_range_begin, 10.0, "one takes over from the other")
	check_eq(far.visibility_range_end, 50.0)
	check_eq(far.multimesh.instance_count, near.multimesh.instance_count, "the same plants")
	check(far.multimesh.mesh != near.multimesh.mesh, "in a lighter mesh")


func test_a_field_stands_in_rows_with_gaps() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var rows := {"size_m": [20.0, 10.0], "row_m": 1.0, "step_m": 0.5}
	var full := Landmarks.row_spots(rows, rng)
	check_eq(full.size(), 41 * 11, "a plant every step of every row")
	var far := 0.0
	for at: Array in full:
		far = maxf(far, absf(float(at[1]) - roundf(float(at[1]))))
		check(absf(float(at[0])) < 10.3 and absf(float(at[1])) < 5.3, "inside the field")
	check(far < 0.07, "close to its row")
	rows["gone"] = 0.4
	var left := Landmarks.row_spots(rows, rng).size()
	check(left > full.size() * 0.35 and left < full.size() * 0.85, "gaps: %d left" % left)


func _ball(at: Vector3, shadow: GeometryInstance3D.ShadowCastingSetting) -> MeshInstance3D:
	var ball := MeshInstance3D.new()
	ball.mesh = SphereMesh.new()
	ball.position = at
	ball.cast_shadow = shadow
	ball.visibility_range_end = 300.0
	return ball


func test_a_part_far_from_the_middle_waits_for_the_far_model() -> void:
	var node := Node3D.new()
	var high := _ball(Vector3(0, 80, 0), GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var mid := _ball(Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var shade := _ball(Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	var far := _ball(Vector3.ZERO, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	for m: Node in [high, mid, shade, far]:
		node.add_child(m)
	Landmarks.hand_over(node, [high, mid] as Array[Node])
	check_eq(high.get_node(high.visibility_parent), far, "the far model decides")
	check_eq(mid.get_node(mid.visibility_parent), far)
	check_eq(high.visibility_range_end, 380.0, "still there when the far model is not yet")
	check_eq(mid.visibility_range_end, 300.0)
	check(far.visibility_parent.is_empty() and shade.visibility_parent.is_empty())
	node.free()


func test_a_simpler_model_takes_over_from_afar() -> void:
	_slab()
	var file := ""
	for f: String in DirAccess.get_files_at(DIR):
		file = f
	var item := {
		"id": "hall",
		"model": file,
		"far_model": file,
		"far_from_m": 300.0,
		"gone_m": 5000.0,
		"map": [40.0, 60.0],
		"yaw_deg": 0.0,
		"sink_m": 0.0,
		"looks": {"stone": {"masonry": true, "moss": 0.4}},
	}
	check(_marks.setup(_world, [item], DIR), ", ".join(_marks.errors))
	var node := _marks.get_child(0) as Node3D
	var parts := node.find_children("*", "MeshInstance3D", true, false)
	if not check_eq(parts.size(), 3, "near, far and the far one's shadow"):
		return
	var off := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var only := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	check_eq((parts[0] as MeshInstance3D).visibility_range_end, 300.0, "near")
	check_eq((parts[0] as MeshInstance3D).cast_shadow, off)
	check_eq((parts[1] as MeshInstance3D).visibility_range_begin, 300.0, "far")
	check_eq((parts[1] as MeshInstance3D).visibility_range_end, 5000.0)
	check_eq((parts[2] as MeshInstance3D).cast_shadow, only, "its shadow near by")
	check_eq((parts[2] as MeshInstance3D).visibility_range_end, 300.0)
	var look := (parts[0] as MeshInstance3D).get_surface_override_material(0)
	check(look is ShaderMaterial, "the stone of ruined houses")
	check_eq(node.find_children("*", "StaticBody3D", true, false).size(), 1, "solid once")
