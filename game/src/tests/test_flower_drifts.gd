extends TestCase
## Which flower grows where in a big field, for the plants and the ground.

const CFG := {
	"drifts": {"biomes": [3], "size_m": 400.0, "mix": 0.1, "ground_share": 0.5},
	"types":
	{"red": {"blades": {"head_colour": "#FF0000"}}, "blue": {"blades": {"head_colour": "#0000FF"}}},
	"layers": {"meadow": {"density": 1.0, "types": {"red": 3.0, "blue": 1.0}}}
}


func test_without_drifts_nothing_is_made() -> void:
	check(FlowerDrifts.create({}) == null)
	check_eq(FlowerDrifts.shader_params({}).drift_biome, -1)


func test_values_are_spread_evenly_and_change_slowly() -> void:
	var d := FlowerDrifts.create(CFG.drifts)
	var tenths := PackedInt32Array()
	tenths.resize(10)
	var jumps := 0
	for i in 60:
		for j in 60:
			var v := d.at(i * 37.0, j * 41.0)
			tenths[mini(int(v * 10.0), 9)] += 1
			var step := absf(v - d.at(i * 37.0 + 1.0, j * 41.0))
			jumps += int(minf(step, 1.0 - step) > 0.15)
	for n in tenths:
		check(n > 180 and n < 560, "%d of 3600 in one tenth" % n)
	check(jumps < 36, "%d of 3600 places change within a metre" % jumps)


func test_plain_meadow_lies_between_the_flowers() -> void:
	var d := FlowerDrifts.create(CFG.drifts)
	check_eq(d.grown(12.0, 34.0), 1.0, "everywhere unless it is set")
	var cfg: Dictionary = (CFG.drifts as Dictionary).duplicate()
	cfg.open_share = 0.5
	d = FlowerDrifts.create(cfg)
	var sum := 0.0
	var plain := 0
	for i in 3600:
		var g := d.grown((i % 60) * 37.0, (i / 60) * 41.0)
		sum += g
		plain += int(g == 0.0)
	check(sum / 3600.0 > 0.35 and sum / 3600.0 < 0.65, "about half: %.2f" % (sum / 3600.0))
	check(plain > 900, "with places without any (%d)" % plain)
	var shown := FlowerDrifts.shader_sets(
		[{}, {"drifts": cfg, "types": CFG.types, "layers": CFG.layers}]
	)
	check_eq(shown.drift_open, Vector2(0.0, 0.5), "the ground knows it too")


func test_the_noise_repeats_without_a_seam() -> void:
	var d := FlowerDrifts.create(CFG.drifts)
	for z: float in [3.0, 170.0]:
		check_near(d._sample(0.9999, z / 400.0, 0), d._sample(0.0001, z / 400.0, 0), 0.01)
		check_near(d._sample(0.3, z / 400.0, 1), d._sample(1.3, z / 400.0, 1), 0.0001)


func test_the_ground_gets_the_kinds_with_their_shares() -> void:
	var p := FlowerDrifts.shader_params(CFG)
	check_eq([p.drift_biome, p.drift_count], [3, 2])
	check_eq(p.drift_kinds[0], Vector4(1, 0, 0, 0.75))
	check_eq(p.drift_kinds[1], Vector4(0, 0, 1, 1.0))
	check_eq((p.drift_kinds as PackedVector4Array).size(), FlowerDrifts.MAX_KINDS)


func test_two_fields_lie_side_by_side_for_the_shader() -> void:
	var p := FlowerDrifts.shader_sets([{}, CFG])
	check_eq(p.drift_biome, Vector2i(-1, 3), "the first is not there")
	check_eq(p.drift_count, Vector2i(0, 2))
	var kinds: PackedVector4Array = p.drift_kinds
	check_eq(kinds.size(), FlowerDrifts.MAX_KINDS * FlowerDrifts.SETS)
	check_eq(kinds[FlowerDrifts.MAX_KINDS], Vector4(1, 0, 0, 0.75))
	check_near((p.drift_far as Vector2).y, 0.3, 1e-6, "as before unless it is set")


func test_a_bed_lies_where_the_map_says_and_fades_at_its_edge() -> void:
	var bed := {"at": [100.0, 200.0], "r_m": 50.0, "from": 0.2, "to": 0.6, "more": 2.0}
	var cfg := {"biomes": [1], "size_m": 400.0, "mix": 0.1, "ground_share": 0.5, "beds": [bed]}
	var d := FlowerDrifts.create(cfg, -1000.0)
	var mid: Array = d.bed_at(1100.0, 1200.0)
	if check_eq(mid.size(), 2, "positions are counted from the corner"):
		check_near(mid[0], 1.0, 0.001, "all of it in the middle")
		check_eq(mid[1].more, 2.0)
	check(d.bed_at(1100.0, 1246.0)[0] < 0.5, "less at the edge")
	check(d.bed_at(1100.0, 1251.0).is_empty(), "none outside")
	check(d.bed_at(100.0, 200.0).is_empty(), "not where the corner is left out")
	check_eq(cfg.beds[0].at, [100.0, 200.0], "the data stays as it is")
	var sets: Array[Dictionary] = [{}, {"drifts": cfg, "types": {}, "layers": {}}]
	var p := FlowerDrifts.shader_sets(sets, -1000.0)
	check_eq(p.drift_beds[0], Vector4(1100.0, 1200.0, 50.0, 1.0), "the ground has it at the place")
	check_eq(p.drift_bed_kinds[0], Vector2(0.2, 0.6))
	check_eq(p.drift_beds.size(), FlowerDrifts.BEDS, "room for all")


func test_a_field_grows_in_its_biome_only_and_one_kind_to_a_patch() -> void:
	var world := WorldData.new()
	check(world.load_dir(ContentDB.SAMPLE_ROOT + "/world"))
	var cell := Vector2i(5, 6)
	var f := GrassField.new()
	var here := world.biome_at(_centre(world, cell).x, _centre(world, cell).z)
	var cfg := {
		"cell_m": 32,
		"road_mask_below": 0.5,
		"water_depth_max_m": 0.2,
		"types": {"a": {"variants": 1}, "b": {"variants": 1}, "c": {"variants": 1}},
		"layers": {"ground": {"density": 2.0, "types": {"a": 1.0, "b": 1.0, "c": 1.0}}},
		# patches so wide that a cell lies in one or two of them
		"drifts": {"biomes": [here], "size_m": 40000.0, "mix": 0.0, "ground_share": 0.5}
	}
	var terrain := {"layers": ["ground"], "biome_layer": {}}
	for id in 12:
		terrain.biome_layer[str(id)] = "ground"
	check(f.configure(world, cfg, terrain, 1.0), ", ".join(f.errors))
	var kinds := 0
	var plants := 0
	for a in f.build_cell(cell):
		kinds += int(not a.is_empty())
		plants += a.size() / GrassField.STRIDE
	check(plants > 100, "%d plants" % plants)
	check(kinds in [1, 2], "%d kinds" % kinds)
	cfg.drifts.biomes = [31]
	check(f.configure(world, cfg, terrain, 1.0))
	plants = 0
	for a in f.build_cell(cell):
		plants += a.size()
	check_eq(plants, 0, "another biome")
	f.free()
	world.free()


static func _centre(world: WorldData, cell: Vector2i) -> Vector3:
	return world.map_to_world(Vector3(cell.x + 0.5, 0.0, cell.y + 0.5) * 32.0)
