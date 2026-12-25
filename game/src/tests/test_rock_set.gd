extends TestCase
## Large rocks of a region: drawn per model and cell, solid from a size on,
## standing at the depth their row gives.

const ROWS := {
	"crag_1":
	[
		[5, 100.0, 20.0, 100.0, 90, 3.0, 0.5, 0.4],
		[6, 110.0, 21.0, 104.0, 0, 0.2, 0.05, 0.4],
		[7, 300.0, 22.0, 104.0, 0, 1.0, 0.1, 0.4, 19.0],
	]
}

var _world: WorldData
var _region: Node3D


func before_each() -> void:
	_world = WorldData.new()
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))
	_region = Node3D.new()
	tree.root.add_child(_region)
	RockSet.build(_region, _world, RockKit.shared(), ROWS)


func after_each() -> void:
	_region.free()
	_world.free()


func _draws() -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	for n in _region.get_children():
		if n is MultiMeshInstance3D:
			out.append(n)
	return out


func test_only_rocks_a_person_cannot_step_over_are_solid() -> void:
	var body := _region.get_node("Rocks") as StaticBody3D
	check_eq(body.get_child_count(), 2, "the 0.4 m one stops nobody")
	check_eq(body.collision_layer, Region.CLIFF_LAYERS, "ground and wind blocker")


func test_drawn_by_cell_and_size() -> void:
	var count := 0
	for d in _draws():
		count += d.multimesh.instance_count
		check(d.visibility_range_end <= RockSet.SEEN_M.y + Region.CELL_M, "ends somewhere")
	check_eq(count, 3, "every rock is drawn once")
	check_eq(_draws().size(), 3, "large and small apart, and one per cell")
	check(RockSet.seen_m(6.0) > RockSet.seen_m(0.8), "large ones are seen from farther away")


func test_a_rock_stands_at_its_depth() -> void:
	var xf := RockSet.transform_of(_world, ROWS.crag_1[0])
	check(xf.origin.is_equal_approx(_world.map_to_world(Vector3(100.0, 19.5, 100.0))), "sunk")
	check(xf.basis.get_scale().is_equal_approx(Vector3.ONE * 3.0), "its size")


func test_the_shader_knows_ground_and_water() -> void:
	var dry := RockSet.custom_of(ROWS.crag_1[0])
	check_near(dry.a, 0.5, 1e-5, "ground above its foot")
	check_eq(dry.b, RockSet.NO_WATER_M, "no water near")
	check_near(RockSet.custom_of(ROWS.crag_1[2]).b, 19.0 - 21.9, 1e-4, "lake level above its foot")
	check(dry.g >= 0.0 and dry.g <= 1.0, "a tone")


func test_a_body_lands_on_top_of_a_rock() -> void:
	await tree.physics_frame
	await tree.physics_frame
	var at := RockSet.transform_of(_world, ROWS.crag_1[0]).origin
	var hit := _region.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(at + Vector3.UP * 20.0, at + Vector3.DOWN, 1 << 1)
	)
	check(not hit.is_empty() and hit.position.y > at.y + 1.0, "solid where it stands")


func test_a_wall_keeps_plants_off_along_its_length() -> void:
	var rows := {"ruin_wall_9": [["r1", 700.0, 20.0, 700.0, 90.0, 3.5, 0.0, 0.4]]}
	var rings := RockSet.circles(_world, rows)
	check(rings.size() > 3, "a row of circles")
	var at := _world.map_to_world(Vector3(700.0, 0.0, 700.0))
	for c in rings:
		check(c.z < 1.0, "narrow")
		check_near(c.x, at.x, 0.01, "turned a quarter, it runs along z")
	check(absf(rings[0].y - at.z) > 2.0, "reaching to its end")


func test_ruins_are_drawn_with_their_own_material() -> void:
	var kit := RockKit.shared()
	var own := kit.object_material("ruin_wall_1")
	check(own != kit.object_material("crag_1"), "own material")
	check_eq(kit.object_material("crag_1"), kit.crag_material(), "rocks as before")
	kit.set_wetness(0.5)
	check_near(own.get_shader_parameter("wetness"), 0.5, 1e-5, "wet")
	kit.set_wetness(0.0)
