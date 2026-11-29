extends TestCase
## WorldItem (12 §3, §10, 04 §3.3): interactable fields, mass, stand-in and
## pile copies, collision around the copies, region save round trip in map
## coordinates.

const OFFSET := Vector3(1000.0, 0.0, 2000.0)  # any shift: the converters are fakes

var _root: Node3D
var _stone := (
	ItemDef
	. from_dict(
		{
			"id": "stone",
			"name_key": "item.stone",
			"category": "resource",
			"stack": 5,
			"weight_kg": 1.0,
			"material": "stone",
			"hold": "1h",
			"held_pose": "small_1h",
			"world_scene": "",
			"icon": "",
			"tool": null,
			"fuel": null,
			"effect": null,
			"place": null,
		}
	)
)


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)


func after_each() -> void:
	_root.free()


func _lookup(id: StringName) -> ItemDef:
	return _stone if id == &"stone" else null


func _to_map(v: Vector3) -> Vector3:
	return v + OFFSET


func _to_node(v: Vector3) -> Vector3:
	return v - OFFSET


func _meshes(w: WorldItem) -> int:
	return w.find_children("*", "MeshInstance3D", true, false).size()


func test_interactable_mass_and_copies() -> void:
	var w := WorldItem.new()
	w.setup(ItemStack.of(_stone, 1), 77)
	_root.add_child(w)
	check_eq(w.uid, 77, "uid kept")
	check(Interactable.of(w) == w.interactable, "focusable through the body")
	check_eq(
		[w.interactable.name_key, w.interactable.primary_key, w.interactable.hold_key],
		["item.stone", "prompt.take", "prompt.hold_item"],
		"texts"
	)
	check_eq(w.interactable.priority, Interactable.PRIORITY_ITEM, "item priority")
	check_near(w.mass, 1.0, 1e-6, "mass from weight")
	check_eq(_meshes(w), 1, "one stand-in")
	for n: int in [2, 3, 5]:
		var pile := WorldItem.new()
		pile.setup(ItemStack.of(_stone, n))
		_root.add_child(pile)
		check_eq(_meshes(pile), clampi(n, 2, 5), "%d units: pile copies" % n)


func test_collision_covers_the_pile() -> void:
	var w := WorldItem.new()
	w.setup(ItemStack.of(_stone, 4))
	_root.add_child(w)
	var shapes := w.find_children("*", "CollisionShape3D", true, false)
	check_eq(shapes.size(), 1, "one shape")
	var box := (shapes[0] as CollisionShape3D).shape as BoxShape3D
	var edge := WorldItem.STAND_IN_M
	check(box.size.x >= edge * 2.0 - 1e-4, "covers two copies across: %s" % box.size)
	check(box.size.y >= edge * 1.5 - 1e-4, "covers the top row: %s" % box.size)


func test_save_round_trip_in_map_coordinates() -> void:
	var w := WorldItem.new()
	var s := ItemStack.of(_stone, 3)
	w.setup(s, 1234)
	w.dropped_gmin = 600.0
	w.by_player = true
	_root.add_child(w)
	w.global_transform = Transform3D(Basis(Vector3.UP, 0.5), Vector3(-10.0, 3.0, 20.0))
	var d := w.to_save(_to_map)
	check_eq(d.uid, 1234, "uid")
	check_eq(d.stack, s.to_save(), "stack")
	check(
		(d.xform as Transform3D).origin.is_equal_approx(Vector3(990.0, 3.0, 2020.0)), "map origin"
	)
	var back := WorldItem.from_save(d, _lookup)
	check(back != null and back.uid == 1234 and back.stack.n == 3, "restored")
	check(back.by_player and back.dropped_gmin == 600.0, "drop data")
	var xf := WorldItem.transform_of(d, _to_node)
	check(xf.is_equal_approx(w.global_transform), "engine transform back")
	back.free()
	check(
		WorldItem.from_save({"stack": {"id": "nothing", "n": 1}}, _lookup) == null, "unknown item"
	)
