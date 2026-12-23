extends TestCase
## The sleeve mesh: closed at both ends, faces outward, the same every time.


func test_it_is_closed_and_faces_outward() -> void:
	var mesh := Sleeve.build(0.25, 0.05, 0.034, 0.004, true, 1)
	var a := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var outward := 0
	for i in points.size():
		var axis := Vector3(0.0, clampf(points[i].y, 0.0, 0.25), 0.0)
		if (points[i] - axis).dot(normals[i]) > 0.0:
			outward += 1
	check(outward > points.size() * 0.95, "%d of %d face out" % [outward, points.size()])
	var box := mesh.get_aabb()
	check_near(box.position.y, -0.05, 0.002, "round at the start")
	check_near(box.end.y, 0.25 + 0.034 * Sleeve.HEM, 0.002, "and at the end")
	var tris := (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	check(tris < 1200, "%d triangles" % tris)


func test_the_same_seed_gives_the_same_folds() -> void:
	var a := Sleeve.build(0.25, 0.05, 0.034, 0.004, true, 1).get_faces()
	check(a == Sleeve.build(0.25, 0.05, 0.034, 0.004, true, 1).get_faces(), "same")
	check(a != Sleeve.build(0.25, 0.05, 0.034, 0.004, true, 2).get_faces(), "another")
