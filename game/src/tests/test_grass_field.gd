extends TestCase
## GrassField cell builds on the sample world: identical arrays for the same
## cell (T-06-8), counts by density, and no plant in a hole, on a way or in
## water (T-06-9).

const CELL := Vector2i(5, 6)
const CFG := {
	"cell_m": 32,
	"seed": 3,
	"road_mask_below": 0.5,
	"water_depth_max_m": 0.2,
	"types": {"tuft": {"variants": 3, "scale": [0.8, 1.2]}, "bloom": {"variants": 2}},
	"layers":
	{
		"ground": {"density": 2.0, "types": {"tuft": 0.9, "bloom": 0.1}},
		"stone": {"density": 0.0, "types": {}},
	},
}
## Every biome id grows "ground"; no slope layers: the same weights everywhere.
const TERRAIN := {
	"layers": ["ground", "stone"],
	"biome_layer":
	{
		"0": "ground",
		"1": "ground",
		"2": "ground",
		"3": "ground",
		"4": "ground",
		"5": "ground",
		"6": "ground",
		"7": "ground",
		"8": "ground",
		"9": "ground",
	},
	"dirt_layer": "stone",
}

var _world: WorldData
var _fields: Array[GrassField] = []


func before_each() -> void:
	_world = WorldData.new()


func after_each() -> void:
	for f in _fields:
		f.free()
	_fields.clear()
	_world.free()


func _field(mult: float = 1.0, cfg: Dictionary = CFG) -> GrassField:
	var f := GrassField.new()
	_fields.append(f)
	if not check(_world.is_loaded or _world.load_dir(ContentDB.SAMPLE_ROOT + "/world")):
		return f
	check(f.configure(_world, cfg, TERRAIN, mult), ", ".join(f.errors))
	return f


static func _count(arrays: Array[PackedFloat32Array]) -> int:
	var n := 0
	for a in arrays:
		n += a.size() / GrassField.STRIDE
	return n


## Engine (x, z) of every instance of a build.
static func _points(f: GrassField, cell: Vector2i, arrays: Array[PackedFloat32Array]) -> Array:
	var o := f.cell_origin(cell)
	var out := []
	for a in arrays:
		for i in a.size() / GrassField.STRIDE:
			out.append(
				Vector2(o.x + a[i * GrassField.STRIDE + 3], o.z + a[i * GrassField.STRIDE + 11])
			)
	return out


func test_same_cell_same_arrays() -> void:
	var a := _field()
	var first := a.build_cell(CELL)
	check(_count(first) > 0, "plants in the cell")
	check(first == a.build_cell(CELL), "same field, same arrays")
	var b := _field()
	check(first == b.build_cell(CELL), "a new field builds the same arrays")
	check(first != a.build_cell(CELL + Vector2i(1, 0)), "the next cell differs")
	check_eq(first.size(), 5, "one array per draw (3 + 2 variants)")


func test_count_follows_density_and_preset() -> void:
	var f := _field()
	var n := _count(f.build_cell(CELL))
	# 2 per m² over 32 m x 32 m: the per-sub-cell rounding keeps it within a few percent.
	check(absf(n - 2048.0) < 2048.0 * 0.05, "about 2,048 plants, got %d" % n)
	var half := _count(_field(0.5).build_cell(CELL))
	check(absf(half - 1024.0) < 1024.0 * 0.05, "half with multiplier 0.5, got %d" % half)
	var arrays := f.build_cell(CELL)
	var tufts := 0
	for d in 3:
		tufts += arrays[d].size() / GrassField.STRIDE
	check(absf(float(tufts) / n - 0.9) < 0.03, "tuft share 0.9, got %.3f" % (float(tufts) / n))


func test_instance_transform_stands_on_the_ground() -> void:
	var f := _field()
	var arrays := f.build_cell(CELL)
	# MultiMesh buffer layout: three basis rows, each followed by an origin
	# component (the headless renderer does not keep buffers to read back).
	var a := arrays[0]
	var t := Transform3D(
		Vector3(a[0], a[4], a[8]),
		Vector3(a[1], a[5], a[9]),
		Vector3(a[2], a[6], a[10]),
		Vector3(a[3], a[7], a[11])
	)
	var o := f.cell_origin(CELL)
	var at := o + Vector3(t.origin.x, 0.0, t.origin.z)
	check_near(t.origin.y, _world.height_at(at.x, at.z), 1e-4, "on the ground")
	var off := 0
	for k in a.size() / GrassField.STRIDE:
		var p := o + Vector3(a[k * GrassField.STRIDE + 3], 0.0, a[k * GrassField.STRIDE + 11])
		off += int(absf(a[k * GrassField.STRIDE + 7] - _world.height_at(p.x, p.z)) > 1e-3)
	check_eq(off, 0, "every plant on the ground")
	check(
		t.origin.x >= 0.0 and t.origin.x < 32.0 and t.origin.z >= 0.0 and t.origin.z < 32.0,
		"in the cell"
	)
	var s := t.basis.get_scale()
	check(s.x >= 0.8 - 1e-4 and s.x <= 1.2 + 1e-4, "scale in range: %s" % str(s))
	check_near(t.basis.y.normalized().y, 1.0, 1e-5, "upright")
	check(a[12] >= 0.0 and a[12] < 1.0 and a[13] >= 0.0 and a[13] < 1.0, "fade key and phase")
	check_near(t.basis.x.dot(t.basis.z), 0.0, 1e-5, "a yaw turn, not a shear")


func test_instances_carry_the_slope_of_the_ground() -> void:
	var f := _field()
	var a := f.build_cell(CELL)[0]
	var o := f.cell_origin(CELL)
	var steepest := 0.0
	var off := 0
	for k in a.size() / GrassField.STRIDE:
		var at := k * GrassField.STRIDE
		var p := o + Vector3(a[at + 3], 0.0, a[at + 11])
		var slope := Vector2(a[at + 14], a[at + 15])
		steepest = maxf(steepest, slope.length())
		var step := 0.01
		var rise := Vector2(
			_world.height_at(p.x + step, p.z) - a[at + 7],
			_world.height_at(p.x, p.z + step) - a[at + 7]
		)
		# A step may cross into the next triangle; count, do not fail on one.
		off += int((rise / step - slope).length() > 0.05)
	check(steepest > 0.01, "the sample ground is not flat here")
	check(off < a.size() / GrassField.STRIDE / 20, "slope as the heightmap has it (%d off)" % off)


func test_nothing_in_holes_on_ways_or_in_water() -> void:
	var f := _field()
	var o := f.cell_origin(CELL)
	var plain := _points(f, CELL, f.build_cell(CELL))
	var on_way := func(p: Vector2) -> bool: return p.x - o.x >= 4.0 and p.x - o.x < 8.0
	check(not plain.filter(on_way).is_empty(), "control: plants where the way will be")
	# The way: mask column 1 of the cell (4..8 m) at 0.6, column 2 (8..12 m) at 0.4.
	var side := _world.mask_side
	f.mask_side = side
	f.mask = PackedByteArray()
	f.mask.resize(side * side * 4)
	var i0 := floori(_world.world_to_grid(o).x / 4.0)
	for j in side:
		f.mask[(j * side + i0 + 1) * 4] = 153
		f.mask[(j * side + i0 + 2) * 4] = 102
	var before := _points(f, CELL, f.build_cell(CELL))
	check_eq(before.filter(on_way).size(), 0, "none where the way reaches 0.5")
	var edge := before.filter(
		func(p: Vector2) -> bool: return p.x - o.x >= 8.0 and p.x - o.x < 12.0
	)
	check(not edge.is_empty(), "some at the way's edge (0.4)")
	var hole := Vector3(o.x + 20.0, o.z + 16.0, 5.0)
	var in_hole := func(p: Vector2) -> bool: return p.distance_to(Vector2(hole.x, hole.y)) <= 5.0
	var deep := func(p: Vector2) -> bool: return p.y - o.z > 26.0
	check(not before.filter(in_hole).is_empty(), "control: plants where the hole will be")
	check(not before.filter(deep).is_empty(), "control: plants where the water will be")
	f.holes = PackedVector3Array([hole])
	# The water: 1 m deep beyond 26 m into the cell, 0.1 m from 22 m.
	f.depth_of = func(p: Vector3) -> float:
		return 1.0 if p.z - o.z > 26.0 else (0.1 if p.z - o.z > 22.0 else 0.0)
	var after := _points(f, CELL, f.build_cell(CELL))
	check_eq(after.filter(in_hole).size(), 0, "none in the hole")
	check_eq(after.filter(deep).size(), 0, "none in water deeper than 0.2 m")
	check(
		not after.filter(func(p: Vector2) -> bool: return p.y - o.z > 22.0).is_empty(),
		"some in shallow water"
	)
	var was := {}
	for p: Vector2 in before:
		was[p] = true
	var moved := after.filter(func(p: Vector2) -> bool: return not was.has(p))
	check_eq(moved.size(), 0, "holes and water only remove plants")
	check(after.size() < before.size(), "fewer plants")


func test_patches_swing_around_the_same_mean() -> void:
	var cfg := CFG.duplicate(true)
	cfg["patches"] = {"size_m": 20.0, "least": 0.3}
	var f := _field(1.0, cfg)
	var sum := 0.0
	var low := 2.0
	var high := 0.0
	for i in 4000:
		var k := f.lushness(float(i % 100) * 13.0, floorf(i / 100.0) * 13.0)
		sum += k
		low = minf(low, k)
		high = maxf(high, k)
	check_near(sum / 4000.0, 1.0, 0.08, "mean")
	check(low >= 0.3 - 1e-5 and low < 0.5, "bare stretches: %.2f" % low)
	check(high <= 1.7 + 1e-5 and high > 1.5, "lush stretches: %.2f" % high)
	check_eq(_field().lushness(5.0, 5.0), 1.0, "even without patches")


func test_a_type_may_stand_in_deeper_water() -> void:
	var cfg := CFG.duplicate(true)
	cfg.types["tuft"]["water_depth_max_m"] = 0.6
	var f := _field(1.0, cfg)
	f.depth_of = func(_p: Vector3) -> float: return 0.4
	var arrays := f.build_cell(CELL)
	check(arrays[0].size() > 0, "the reed kind stands in 0.4 m")
	check_eq(arrays[3].size(), 0, "the others do not")


## Rise of the ground per metre under every instance of draw `d`.
func _rises(f: GrassField, arrays: Array[PackedFloat32Array], d: int) -> Array:
	var only: Array[PackedFloat32Array] = [arrays[d]]
	return _points(f, CELL, only).map(
		func(p: Vector2) -> float:
			var x := _world.height_at(p.x + 0.01, p.y) - _world.height_at(p.x - 0.01, p.y)
			var z := _world.height_at(p.x, p.y + 0.01) - _world.height_at(p.x, p.y - 0.01)
			return Vector2(x, z).length() / 0.02
	)


func test_a_type_may_keep_off_steep_ground() -> void:
	var f := _field()
	var all := f.build_cell(CELL)
	var rises := _rises(f, all, 0)
	rises.sort()
	var limit := float(rises[rises.size() / 2])
	check(float(rises[-1]) > limit * 1.05, "the cell has steeper and flatter ground")
	var cfg := CFG.duplicate(true)
	cfg.types.tuft.slope_max_deg = rad_to_deg(atan(limit))
	var g := _field(1.0, cfg)
	var kept := g.build_cell(CELL)
	var steepest := float(_rises(g, kept, 0).max())
	check(steepest < limit * 1.03, "none on steeper ground: %.3f of %.3f" % [steepest, limit])
	var share := float(kept[0].size()) / all[0].size()
	check(share > 0.35 and share < 0.65, "the flatter half is still there: %.2f" % share)
	check_eq([kept[3], kept[4]], [all[3], all[4]], "the other type is not touched")
	g.depth_of = func(_at: Vector3) -> float: return 0.1
	check_eq(g.build_cell(CELL)[0].size(), all[0].size(), "all of them where water stands")
	g.depth_of = func(_at: Vector3) -> float: return 0.0
	check_eq(g.build_cell(CELL)[0].size(), kept[0].size(), "no water: as before")


func test_a_type_may_grow_in_beds() -> void:
	var cfg := CFG.duplicate(true)
	var name: String = (cfg.types as Dictionary).keys()[0]
	var counts: Array[int] = []
	for share: float in [1.0, 0.4, 0.0]:
		cfg.types[name]["beds"] = {"size_m": 30.0, "share": share}
		var field := _field(1.0, cfg)
		var n := 0
		for x in 6:
			for z in 6:
				for i in field.draws.size():
					if field.draws[i][0] == name:
						n += field.build_cell(Vector2i(x, z))[i].size()
		counts.append(n)
	check(counts[0] > 0 and counts[2] == 0, "everywhere and nowhere: %s" % [counts])
	check(counts[1] > 0 and counts[1] < counts[0] * 0.8, "in places: %s" % [counts])


func test_unknown_layer_or_type_is_an_error() -> void:
	var cfg := CFG.duplicate(true)
	cfg.layers["lava"] = {"density": 1.0, "types": {"tuft": 1.0}}
	cfg.layers.ground.types["weed"] = 1.0
	var f := GrassField.new()
	_fields.append(f)
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"))
	check(not f.configure(_world, cfg, TERRAIN, 1.0), "rejected")
	check_eq(f.errors.size(), 2, str(f.errors))


func test_missing_models_are_reported_by_name() -> void:
	var cfg := CFG.duplicate(true)
	cfg.types["mat"] = {"variants": 1}
	cfg.layers.ground.types["mat"] = 0.1
	var f := _field(1.0, cfg)
	var meshes := f.load_meshes("res://no_such_content", "lo", "lo")
	check_eq(meshes.size(), f.draws.size(), "one entry per draw")
	check_eq(meshes.count(null), meshes.size(), "all missing")
	var text := "\n".join(f.errors)
	for stem: String in ["tuft_1", "tuft_2", "tuft_3", "bloom_1", "bloom_2", "mat"]:
		check(text.contains("ground_cover_%s_lo.glb: missing" % stem), stem)
	check(text.contains("lo/ground_cover_ca.png: missing"), "the atlas")
	check_eq(f.errors.size(), 7, text)


func test_a_type_of_real_blades_needs_no_model() -> void:
	var blades := {
		"count": 9,
		"height_m": [0.1, 0.3],
		"width_m": 0.01,
		"spread_m": 0.2,
		"bend": 0.5,
		"colour": "#4F6B2C",
		"dry_colour": "#8A7B45"
	}
	var cfg := CFG.duplicate(true)
	cfg.types = {"turf": {"variants": 2, "blades": blades}}
	cfg.layers.ground.types = {"turf": 1.0}
	var f := _field(1.0, cfg)
	var meshes := f.load_meshes("res://no_such_content", "lo", "lo")
	check_eq(f.errors, PackedStringArray(), "no file is missed")
	check_eq(meshes.size(), 2, "two variants")
	for mesh in meshes:
		var a: Array = mesh.surface_get_arrays(0)
		var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var tips: PackedColorArray = a[Mesh.ARRAY_COLOR]
		var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		check_eq(index.size(), 9 * 3 * 3, "three triangles a blade in the low detail")
		var top := 0.0
		for i in at.size():
			top = maxf(top, at[i].y)
			check(tips[i].r > 0.0 or is_zero_approx(at[i].y), "roots stand on the ground")
		check(top > 0.1 and top <= 0.3 + 1e-4, "as high as asked: %.2f" % top)
	var first: PackedVector3Array = meshes[0].surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	check(
		first != (meshes[1].surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array),
		"the variants differ"
	)


func test_plants_take_the_ground_colour_only_when_asked() -> void:
	var cfg := CFG.duplicate(true)
	cfg.types = {
		"turf":
		{
			"variants": 1,
			"blades":
			{
				"count": 3,
				"height_m": [0.1, 0.3],
				"width_m": 0.01,
				"spread_m": 0.2,
				"bend": 0.5,
				"colour": "#4F6B2C",
				"dry_colour": "#8A7B45"
			}
		}
	}
	cfg.layers.ground.types = {"turf": 1.0}
	for asked: bool in [false, true]:
		cfg.shader = {"fade_band": 0.3}
		if asked:
			cfg.shader.ground_share = [0.7, 0.1, 0.5]
		var f := _field(1.0, cfg)
		f.ground_texture = PlaceholderTexture2D.new()
		var mat: ShaderMaterial = f.load_meshes("res://none", "lo", "lo")[0].surface_get_material(0)
		var map: Variant = mat.get_shader_parameter("ground_map")
		if asked:
			check_eq(map, Vector2(_world.grid_offset_m, _world.size_m), "map offset and size")
			check_eq(mat.get_shader_parameter("ground_share"), Vector3(0.7, 0.1, 0.5))
		else:
			check(map == null, "no ground colour without its shares")


func test_draws_ordered_by_fade_bucket() -> void:
	var ends: Array = []
	var arrays := _field().build_cell(CELL, ends)
	check_eq(ends.size(), arrays.size(), "bucket ends per draw")
	var wrong := 0
	var miscounted := 0
	for d in arrays.size():
		var a := arrays[d]
		var e: PackedInt32Array = ends[d]
		var last := -1
		for k in a.size() / GrassField.STRIDE:
			var b := int(a[k * GrassField.STRIDE + 12] * GrassField.FADE_BUCKETS)
			wrong += int(b < last)
			last = b
			# Plant k lies in bucket b: below the end of b, at or past the end of b - 1.
			miscounted += int(k >= e[b] or (b > 0 and k < e[b - 1]))
		check_eq(e[GrassField.FADE_BUCKETS - 1], a.size() / GrassField.STRIDE, "ends hold all")
	check_eq(wrong, 0, "fade buckets ascending in every draw")
	check_eq(miscounted, 0, "every plant inside its bucket's range")


func test_fade_cut_keeps_every_plant_the_fade_shows() -> void:
	var cfg := CFG.duplicate(true)
	cfg["shader"] = {"fade_band": 0.3}
	var f := _field(1.0, cfg)
	f.radius_m = 40.0
	var all_ends: Array = []
	var a := f.build_cell(CELL, all_ends)[0]
	var ends: PackedInt32Array = all_ends[0]
	var n := a.size() / GrassField.STRIDE
	check_eq(f.fade_cut(ends, 10.0), -1, "inside the full radius: all")
	check_eq(f.fade_cut(ends, 41.0), ends[0], "beyond the radius: the lowest bucket only")
	for near: float in [29.0, 32.0, 35.0, 38.0]:
		var keep := clampf((40.0 - near) / (0.3 * 40.0), 0.0, 1.0)
		var cut := f.fade_cut(ends, near)
		var shown := 0
		var beyond := 0
		for k in n:
			if a[k * GrassField.STRIDE + 12] < keep:
				shown += 1
				beyond += int(cut >= 0 and k >= cut)
		check_eq(beyond, 0, "at %.0f m every shown plant is within the cut" % near)
		check(cut >= 0 and cut < n, "at %.0f m the cut drops plants (%d of %d)" % [near, cut, n])
	check_eq(_field().fade_cut(ends, 38.0), -1, "no fade_band in the tuning: no cut")


func test_a_small_field_has_small_cells() -> void:
	check_eq(GrassField.cell_for(16.0, 22.0), 16.0, "a wide field keeps them")
	check_eq(GrassField.cell_for(16.0, 7.0), 8.0, "half")
	check_eq(GrassField.cell_for(16.0, 5.0), 4.0, "a quarter")
	check_eq(GrassField.cell_for(16.0, 1.0), 4.0, "not less than a sub-cell")


func test_nothing_grows_on_a_bare_biome() -> void:
	if not check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world")):
		return
	var all := []
	for id in 10:
		all.append(float(id))
	var at := Vector3(100, 0, 100)
	for bare: Array in [[], all]:
		var f := GrassField.new()
		_fields.append(f)
		var ground := TERRAIN.duplicate()
		ground["bare_biomes"] = bare
		check(f.configure(_world, CFG, ground, 1.0), ", ".join(f.errors))
		check_eq(f.main_layer(at), &"ground" if bare.is_empty() else &"", "%s bare" % [bare.size()])
