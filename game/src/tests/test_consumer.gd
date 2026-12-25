extends TestCase
## Eating, drinking and healing (13 §5, §9, Q-172) with test-built items:
## food adds its values and rolls illness; a heal item starts the heal
## effect; stale food is refused; the bag slot loses one item.

var _v: Vitals
var _fx: StatusEffects
var _c: Consumer
var _cfg: Dictionary


func before_each() -> void:
	_cfg = ContentDB.tuning("effects")
	_v = Vitals.new()
	check(_v.setup(ContentDB.tuning("vitals")), ", ".join(_v.errors))
	_fx = StatusEffects.new()
	check(_fx.setup(_cfg), ", ".join(_fx.errors))
	_c = Consumer.new()
	check(_c.setup(_v, _fx, _cfg), "roles present")
	for need: String in ["hunger", "thirst", "health"]:
		_v.set(need, 10.0)


func _stack(effect: Dictionary, n := 1) -> ItemStack:
	var d := (
		ItemDef
		. from_dict(
			{
				"id": "thing",
				"name_key": "item.thing",
				"category": "food" if effect.kind == "food" else "tool",
				"stack": 5,
				"weight_kg": 0.1,
				"material": "wood",
				"hold": "1h",
				"held_pose": "small_1h",
				"world_scene": "",
				"icon": "",
				"tool": null,
				"fuel": null,
				"effect": effect,
				"place": null,
			}
		)
	)
	return ItemStack.of(d, n, 0.0)


func test_setup_needs_the_roles() -> void:
	check(not Consumer.new().setup(_v, _fx, {}), "refused without roles")


func test_food_adds_its_values() -> void:
	var food := {"kind": "food", "hunger": 4, "thirst": 2, "health": 1, "spoil_gh": 0}
	check(_c.consume(_stack(food), 0.0), "eaten")
	check_near(_v.hunger, 14.0, 1e-6, "hunger")
	check_near(_v.thirst, 12.0, 1e-6, "thirst")
	check_near(_v.health, 11.0, 1e-6, "health")
	check_eq(_fx.rolls, 0, "no chance: no roll")
	check_eq(_fx.active(0.0), [] as Array[String], "not ill")


func test_illness_chance_rolls_and_starts_the_illness() -> void:
	var raw := {"kind": "food", "hunger": 1, "illness_chance": 1.0, "spoil_gh": 0}
	_c.consume(_stack(raw), 30.0)
	var ill := str(_cfg.illness)
	check_eq(_fx.rolls, 1, "one roll")
	check(_fx.is_active(ill, 30.0), "ill")
	check_near(_fx.left_gmin(ill, 30.0), _fx.duration_gmin(ill, _v.gmin_real_s), 1e-6, "full time")
	_c.drink(5.0, 1.0, 40.0)
	check_near(_v.thirst, 15.0, 1e-6, "drink adds thirst")
	check_near(_fx.left_gmin(ill, 40.0), _fx.duration_gmin(ill, _v.gmin_real_s), 1e-6, "reset")


func test_heal_items_start_the_heal_effect() -> void:
	var heal := str(_cfg.heal)
	var bandage := _stack({"kind": "heal", "health": 0})
	check(_c.consume(bandage, 0.0), "used")
	check(_fx.is_active(heal, 0.0), "healing")
	check_near(_v.health, 10.0, 1e-6, "no instant health")
	_c.consume(bandage, 5.0)
	check_near(_fx.left_gmin(heal, 5.0), _fx.duration_gmin(heal, _v.gmin_real_s), 1e-6, "restart")


func test_stale_food_and_non_food_are_refused() -> void:
	var berry := _stack({"kind": "food", "hunger": 4, "spoil_gh": 1})
	check(not _c.consume(berry, 61.0), "spoiled")
	check(not _c.consume(_stack({"kind": "clothing"}), 0.0), "not edible")
	check_near(_v.hunger, 10.0, 1e-6, "nothing added")


func test_use_slot_takes_one() -> void:
	var inv := Inventory.new()
	check(inv.setup(ContentDB.tuning("inventory")), "inventory")
	inv.slots[0] = _stack({"kind": "food", "hunger": 1, "spoil_gh": 0}, 2)
	check(_c.use_slot(inv, 0, 0.0), "first")
	check_eq((inv.slots[0] as ItemStack).n, 1, "one left")
	check(_c.use_slot(inv, 0, 0.0), "second")
	check(inv.slots[0] == null, "slot empty")
	check(not _c.use_slot(inv, 0, 0.0), "nothing to eat")
	check(not _c.use_slot(inv, 99, 0.0), "no such slot")


func test_a_remedy_starts_its_own_effect_and_ends_what_it_cures() -> void:
	var ill := str(_cfg.illness)
	_fx.apply(ill, 0.0, 100.0)
	check(_c.consume(_stack({"kind": "heal", "status": ill}), 5.0), "used")
	check_near(_fx.left_gmin(ill, 5.0), _fx.duration_gmin(ill, _v.gmin_real_s), 1e-6, "named")
	check(not _fx.is_active(str(_cfg.heal), 5.0), "not the common one")
	check(
		_c.consume(_stack({"kind": "food", "thirst": 3, "cures": ill, "spoil_gh": 0}), 6.0), "drunk"
	)
	check(not _fx.is_active(ill, 6.0), "cured")
	check_near(_v.thirst, 13.0, 1e-6, "and food all the same")
