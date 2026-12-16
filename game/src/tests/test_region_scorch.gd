extends TestCase
## Scorch marks in a region: one decal per saved mark on load and per mark
## added while loaded, at the mark's position; malformed entries skipped.

var _root: Node3D


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)


func after_each() -> void:
	_root.free()


func _loaded(delta: Dictionary) -> Region:
	var region := Region.new(Vector2i(1, 2))
	_root.add_child(region)
	region.begin_load(delta)
	while not region.load_step():
		pass
	return region


func test_saved_and_new_marks_are_drawn() -> void:
	var saved := {"burnt": [{"pos": Vector3(3, 4, 5), "r": 0.5}, {"pos": "bad"}, 7]}
	var region := _loaded(saved)
	var decals := region.marks_root.get_children()
	check_eq(decals.size(), 1, "one decal for the one good entry")
	if decals.size() == 1:
		var d := decals[0] as Decal
		check(d.global_position.is_equal_approx(Vector3(3, 4, 5)), "at its position")
		check(d.size.is_equal_approx(FireGround.scorch_decal(0.5).size), "its radius")
	region.add_scorch(Vector3(-1, 0, 2), 0.3)
	decals = region.marks_root.get_children()
	check_eq(decals.size(), 2, "a new mark is drawn at once")
	if decals.size() == 2:
		check((decals[1] as Decal).global_position.is_equal_approx(Vector3(-1, 0, 2)), "there")
	check_eq((region.delta().burnt as Array).size(), 4, "every entry is saved again")
