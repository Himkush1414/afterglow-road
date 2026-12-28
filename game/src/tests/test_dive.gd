extends TestCase
## The view from under water (Dive).

const SAMPLE := "/world"

var _world: WorldData
var _water: Water


func before_each() -> void:
	_world = WorldData.new()
	_water = Water.new()
	tree.root.add_child(_water)


func after_each() -> void:
	_water.free()
	_world.free()


func test_the_sheet_shows_only_under_the_surface() -> void:
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + SAMPLE), "sample world")
	check(_water.setup(_world), "its water")
	var dive := Dive.new(_water)
	_water.add_child(dive)
	var wet := Vector3.INF
	for r: Dictionary in _water.rivers():
		for p: Vector2 in r.centre:
			var at := _world.map_to_world(Vector3(p.x, 0.0, p.y))
			if _water.depth_at(at) > 0.1:
				wet = at
	if not check(wet.is_finite(), "a place in the water"):
		return
	var level := _water.surface_y(wet)
	dive.look_from(Vector3(wet.x, level + 0.5, wet.z))
	check(not dive.visible, "over the water")
	dive.look_from(Vector3(wet.x, level - 0.08, wet.z))
	check(dive.visible, "under it")
	dive.look_from(Vector3(wet.x, level + 60.0, wet.z))
	check(not dive.visible, "out of it again")
