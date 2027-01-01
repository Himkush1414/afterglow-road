extends TestCase
## Solid shapes from meshes: all triangles, and nothing left on the mesh.


func _ball() -> ArrayMesh:
	var ball := SphereMesh.new()
	ball.radial_segments = 128
	ball.rings = 64
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ball.get_mesh_arrays())
	return mesh


func test_the_shape_has_every_triangle() -> void:
	var mesh := _ball()
	var faces := SolidShape.of(mesh).get_faces()
	check_eq(faces.size(), mesh.surface_get_array_index_len(0), "corners")
	check_eq(faces, _ball().create_trimesh_shape().get_faces(), "as the engine makes it")


func test_the_mesh_keeps_no_search_tree() -> void:
	var mesh := _ball()
	var triangles := mesh.surface_get_array_index_len(0) / 3
	var before := Performance.get_monitor(Performance.MEMORY_STATIC)
	var shape := SolidShape.of(mesh)
	var each := (Performance.get_monitor(Performance.MEMORY_STATIC) - before) / triangles
	check(shape != null)
	check(each < 100.0, "%.0f bytes for a triangle" % each)
