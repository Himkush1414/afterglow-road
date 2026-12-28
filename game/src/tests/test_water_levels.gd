extends TestCase
## The map of water levels the ground shader reads (WaterLevels).

const SIDE := 64


func _code(level: float) -> int:
	return roundi(level * 100.0)


func _at(img: Image, x: float, z: float) -> int:
	var i := floori(z / WaterLevels.CELL_M) * SIDE + floori(x / WaterLevels.CELL_M)
	return img.get_data().decode_u16(i * 2)


func test_a_lake_and_the_ground_round_it_take_its_level() -> void:
	var lakes: Array[Dictionary] = [
		{
			"level": 5.0,
			"polygon":
			PackedVector2Array(
				[Vector2(80, 80), Vector2(160, 80), Vector2(160, 160), Vector2(80, 160)]
			)
		}
	]
	var none: Array[Dictionary] = []
	var img := WaterLevels.bake(SIDE, lakes, none, 0.0, _code)
	check_eq(_at(img, 120, 120), 500, "in the lake")
	check_eq(_at(img, 78, 120), 500, "beside it")
	var out := _at(img, 70, 120)
	check(out > 200 and out < 480, "sinking away from it: %d" % out)
	check_eq(_at(img, 50, 120), 0, "far from it")


func test_a_river_falls_along_its_line() -> void:
	var none: Array[Dictionary] = []
	var rivers: Array[Dictionary] = [
		{
			"centre": PackedVector2Array([Vector2(22, 122), Vector2(122, 122), Vector2(222, 122)]),
			"level": PackedFloat32Array([4.0, 3.0, 1.0]),
			"width": PackedFloat32Array([8, 8, 8])
		}
	]
	var img := WaterLevels.bake(SIDE, none, rivers, 2.0, _code)
	check_eq(_at(img, 122, 122), 300, "at a point")
	check_eq(_at(img, 74, 122), 348, "between two points")
	check_eq(_at(img, 174, 130), 196, "beside the water")
	var out := _at(img, 122, 138)
	check(out > 0 and out < 200, "sinking away from it: %d" % out)
	check_eq(_at(img, 122, 160), 0, "far from it")
	check_eq(_at(img, 122, 60), 0, "and on the other side")


func test_the_world_is_mapped_in_a_moment() -> void:
	var world := WorldData.new()
	var water := Water.new()
	if check(world.load_dir(WorldData.default_dir())) and check(water.setup(world)):
		var img := water.levels_image()
		check_eq(img.get_width(), int(world.size_m / WaterLevels.CELL_M))
		var low := world.height_of_code(0)
		var step := world.height_of_code(1) - low
		for lake in water.lakes():
			var p: Vector2 = lake.polygon[0]
			p -= Vector2(world.corner_m, world.corner_m)
			var i := int(p.y / 4.0) * img.get_width() + int(p.x / 4.0)
			var level := low + step * img.get_data().decode_u16(i * 2)
			check_near(level, lake.level, step, "%s at its edge" % lake.id)
	water.free()
	world.free()
