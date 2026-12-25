extends TestCase
## Stones, twigs and leaves on the ground, built from triangles.

const STONES := {"kind": "stones", "count": 3, "size_m": [0.1, 0.2], "thick": 0.6, "spread_m": 0.5}


func _with(more: Dictionary) -> Dictionary:
	var cfg := STONES.duplicate()
	cfg.merge(more, true)
	return cfg


func _triangles(mesh: ArrayMesh) -> int:
	return (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


## Every triangle is wound so that its front side is where its normals point.
func _check_faces_outward(mesh: ArrayMesh, what: String) -> void:
	var a := mesh.surface_get_arrays(0)
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var wrong := 0
	for i in range(0, index.size(), 3):
		var p := at[index[i]]
		var face := (at[index[i + 2]] - p).cross(at[index[i + 1]] - p)
		var out := normals[index[i]] + normals[index[i + 1]] + normals[index[i + 2]]
		wrong += int(face.dot(out) <= 0.0)
	check_eq(wrong, 0, "%s: triangles inside out" % what)


func test_stones_are_lumps_half_in_the_ground() -> void:
	var mesh := GroundLitter.mesh(STONES, 7)
	var small := _triangles(GroundLitter.mesh(_with({"size_m": [0.02, 0.05]}), 7))
	check(small >= 3 * 10 and small < 3 * 20, "without the buried faces: %d" % small)
	var big := _triangles(GroundLitter.mesh(_with({"size_m": [0.2, 0.3]}), 7))
	check(big >= 3 * 40 and big < 3 * 80, "big ones are finer: %d" % big)
	_check_faces_outward(mesh, "stones")
	var box := mesh.get_aabb()
	check(box.position.y < -0.005, "part of it in the ground: %.3f" % box.position.y)
	check(box.end.y > 0.02 and box.end.y < 0.2, "and part above: %.3f" % box.end.y)
	check(box.size.x < 1.3, "within the patch: %.2f" % box.size.x)


func test_twigs_lie_on_the_ground() -> void:
	var cfg := _with({"kind": "sticks", "size_m": [0.3, 0.6], "thick": 0.03})
	var mesh := GroundLitter.mesh(cfg, 7)
	var tubes := GroundLitter.TWIG_PARTS + 1
	check_eq(_triangles(mesh), 3 * tubes * GroundLitter.TWIG_SIDES, "no underside")
	_check_faces_outward(mesh, "twigs")
	check(mesh.get_aabb().end.y < 0.1, "flat: %.3f" % mesh.get_aabb().end.y)


func test_leaves_look_up() -> void:
	var mesh := GroundLitter.mesh(_with({"kind": "leaves", "count": 6}), 7)
	check_eq(_triangles(mesh), 6 * 6)
	_check_faces_outward(mesh, "leaves")
	for n in mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL] as PackedVector3Array:
		check(n.y > 0.0, "a leaf shows its upper side")


func test_same_seed_same_patch() -> void:
	var a := GroundLitter.mesh(STONES, 5).surface_get_arrays(0)
	var b := GroundLitter.mesh(STONES, 5).surface_get_arrays(0)
	var c := GroundLitter.mesh(STONES, 6).surface_get_arrays(0)
	check_eq(a[Mesh.ARRAY_VERTEX], b[Mesh.ARRAY_VERTEX])
	check(a[Mesh.ARRAY_VERTEX] != c[Mesh.ARRAY_VERTEX], "another seed, another patch")
