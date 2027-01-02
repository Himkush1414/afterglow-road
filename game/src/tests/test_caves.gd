extends TestCase
## Caves: where their air is, how far the day reaches, open ground, land
## nobody climbs, and the few real lamps.

const DOC := {
	"caves":
	[
		{
			"id": "one",
			"rooms": [[40, 10, 40, 5], [48, 10, 40, 5], [140, 10, 40, 6]],
			"mouths": [[36, 10, 40]],
			"holes": [[30, 30, 44, 50]],
			"lights":
			[
				{"at": [48, 10, 40], "colour": "#40C0FF", "energy": 2.0, "range_m": 12.0},
				{"at": [140, 10, 40], "colour": "#FF40C0", "energy": 2.0, "range_m": 12.0}
			]
		}
	],
	"steeps": [[100, 100, 200, 200, 50]]
}

var _world: WorldData
var _caves: Caves


func before_each() -> void:
	_world = WorldData.new()
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))
	_caves = Caves.new()
	tree.root.add_child(_caves)
	_caves.setup(DOC, _world)


func after_each() -> void:
	_caves.free()
	_world.free()


func _at(x: float, y: float, z: float) -> Vector3:
	return _world.map_to_world(Vector3(x, 0, z)) * Vector3(1, 0, 1) + Vector3.UP * y


func test_its_air_is_held_by_the_balls() -> void:
	check(_caves.holds(_at(40, 10, 40)), "in the middle of one")
	check(_caves.holds(_at(52, 10, 40)), "and of the next")
	check(not _caves.holds(_at(40, 16, 40)), "not in the rock above")
	check(not _caves.holds(_at(70, 10, 40)), "nor far from all")


func test_the_day_ends_far_from_the_mouth() -> void:
	check_eq(_caves.deep(_at(38, 10, 40)), 0.0, "day at the mouth")
	check_near(_caves.deep(_at(140, 10, 40)), 1.0, 1e-6, "none deep inside")
	check_eq(_caves.deep(_at(70, 10, 40)), 0.0, "outside it is day")


func test_the_ground_is_open_only_at_the_holes() -> void:
	check(_caves.is_open(40, 40), "at the hole")
	check(not _caves.is_open(50, 40), "not beside it")


func test_high_land_in_a_steep_stretch_gives_no_hold() -> void:
	check(_caves.is_steep(_at(150, 60, 150)), "above the line")
	check(not _caves.is_steep(_at(150, 40, 150)), "below it one climbs as ever")
	check(not _caves.is_steep(_at(250, 60, 150)), "and beside it")


func test_lamps_go_to_the_lights_that_reach_the_eye() -> void:
	_caves.light_up(_at(46, 10, 40))
	var lit := 0
	for lamp: Node in _caves.get_children():
		if float(lamp.get_meta(&"want", 0.0)) > 0.0:
			lit += 1
			check(
				(lamp as Node3D).global_position.distance_to(_at(48, 10, 40)) < 0.1, "the near one"
			)
	check_eq(lit, 1, "the other is too far away")


func test_nothing_lifts_a_body_out_of_a_cave() -> void:
	var col := TerrainCollision.new()
	tree.root.add_child(col)
	col.caves = _caves
	col.setup(_world)
	var body := Node3D.new()
	tree.root.add_child(body)
	var ground := _world.height_at(_at(40, 0, 40).x, _at(40, 0, 40).z)
	body.global_position = _at(40, 10, 40)
	check(not col.lift_if_below(body), "in the cave it may be under the land")
	if ground > -20.0:
		body.global_position = _at(70, ground - 15.0, 40)
		check(col.lift_if_below(body), "elsewhere it may not")
	body.free()
	col.free()


func test_who_comes_through_a_wall_is_put_back_into_the_cave() -> void:
	check_eq(_caves.home(_at(40, 10, 40)), _at(40, 10, 40), "in the air")
	check_eq(_caves.home(_at(40, 16, 40)), _at(40, 16, 40), "in a fold of the rock")
	var back := _caves.home(_at(40, 2, 40))
	check(_caves.holds(back), "from under the floor into the air again")
	check(not _caves.home(_at(80, 10, 40)).is_finite(), "no cave near")
	var ground := _world.height_at(_at(40, 0, 40).x, _at(40, 0, 40).z)
	var col := TerrainCollision.new()
	tree.root.add_child(col)
	col.caves = _caves
	col.setup(_world)
	var body := Node3D.new()
	tree.root.add_child(body)
	check(ground > 4.0, "the cave is under the land")
	body.global_position = _at(40, 2, 40)
	check(col.lift_if_below(body), "moved")
	check(_caves.holds(body.global_position), "not onto the land above")
	body.free()
	col.free()
