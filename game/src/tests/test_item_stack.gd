extends TestCase
## ItemStack (12 §5, 04 §3.2): weight with water, merge and split rules,
## oldest creation time, save round trip with only the applying fields.

var _stick := _def({})
var _axe := _def(
	{
		"id": "axe",
		"category": "tool",
		"stack": 1,
		"tool":
		{"class": "chop", "tier": 1, "power": 10, "durability": 120, "swing_s": 1.1, "stamina": 4}
	}
)
var _berry := _def({"id": "berry", "category": "food", "effect": {"kind": "food", "spoil_gh": 48}})
var _bottle := _def(
	{
		"id": "bottle",
		"category": "container",
		"stack": 5,
		"effect": {"kind": "container", "liters": 1}
	}
)
var _shirt := _def({"id": "shirt", "category": "clothing", "stack": 5})


static func _def(fields: Dictionary) -> ItemDef:
	var d := {
		"id": "thing",
		"name_key": "item.thing",
		"category": "resource",
		"stack": 20,
		"weight_kg": 0.2,
		"material": "wood",
		"hold": "1h",
		"held_pose": "small_1h",
		"world_scene": "",
		"icon": "",
		"tool": null,
		"fuel": null,
		"effect": null,
		"place": null,
	}
	d.merge(fields, true)
	return ItemDef.from_dict(d)


func _lookup(id: StringName) -> ItemDef:
	for d: ItemDef in [_stick, _axe, _berry, _bottle, _shirt]:
		if d.id == id:
			return d
	return null


func test_new_stacks_and_weight() -> void:
	var axe := ItemStack.of(_axe)
	check_eq(axe.dur, 120, "tool at full durability")
	var berries := ItemStack.of(_berry, 3, 500.0)
	check_near(berries.t0, 500.0, 1e-6, "perishable creation time")
	check_eq(ItemStack.of(_stick, 5).t0, -1.0, "not perishable")
	check_near(ItemStack.of(_stick, 5).weight_kg(), 1.0, 1e-6, "5 x 0.2 kg")
	var bottle := ItemStack.of(_bottle)
	bottle.liters = 0.75
	check_near(bottle.weight_kg(), 0.2 + 0.75, 1e-6, "water at 1 kg per litre")


func test_merge_fills_to_the_stack_size() -> void:
	var a := ItemStack.of(_stick, 15)
	var b := ItemStack.of(_stick, 10)
	check_eq(a.room_for(b), 5, "room")
	check_eq(a.merge(b), 5, "moved")
	check_eq([a.n, b.n], [20, 5], "20 and 5 left")


func test_what_never_stacks() -> void:
	for d: ItemDef in [_axe, _bottle, _shirt]:
		check(not ItemStack.stackable(d), "%s does not stack" % d.id)
		check_eq(ItemStack.of(d).room_for(ItemStack.of(d)), 0, "%s: no room" % d.id)
	check_eq(ItemStack.of(_stick).room_for(ItemStack.of(_berry)), 0, "different items")


func test_burning_stacks_stay_apart() -> void:
	var unlit := ItemStack.of(_stick, 5)
	var lit := ItemStack.of(_stick, 1)
	lit.lit_until = 30.0
	check_eq(unlit.room_for(lit), 0, "a burning unit does not join unlit ones")
	check_eq(lit.room_for(unlit), 0, "unlit units do not join a burning one")
	var later := ItemStack.of(_stick, 1)
	later.lit_until = 40.0
	check_eq(lit.room_for(later), 0, "different burn times stay apart")
	later.lit_until = 30.0
	check_eq(lit.room_for(later), 19, "same burn time merges")


func test_merged_perishable_keeps_the_oldest_time() -> void:
	var old := ItemStack.of(_berry, 2, 100.0)
	var fresh := ItemStack.of(_berry, 2, 900.0)
	fresh.merge(old)
	check_near(fresh.t0, 100.0, 1e-6, "oldest time kept")


func test_split() -> void:
	var a := ItemStack.of(_berry, 6, 40.0)
	var part := a.split(2)
	check(part != null and part.n == 2 and a.n == 4, "2 split off, 4 left")
	check_near(part.t0, 40.0, 1e-6, "state copied")
	check(a.split(0) == null and a.split(4) == null, "nothing or everything is not a split")


func test_save_round_trip_writes_only_applying_fields() -> void:
	var axe := ItemStack.of(_axe)
	axe.dur = 77
	var d := axe.to_save()
	check_eq(d, {"id": "axe", "n": 1, "dur": 77}, "tool fields only")
	var bottle := ItemStack.of(_bottle)
	bottle.liters = 0.5
	bottle.clean = true
	var bd := bottle.to_save()
	check_eq(bd, {"id": "bottle", "n": 1, "liters": 0.5, "clean": true}, "water fields")
	var back := ItemStack.from_save(bd, _lookup)
	check(back != null and back.liters == 0.5 and back.clean, "water restored")
	check_eq(ItemStack.from_save(d, _lookup).dur, 77, "durability restored")
	check(ItemStack.from_save({"id": "nothing", "n": 1}, _lookup) == null, "unknown item")
	check(ItemStack.from_save({"id": "axe", "n": 0}, _lookup) == null, "empty stack")
	check_eq(ItemStack.from_save({"id": "thing", "n": 99}, _lookup).n, 20, "count clamped")
