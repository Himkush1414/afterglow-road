extends TestCase
## The flue of a fireplace: it reaches over the roof above and carries the
## smoke there; the hearth itself is open in front.

var _root: Node3D
var _smoke: Node3D
var _flue: Flue


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_smoke = Node3D.new()
	_root.add_child(_smoke)
	var part := ArrayMesh.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 0.5, 0.5)
	var arrays := box.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in points.size():
		points[i].y += 0.25
	arrays[Mesh.ARRAY_VERTEX] = points
	part.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_flue = Flue.new()
	_flue.setup(2.0, part, _smoke)
	_root.add_child(_flue)


func after_each() -> void:
	_root.free()


func _roof(y: float) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = Flue.ROOFS
	b.add_child(Flue._box(Vector3(4.0, 0.2, 4.0), Vector3(0.0, -0.1, 0.0)))
	_root.add_child(b)
	b.position.y = y
	return b


func _settle() -> void:
	for i in 4:
		await tree.physics_frame


func test_it_reaches_over_the_roof() -> void:
	await _settle()
	check_eq([_flue.added_m, _smoke.position.y], [0.0, 2.0], "nothing above")
	var roof := _roof(4.0)
	_roof(3.0)
	_flue.look_up()
	await _settle()
	check_near(_flue.added_m, 3.0, 1e-4, "2.7 m in whole pieces, over the upper one of two")
	check_near(_smoke.position.y, 5.0, 1e-4, "the smoke leaves on top")
	roof.free()
	_flue.look_up()
	await _settle()
	check_near(_flue.added_m, 2.0, 1e-4, "shorter under the lower one")


func test_the_hearth_is_open_in_front() -> void:
	var body := StaticBody3D.new()
	for s in Flue.shapes(Vector3(1.2, 2.75, 0.8)):
		body.add_child(s)
	_root.add_child(body)
	body.position = Vector3(20.0, 0.0, 0.0)
	await _settle()
	var space := _root.get_world_3d().direct_space_state
	for case: Array in [[0.0, 0.4, -0.22], [0.5, 0.4, 0.4], [0.0, 1.2, 0.4]]:
		var from := body.position + Vector3(case[0], case[1], 2.0)
		var hit := space.intersect_ray(
			PhysicsRayQueryParameters3D.create(from, from + Vector3.FORWARD * 4.0)
		)
		check_near((hit.position as Vector3).z, case[2], 1e-3, str(case))
