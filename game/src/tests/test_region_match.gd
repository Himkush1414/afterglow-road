extends TestCase
## Region change sets and the world they belong to: from the same world they
## load as saved, from another one loose items and scorch marks go on today's
## ground and the contents of numbered objects are left out.

const AT := Vector3(40.0, 0.0, 60.0)

var _world: WorldData
var _root: Node3D
var _stone := ItemDef.new()


func before_each() -> void:
	_world = WorldData.new()
	_root = Node3D.new()
	tree.root.add_child(_root)
	_stone.id = &"stone"
	_stone.stack = 5
	check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors))


func after_each() -> void:
	_root.free()
	_world.free()


func _lookup(id: StringName) -> ItemDef:
	return _stone if id == &"stone" else null


func _load(delta: Dictionary) -> Region:
	var r := Region.new(Vector2i(0, 0))
	r.item_lookup = _lookup
	_root.add_child(r)
	r.begin_load(delta, _world)
	while not r.load_step():
		pass
	return r


## The change set of a region with an item and a mark 9 m over the ground
## and an opened container.
func _saved() -> Dictionary:
	var r := _load({})
	var at := _world.map_to_world(AT)
	at.y = _world.height_at(at.x, at.z) + 9.0
	var w := WorldItem.new()
	w.setup(ItemStack.of(_stone, 2), 55)
	w.transform.origin = at
	r.add_item(w)
	r.add_scorch(at, 0.7)
	var c := r.container(12, 3)
	c.opened = true
	c.items.slots[0] = ItemStack.of(_stone, 4)
	return str_to_var(var_to_str(r.delta()))


func _over_ground(at: Vector3) -> float:
	return at.y - _world.height_at(at.x, at.z)


func test_the_same_world_loads_as_saved() -> void:
	var r := _load(_saved())
	check_near(_over_ground((r.items_root.get_child(0) as Node3D).global_position), 9.0, 0.01)
	var mark: Vector3 = r.scorches()[0].pos
	check_near(_over_ground(_world.map_to_world(mark)), 9.0, 0.01, "the mark too")
	check_eq((r.container(12, 3).items.slots[0] as ItemStack).n, 4)


func test_things_of_another_ground_are_put_on_this_one() -> void:
	var d := _saved()
	d.ground = "another"
	var r := _load(d)
	var item := r.items_root.get_child(0) as WorldItem
	check_near(_over_ground(item.global_position), WorldMatch.LIFT_M, 0.01)
	var want := _world.map_to_world(AT)
	check(Vector2(item.global_position.x - want.x, item.global_position.z - want.z).length() < 0.01)
	check_near(_over_ground(_world.map_to_world(r.scorches()[0].pos)), 0.0, 0.01)
	check_eq((r.container(12, 3).items.slots[0] as ItemStack).n, 4, "its objects are the same")
	var again := r.delta()
	check_eq(again.ground, WorldMatch.id(_world, WorldMatch.HEIGHTS), "saved as this world's")


func test_numbers_of_other_objects_are_not_used() -> void:
	var d := _saved()
	d.file = "another"
	var r := _load(d)
	check(not r.container(12, 3).opened, "a new object, not looked into yet")
	check_near(_over_ground((r.items_root.get_child(0) as Node3D).global_position), 9.0, 0.01)


func test_a_save_without_the_marks_counts_as_another_world() -> void:
	var d := _saved()
	d.erase("ground")
	d.erase("file")
	var r := _load(d)
	check_near(
		_over_ground((r.items_root.get_child(0) as Node3D).global_position), WorldMatch.LIFT_M, 0.01
	)
	check(not r.container(12, 3).opened)


func test_an_untouched_region_saves_nothing() -> void:
	check(_load({}).delta().is_empty())
