extends TestCase
## GrassField "bunch": plants stand together, inside their cell, and as many
## as without.

const CFG := {
	"cell_m": 32,
	"seed": 3,
	"road_mask_below": 1.1,
	"water_depth_max_m": 9.0,
	"types": {"tuft": {"variants": 1, "scale": [0.5, 1.5]}},
	"layers": {"ground": {"density": 1.0, "types": {"tuft": 1.0}}},
}
const BUNCH := {"plants": 6, "radius_m": 0.3, "loose": 0.0}
const CELL := Vector2i(5, 6)


func _plants(cfg: Dictionary) -> PackedFloat32Array:
	var world := WorldData.new()
	var out := PackedFloat32Array()
	if check(world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), "world"):
		var biomes := {}
		for i in 12:
			biomes[str(i)] = "ground"
		var f := GrassField.new()
		if check(f.configure(world, cfg, {"layers": ["ground"], "biome_layer": biomes}, 1.0)):
			out = f.build_cell(CELL)[0]
		f.free()
	world.free()
	return out


## Median distance from a plant to its nearest neighbour.
func _nearest(plants: PackedFloat32Array) -> float:
	var at := PackedVector2Array()
	for i in plants.size() / GrassField.STRIDE:
		at.append(Vector2(plants[i * GrassField.STRIDE + 3], plants[i * GrassField.STRIDE + 11]))
	var out := []
	for i in mini(at.size(), 200):
		var best := INF
		for j in at.size():
			if j != i:
				best = minf(best, at[i].distance_to(at[j]))
		out.append(best)
	out.sort()
	return out[out.size() / 2] if not out.is_empty() else 0.0


func test_plants_stand_in_bunches() -> void:
	var even := _plants(CFG)
	var cfg := CFG.duplicate()
	cfg["bunch"] = BUNCH
	var bunched := _plants(cfg)
	check(even.size() > 500 * GrassField.STRIDE, "%d plants" % (even.size() / GrassField.STRIDE))
	check_eq(bunched.size(), even.size(), "as many plants")
	var near := _nearest(bunched)
	check(near < _nearest(even) * 0.5, "%.2f m apart, %.2f m without" % [near, _nearest(even)])
	for i in bunched.size() / GrassField.STRIDE:
		var x := bunched[i * GrassField.STRIDE + 3]
		var z := bunched[i * GrassField.STRIDE + 11]
		if x < 0.0 or z < 0.0 or x > 32.0 or z > 32.0:
			check(false, "plant %d outside its cell: %.2f %.2f" % [i, x, z])
			return
