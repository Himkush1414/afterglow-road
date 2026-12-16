extends TestCase
## Loose items in regions (12 §12, Q-150): T-12-10 expiry, cap order,
## region save/load round trip with the filter, streamer placement into an
## unloaded region's kept change set.

const CFG := {"item_expiry_gdays": 7, "home_radius_m": 64, "region_item_cap": 3}
const DAY := 1440.0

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


static func _entry(uid: int, at: Vector3, dropped: float, by_player := true) -> Dictionary:
	return {
		"uid": uid,
		"stack": {"id": "stone", "n": 1},
		"xform": Transform3D(Basis.IDENTITY, at),
		"dropped_gmin": dropped,
		"by_player": by_player,
	}


func test_t_12_10_expiry_outside_homes_only() -> void:
	var home := [Vector3(1000, 0, 1000)]
	var far := _entry(1, Vector3(1100, 0, 1000), 0.0)
	var near := _entry(2, Vector3(1030, 0, 1000), 0.0)
	var now := 7.0 * DAY
	check(ItemRules.expired(far, now, home, CFG), "100 m from any home: gone after 7 days")
	check(not ItemRules.expired(far, now - 1.0, home, CFG), "not before")
	check(not ItemRules.expired(near, now * 10.0, home, CFG), "30 m from a bedroll: remains")
	var placed := _entry(3, Vector3(1100, 0, 1000), 0.0, false)
	check(not ItemRules.expired(placed, now * 10.0, home, CFG), "generator pickups never expire")
	var kept := ItemRules.apply([far, near, placed], now, home, CFG)
	check_eq(kept.map(func(e: Dictionary) -> int: return e.uid), [2, 3], "apply drops the far one")


func test_cap_removes_the_oldest_removable_first() -> void:
	var home := [Vector3(0, 0, 0)]
	var entries := [
		_entry(1, Vector3(500, 0, 0), 30.0),
		_entry(2, Vector3(500, 0, 0), 10.0),
		_entry(3, Vector3(10, 0, 0), 0.0),
		_entry(4, Vector3(500, 0, 0), 5.0, false),
		_entry(5, Vector3(500, 0, 0), 20.0),
	]
	var kept := ItemRules.apply(entries, 100.0, home, CFG)
	check_eq(
		kept.map(func(e: Dictionary) -> int: return e.uid),
		[1, 3, 4],
		"two oldest player drops outside homes removed; home and generator items stay"
	)


func test_region_round_trip_applies_the_filter() -> void:
	var region := Region.new(Vector2i(1, 2))
	region.item_lookup = _lookup
	_root.add_child(region)
	region.begin_load({})
	while not region.load_step():
		pass
	var w := WorldItem.new()
	w.setup(ItemStack.of(_stone, 2), 55)
	w.transform = Transform3D(Basis.IDENTITY, Vector3(3, 4, 5))
	region.add_item(w)
	var d := region.delta()
	check_eq((d.items as Array).size(), 1, "one item saved")
	var again := Region.new(Vector2i(1, 2))
	again.item_lookup = _lookup
	_root.add_child(again)
	again.begin_load(d)
	while not again.load_step():
		pass
	var items := again.items_root.get_children()
	check_eq(items.size(), 1, "spawned on load")
	var back := items[0] as WorldItem
	check(back.uid == 55 and back.stack.n == 2, "same item")
	check(back.global_position.is_equal_approx(Vector3(3, 4, 5)), "same place")
	var dropped := Region.new(Vector2i(1, 2))
	dropped.item_lookup = _lookup
	dropped.item_filter = func(_e: Array) -> Array: return []
	_root.add_child(dropped)
	dropped.begin_load(d)
	while not dropped.load_step():
		pass
	check_eq(dropped.items_root.get_child_count(), 0, "filtered entries are not spawned")
	check_eq(dropped.delta().get("items"), [], "and the saved list is cleared")
	back.queue_free()
	await tree.process_frame
	check_eq(again.delta().get("items"), [], "a taken item leaves the saved list")


## A plank-like item of the first flammable material in the content, or
## null when there is none.
func _flammable() -> ItemDef:
	for id: String in ContentDB.ids("materials"):
		var m := ContentDB.material(StringName(id))
		if m.flammable and m.ignite_s > 0.0:
			var d := ItemDef.new()
			d.id = &"plank"
			d.name_key = "item.stone"
			d.weight_kg = 2.0
			d.stack = 1
			d.material = str(m.id)
			return d
	return null


func test_burning_items_are_saved_and_burn_on_after_load() -> void:
	var plank := _flammable()
	if plank == null:
		check(true, "skipped: no flammable material in the content")
		return
	var lookup := func(id: StringName) -> ItemDef: return plank if id == &"plank" else _lookup(id)
	var region := Region.new(Vector2i(1, 2))
	region.item_lookup = lookup
	_root.add_child(region)
	region.begin_load({})
	while not region.load_step():
		pass
	var lit := WorldItem.new()
	lit.setup(ItemStack.of(plank, 1), 71)
	region.add_item(lit)
	var cold := WorldItem.new()
	cold.setup(ItemStack.of(plank, 1), 72)
	region.add_item(cold)
	check(lit.burnable != null and lit.burnable.ignite(100.0), "lit")
	var ends := lit.burnable.ends_gmin
	var d := region.delta()
	check_eq(d.get("burning"), [{"id": 71, "ends_gmin": ends}], "only the burning one saved")
	(d.burning as Array).append({"id": 999, "ends_gmin": 5.0})
	var again := Region.new(Vector2i(1, 2))
	again.item_lookup = lookup
	_root.add_child(again)
	again.begin_load(d)
	while not again.load_step():
		pass
	var states := {}
	for w: WorldItem in again.items_root.get_children():
		states[w.uid] = [w.burnable.state, w.burnable.ends_gmin]
	check_eq(states.get(71), [Burnable.State.BURNING, ends], "burns on to the same end")
	check_eq((states.get(72, []) as Array)[0], Burnable.State.IDLE, "the other stays cold")
	check_eq(again.delta().get("burning"), [{"id": 71, "ends_gmin": ends}], "unknown id dropped")
	for w: WorldItem in again.items_root.get_children():
		w.burnable.advance_to(ends)  # burns out
	check(not again.delta().has("burning"), "nothing burning: nothing saved")
