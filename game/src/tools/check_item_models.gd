extends SceneTree
## Checks the imported item meshes of one content tree (22 §7 T-22-4, engine
## side): every item of <root>/data/items.json has a world_scene that loads,
## holds at least one mesh whose surfaces all carry vertex colours, and has a
## grip_r node (and a grip_l node for two-handed items, hold "2h") found the
## way PlayerHands finds it, within MARGIN_M of the meshes' bounds.
## Usage: godot --headless -s res://src/tools/check_item_models.gd -- <res:// root>
## Prints each error, then RESULT PASS / FAIL; exit code 0 / 1.

const MARGIN_M := 0.05


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("usage: -- <res:// content root>")
		quit(2)
		return
	var path := args[0].path_join("data/items.json")
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var errors := PackedStringArray()
	var items: Array = data.items if data is Dictionary and data.has("items") else []
	if items.is_empty():
		errors.append("%s: no items" % path)
	for item: Dictionary in items:
		errors.append_array(check_item(item))
	for e in errors:
		printerr(e)
	print(
		(
			"RESULT %s (%d items, %d errors)"
			% ["PASS" if errors.is_empty() else "FAIL", items.size(), errors.size()]
		)
	)
	quit(0 if errors.is_empty() else 1)


func check_item(item: Dictionary) -> PackedStringArray:
	var id: String = item.id
	var scene_path: String = item.world_scene
	if scene_path == "" or not ResourceLoader.exists(scene_path):
		return PackedStringArray(["%s: no world scene ('%s')" % [id, scene_path]])
	var scene := load(scene_path) as PackedScene
	if scene == null:
		return PackedStringArray(["%s: %s does not load" % [id, scene_path]])
	var node := scene.instantiate() as Node3D
	var errors := PackedStringArray()
	var box := AABB()
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	if meshes.is_empty():
		errors.append("%s: no mesh" % id)
	for i in meshes.size():
		var mi := meshes[i] as MeshInstance3D
		var local := _local_to(node, mi) * mi.get_aabb()
		box = local if i == 0 else box.merge(local)
		for s in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_COLOR] == null:
				errors.append("%s: surface %d of %s has no vertex colour" % [id, s, mi.name])
	var markers: Array[String] = ["grip_r"]
	if item.hold == "2h":
		markers.append("grip_l")
	for m in markers:
		var grip := node.find_child(m, true, false) as Node3D
		if grip == null:
			errors.append("%s: no %s marker" % [id, m])
		elif not meshes.is_empty():
			var at := _local_to(node, grip).origin
			if not box.grow(MARGIN_M).has_point(at):
				errors.append("%s: %s at %s, outside the mesh bounds %s" % [id, m, at, box])
	node.free()
	return errors


## `node`'s transform relative to `root` (the scene is not in the tree).
func _local_to(root: Node3D, node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != root and n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t
