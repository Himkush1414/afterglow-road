extends TestCase
## Water lilies: the same every time, in the shallows of a lake only, made
## near the eye and freed behind it.

var _world: WorldData
var _water: Water
var _field: LilyField


func before_each() -> void:
	_world = WorldData.new()
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))
	_water = Water.new()
	check(_water.setup(_world), ", ".join(_water.errors))
	_field = LilyField.new()
	_field.setup(_world, _water)
	tree.root.add_child(_field)
	_field.set_process(false)


func after_each() -> void:
	_field.free()
	_water.free()
	_world.free()


func _all_places() -> Array:
	var out := []
	for z in 16:
		for x in 16:
			out.append_array(_field.places(Vector2i(x, z)))
	return out


func test_they_grow_in_the_shallows_only() -> void:
	var all := _all_places()
	check(all.size() > 10, "%d groups on the sample map" % all.size())
	check_eq(all, _all_places(), "always the same")
	for p: Array in all:
		var at := (p[0] as Transform3D).origin
		var depth := at.y - LilyField.LIFT_M - _world.height_at(at.x, at.z)
		check(depth >= LilyField.DEPTH_M.x and depth <= LilyField.DEPTH_M.y, "%.2f m deep" % depth)
		check_eq(_water.kind_at(at), Water.LAKE, "on a lake")


func test_cells_come_and_go() -> void:
	var lake: Dictionary = _water.lakes()[0]
	var at := _world.map_to_world(Vector3(lake.polygon[0].x, lake.level, lake.polygon[0].y))
	for i in 200:
		_field.update(at)
	check(_field.get_child_count() > 0, "cells round the shore")
	_field.update(at + Vector3(4000.0, 0.0, 0.0))
	await tree.process_frame
	check_eq(_field.get_child_count(), 0, "none left behind")


func test_a_group_is_small_and_lies_flat() -> void:
	for v in LilyField.VARIANTS:
		var mesh := LilyField.group_mesh(v)
		var box := mesh.get_aabb()
		check(box.size.x < 2.5 and box.end.y < 0.15 and box.position.y >= 0.0, "size %s" % box)
		var n: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
		check(n[0].y > 0.8, "a leaf faces up: %s" % n[0])
		check(n.size() / 3 < 260, "%d triangles" % (n.size() / 3))
