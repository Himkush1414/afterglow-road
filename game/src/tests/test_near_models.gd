extends TestCase
## NearModels: a landmark's close-up model comes and goes with the eye.

const DIR := "user://near_test"

var _world: WorldData
var _marks: Landmarks


func before_each() -> void:
	_world = WorldData.new()
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))
	_marks = Landmarks.new()
	tree.root.add_child(_marks)
	DirAccess.make_dir_recursive_absolute(DIR)
	_save("near", 1.0)
	_save("far", 2.0)


func after_each() -> void:
	_marks.free()
	_world.free()
	for f: String in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(f))
	DirAccess.remove_absolute(DIR)


func _save(file: String, size: float) -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE * size
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box.get_mesh_arrays())
	var own := StandardMaterial3D.new()
	own.resource_name = "stone"
	mesh.surface_set_material(0, own)
	var scene := Node3D.new()
	var part := MeshInstance3D.new()
	part.mesh = mesh
	scene.add_child(part)
	part.owner = scene
	var packed := PackedScene.new()
	packed.pack(scene)
	ResourceSaver.save(packed, DIR.path_join(file + ".tscn"))
	scene.free()


## The sizes of the meshes seen from `m` metres away, without mere shadows.
func _seen(node: Node3D, m: float) -> Array:
	var out := []
	for show: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		var only := show.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		var end := show.visibility_range_end
		if not only and show.visibility_range_begin <= m and (end <= 0.0 or end > m):
			out.append(show.mesh.get_aabb().size.x)
	return out


func test_the_close_up_model_comes_and_goes_with_the_eye() -> void:
	var item := {"id": "hall", "model": "near.tscn", "far_model": "far.tscn", "map": [40.0, 60.0]}
	item.merge({"far_from_m": 50.0, "gone_m": 900.0, "stream": true})
	item["looks"] = {"stone": {"colour": "#808080"}}
	check(_marks.setup(_world, [item], DIR), ", ".join(_marks.errors))
	var node := _marks.get_child(0) as Node3D
	var streams := _marks.find_children("*", "NearModels", true, false)
	if not check_eq(streams.size(), 1, "one keeper"):
		return
	var keeper := streams[0] as NearModels
	check_eq(_seen(node, 5.0), [2.0], "the far model stands in near by")
	keeper.look_from(node.global_position + Vector3(400.0, 0.0, 0.0))
	check(not ResourceLoader.has_cached(DIR + "/near.tscn"), "nothing is loaded from afar")
	var close := node.global_position + Vector3(20.0, 0.0, 0.0)
	for i in 200:
		keeper.look_from(close)
		if _seen(node, 5.0) == [1.0]:
			break
		await tree.process_frame
	check_eq(_seen(node, 5.0), [1.0], "the close-up model alone")
	check_eq(_seen(node, 60.0), [2.0], "the far model from its distance on")
	check_eq(node.find_children("*", "StaticBody3D", true, false).size(), 1, "solid once")
	keeper.look_from(node.global_position + Vector3(400.0, 0.0, 0.0))
	await tree.process_frame
	check_eq(_seen(node, 5.0), [2.0], "dropped again")
