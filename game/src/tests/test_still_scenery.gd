extends TestCase
## Still scenery drawn through MultiMeshes is not physics-interpolated: a new
## set of instances would be blended with the set before and flash in wrong
## places. The world view under it (light, items, bodies) still is.


func test_scenery_nodes_are_not_interpolated() -> void:
	var nodes: Array[Node] = [Terrain.new(), TreeField.new(), GrassField.new(), Stumps.new()]
	for n in nodes:
		tree.root.add_child(n)
		var draw := MultiMeshInstance3D.new()
		n.add_child(draw)
		var name: String = (n.get_script() as Script).get_global_name()
		check(not n.is_physics_interpolated(), name)
		check(not draw.is_physics_interpolated(), "%s: what it draws with" % name)
		n.free()


func test_other_nodes_still_are() -> void:
	var n := Node3D.new()
	tree.root.add_child(n)
	check(n.is_physics_interpolated(), "the project setting is on")
	n.free()
