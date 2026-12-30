extends TestCase
## ItemLook: item surfaces show their vertex colours and surface feel.


func _model(surface: String, coloured: bool, grained := false) -> Node3D:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	if coloured:
		a[Mesh.ARRAY_COLOR] = PackedColorArray([Color.RED, Color.RED, Color.RED])
	if grained:
		a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.UP])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mat := StandardMaterial3D.new()
	mat.resource_name = surface
	mat.albedo_color = Color(0.9, 0.9, 0.9)
	mesh.surface_set_material(0, mat)
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	root.add_child(mi)
	return root


func _material(root: Node3D) -> StandardMaterial3D:
	return ItemLook.meshes(root)[0].surface_get_material(0) as StandardMaterial3D


func test_surfaces_show_their_vertex_colours() -> void:
	var root := _model("cloth", true)
	check(ItemLook.apply(root) == root, "returns the model")
	var mat := _material(root)
	check(mat.vertex_color_use_as_albedo, "vertex colours on")
	check_eq(mat.albedo_color, Color.WHITE, "not dimmed")
	check_near(mat.roughness, 0.95, 1e-6, "as rough as cloth")
	root.free()


func test_glass_lets_the_light_through() -> void:
	var root := ItemLook.apply(_model("glass", true))
	check(_material(root).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED, "clear")
	check(_material(root).albedo_color.a < 0.6, "one sees through it")
	root.free()


func test_an_unknown_surface_and_a_plain_mesh() -> void:
	var odd := _model("jelly", true)
	ItemLook.apply(odd)
	check(_material(odd).vertex_color_use_as_albedo, "colours without a known surface")
	check_near(_material(odd).roughness, 0.8, 1e-6, "default feel")
	odd.free()
	var plain := _model("wood", false)
	ItemLook.apply(plain)
	check(not _material(plain).vertex_color_use_as_albedo, "a mesh without colours is left alone")
	plain.free()


func test_wood_shows_its_grain() -> void:
	var there := ResourceLoader.exists("%s/%s" % [ContentDB.root, ItemLook.TEXTURES.wood[0]])
	for case: Array in [["wood", true, there], ["wood", false, false], ["stone", true, false]]:
		var root := _model(case[0], true, case[1])
		ItemLook.apply(root)
		ItemLook.apply(root)
		var mat := _material(root)
		check_eq(mat.albedo_texture != null, case[2], str(case))
		check(mat.vertex_color_use_as_albedo, "with its colour")
		root.free()


func test_cement_is_textured_over_the_world() -> void:
	var there := ResourceLoader.exists("%s/%s" % [ContentDB.root, ItemLook.TEXTURES.cement[0]])
	var root := _model("cement", true)
	ItemLook.apply(root)
	var mat := _material(root)
	check_eq(mat.albedo_texture != null, there, "without texture coordinates")
	check(mat.uv1_triplanar and mat.uv1_world_triplanar, "it runs on from piece to piece")
	check_near(mat.uv1_scale.x, 1.0 / ItemLook.WORLD_M.cement, 1e-4)
	root.free()


func test_metal_wears_its_texture_on_the_item() -> void:
	var there := ResourceLoader.exists("%s/%s" % [ContentDB.root, ItemLook.TEXTURES.metal[0]])
	var root := _model("metal", true)
	ItemLook.apply(root)
	var mat := _material(root)
	check_near(mat.metallic, ItemLook.SURFACES.metal[1], 1e-6, "metal")
	check(mat.uv1_triplanar and not mat.uv1_world_triplanar, "it moves with the item")
	check_eq(mat.roughness_texture != null, there, "worn places are rougher")
	if there:
		check_eq(mat.roughness_texture_channel, BaseMaterial3D.TEXTURE_CHANNEL_ALPHA)
		check_near(mat.roughness, 1.0, 1e-6, "all of it from the texture")
	else:
		check_near(mat.roughness, ItemLook.SURFACES.metal[0], 1e-6, "the plain look")
	root.free()


func test_every_item_scene_shows_its_colours() -> void:
	var seen := 0
	for id: String in ContentDB.ids("items"):
		var item := ContentDB.item(StringName(id))
		if item == null or item.world_scene == "" or not ResourceLoader.exists(item.world_scene):
			continue
		var look := WorldItem.visual_of(item)
		for mesh in ItemLook.meshes(look):
			for i in mesh.get_surface_count():
				var mat := mesh.surface_get_material(i) as StandardMaterial3D
				if mat != null and mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR != 0:
					seen += 1
					check(mat.vertex_color_use_as_albedo, "%s surface %d" % [id, i])
		look.free()
	check(true, "%d surfaces" % seen)


func test_a_held_item_is_drawn_in_front_and_others_are_not() -> void:
	var held := _model("wood", true)
	ItemLook.apply(held)
	ItemLook.in_view(held)
	var shown := held.get_child(0) as MeshInstance3D
	var mat := shown.get_active_material(0) as BaseMaterial3D
	check(mat.use_z_clip_scale, "drawn nearer")
	check_near(mat.z_clip_scale, ItemLook.VIEW_DEPTH, 1e-6, "by the shared amount")
	check(mat.vertex_color_use_as_albedo, "same look")
	check(not _material(held).use_z_clip_scale, "the shared material is left alone")
	ItemLook.in_view(held)
	check(shown.get_active_material(0) == mat, "holding it again makes no new material")
	held.free()
