extends TestCase
## OuterRing: mesh layout (cells outside the map, skirt), colours by height
## band and slope, layer means, and setup on the real and sample worlds.

const RED := Color(1.0, 0.0, 0.0)
const BLUE := Color(0.0, 0.0, 1.0)
const GREY := Color(0.5, 0.5, 0.5)


func _flat(n: int, y: float) -> PackedFloat32Array:
	var h := PackedFloat32Array()
	h.resize(n * n)
	h.fill(y)
	return h


func test_the_full_grid_has_the_planned_triangles() -> void:
	var shape := {
		"n": OuterRing.CELLS + 1,
		"cell_m": OuterRing.CELL_M,
		"lo_m": OuterRing.LO_M,
		"map_m": 8192.0,
		"origin": 8192.0 * 0.5,
		"skirt_m": 16.0
	}
	var mesh := OuterRing.build_mesh(_flat(OuterRing.CELLS + 1, 10.0), shape, [], [])
	var tris := mesh.surface_get_array_index_len(0) / 3
	# (160^2 - 64^2) cells x 2, plus 256 inner edges x 2 quads x 2 triangles
	check_eq(tris, 43008 + 1024, "cells outside the map and the skirt")


func test_small_grid_layout_and_skirt() -> void:
	# 4 x 4 cells of 100 m from -100: the map (0..200) covers the middle 2 x 2
	var shape := {
		"n": 5, "cell_m": 100.0, "lo_m": -100.0, "map_m": 200.0, "origin": 100.0, "skirt_m": 5.0
	}
	var mesh := OuterRing.build_mesh(_flat(5, 3.0), shape, [], [])
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	check_eq(verts[0], Vector3(-200.0, 3.0, -200.0), "first vertex in engine coordinates")
	check_eq(verts[24], Vector3(200.0, 3.0, 200.0), "last grid vertex")
	check_eq(idx.size() / 3, (16 - 4) * 2 + 8 * 4, "12 cells and 8 skirt edges")
	var lowest := INF
	for v in verts:
		lowest = minf(lowest, v.y)
	check_eq(lowest, -2.0, "the skirt hangs 5 m below the edge")
	for t in range(0, 24 * 3, 3):  # no grid triangle has all corners strictly inside the map
		var inside := true
		for k in 3:
			var v := verts[idx[t + k]]
			inside = inside and absf(v.x) < 100.0 + 1e-3 and absf(v.z) < 100.0 + 1e-3
		check(not inside, "triangle %d is outside the map" % (t / 3))


func test_sectors_hold_every_triangle_once() -> void:
	var shape := {
		"n": 5, "cell_m": 100.0, "lo_m": -100.0, "map_m": 200.0, "origin": 100.0, "skirt_m": 5.0
	}
	var whole := OuterRing.build_mesh(_flat(5, 3.0), shape, [], [])
	var parts := OuterRing.sectors(whole, 4)
	check_eq(parts.size(), 4, "one mesh for each sector")
	var tris := 0
	for part in parts:
		tris += part.surface_get_array_index_len(0) / 3
		check(part.get_aabb().size.x < whole.get_aabb().size.x, "smaller than the whole")
	check_eq(tris, whole.surface_get_array_index_len(0) / 3, "none lost, none twice")


func test_colour_by_height_band_then_slope() -> void:
	var bands := [[2.5, RED], [600.0, GREY]]
	var slopes := [[30.0, BLUE]]
	check_eq(OuterRing.colour_at(1.0, 5.0, bands, slopes), RED, "low and flat")
	check_eq(OuterRing.colour_at(100.0, 5.0, bands, slopes), GREY, "middle band")
	check_eq(OuterRing.colour_at(100.0, 31.0, bands, slopes), BLUE, "steep overrides")
	check_eq(
		OuterRing.colour_at(900.0, 5.0, bands, slopes),
		OuterRing.FALLBACK.srgb_to_linear(),
		"above every band"
	)


func test_mean_colour_is_the_mean_albedo() -> void:
	var a := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	a.fill(Color8(200, 100, 50))
	var b := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	for y in 8:
		for x in 8:
			b.set_pixel(x, y, Color8(0, 0, 0) if (x + y) % 2 == 0 else Color8(255, 255, 255))
	b.generate_mipmaps()
	check(OuterRing.mean_colour(a).is_equal_approx(Color8(200, 100, 50).srgb_to_linear()), "solid")
	check(absf(OuterRing.mean_colour(b).linear_to_srgb().r - 0.5) < 0.02, "checkerboard averages")
	var means: Array[Color] = [RED]
	check_eq(OuterRing._colour(means, ["a", "b"], "a"), RED, "known layer")
	check_eq(
		OuterRing._colour(means, ["a", "b"], "b"), OuterRing.FALLBACK.srgb_to_linear(), "no mean"
	)
	check_eq(OuterRing._colour(means, ["a"], "z"), OuterRing.FALLBACK.srgb_to_linear(), "unknown")


func test_setup_on_the_worlds() -> void:
	for dir: String in [WorldData.default_dir(), ContentDB.SAMPLE_ROOT + "/world"]:
		var world := WorldData.new()
		if not check(world.load_dir(dir), "load %s" % dir):
			world.free()
			continue
		var ring := OuterRing.new()
		var none: Array[Color] = []
		check(ring.setup(world, [], none), "%s: %s" % [dir, ring.errors])
		if world.hashes.has(OuterRing.FILE):
			check(
				ring.visible and ring.triangles > 40000,
				"%s: ring drawn (%d)" % [dir, ring.triangles]
			)
		else:
			check(not ring.visible and ring.get_child_count() == 0, "%s: no file, no ring" % dir)
		ring.free()
		world.free()


func test_far_lakes_lie_at_their_place_and_level() -> void:
	var world := WorldData.new()
	world.origin_offset_m = 1000.0
	var cfg := {"x": 400, "z": -900, "a_m": 300, "b_m": 200, "level_m": 57}
	var lake := OuterRing._lake(cfg, world)
	check_eq(lake.position, Vector3(-600.0, 57.0, -1900.0), "engine coordinates")
	check_eq((lake.mesh as PlaneMesh).size, Vector2(600.0, 400.0), "half axes")
	lake.free()
	world.free()


func test_the_shader_has_room_for_the_fields() -> void:
	var code := FileAccess.get_file_as_string(OuterRing.SHADER)
	check(code.contains("const int FIELDS = %d;" % OuterRing.MAX_FIELDS), "same number in both")


func test_woods_reach_the_shader_with_their_colours() -> void:
	var code := (load(OuterRing.SHADER) as Shader).code
	check(code.contains("const int WOODS = %d;" % OuterRing.MAX_WOODS), "room for as many")
	var world := WorldData.new()
	var mat := ShaderMaterial.new()
	OuterRing._plant(mat, world, {})
	check_eq(mat.get_shader_parameter("woods_count"), 0, "none without numbers")
	var stand := {"x": 5.0, "z": 7.0, "full_m": 10.0, "none_m": 20.0}
	stand.merge({"dark": "#102030", "light": "#405060"})
	OuterRing._plant(mat, world, {"share": 0.5, "stands": [stand]})
	check_eq(mat.get_shader_parameter("woods_count"), 1)
	var at: PackedVector4Array = mat.get_shader_parameter("woods_at")
	check_eq(at.size(), OuterRing.MAX_WOODS, "every place of the list is filled")
	check_eq(at[0], Vector4(5.0 - world.corner_m, 7.0 - world.corner_m, 10.0, 20.0))
	check_eq((mat.get_shader_parameter("woods_dark") as PackedColorArray)[0], Color("#102030"))


func test_snow_lies_lower_in_one_stretch() -> void:
	var ring := OuterRing.new()
	var world := WorldData.new()
	var mat := ShaderMaterial.new()
	mat.shader = load(OuterRing.SHADER)
	ring._paint(mat, world, {})
	check(mat.get_shader_parameter("snow_lower_m") == null, "nowhere without numbers")
	var low := {"x": 5.0, "z": 7.0, "full_m": 10.0, "none_m": 20.0, "lower_m": 300.0}
	ring._paint(mat, world, {"outer_snow_low": low})
	var at := Vector4(5.0 - world.corner_m, 7.0 - world.corner_m, 10.0, 20.0)
	check_eq(mat.get_shader_parameter("snow_low"), at)
	check_eq(mat.get_shader_parameter("snow_lower_m"), 300.0)
	ring.free()
