extends TestCase
## Water containers (12 §6, Q-165): T-12-7 rule part (fill unboiled 1.0 L,
## four drinks to empty, thirst +80; unboiled into clean gives unboiled),
## the last sip, pouring by moving in the slots.

const EQ := preload("res://src/tests/test_equipment.gd")
const CFG := {"liters": 0.25, "thirst": 20.0, "dirty_illness": 0.35}

var _bottle := EQ._worn("bottle", "container", "", 0.2)
var _pot := EQ._worn("pot", "container", "", 1.0)


func before_each() -> void:
	_bottle.effect = {"kind": "container", "liters": 1}
	_pot.effect = {"kind": "container", "liters": 2}


func test_t_12_7_fill_drink_pour() -> void:
	var b := ItemStack.of(_bottle)
	WaterRules.fill(b, false)
	check(b.liters == 1.0 and not b.clean, "filled at the stream: 1.0 L unboiled")
	var thirst := 0.0
	for i in 4:
		var d := WaterRules.drink(b, CFG)
		thirst += float(d.get("thirst", 0.0))
		check_near(float(d.get("illness_chance", 0.0)), 0.35, 1e-6, "unboiled: 35%")
	check_near(b.liters, 0.0, 1e-6, "empty after four drinks")
	check_near(thirst, 80.0, 1e-6, "thirst +80")
	check(WaterRules.drink(b, CFG).is_empty(), "nothing left to drink")
	var dirty := ItemStack.of(_bottle)
	WaterRules.fill(dirty, false)
	var clean := ItemStack.of(_pot)
	WaterRules.fill(clean, true)
	clean.liters = 1.0
	check_near(WaterRules.pour(dirty, clean), 1.0, 1e-6, "1 L poured")
	check(clean.liters == 2.0 and not clean.clean, "unboiled into clean: unboiled")
	check(dirty.liters == 0.0, "the source is empty")


func test_clean_water_and_the_last_sip() -> void:
	var b := ItemStack.of(_bottle)
	WaterRules.fill(b, true)
	b.liters = 0.1
	var d := WaterRules.drink(b, CFG)
	check_near(float(d.thirst), 8.0, 1e-6, "a smaller last sip gives less")
	check_eq(float(d.illness_chance), 0.0, "clean water is safe")
	check(b.liters == 0.0 and not b.clean, "empty containers hold no kind")


func test_moving_water_onto_a_container_pours() -> void:
	var inv := Inventory.new()
	check(inv.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), ", ".join(inv.errors))
	var b := ItemStack.of(_bottle)
	WaterRules.fill(b, false)
	var p := ItemStack.of(_pot)
	inv.slots[6] = b
	inv.slots[7] = p
	inv.move(6, 7)
	check(inv.slots[6] == b and inv.slots[7] == p, "no swap")
	check(p.liters == 1.0 and b.liters == 0.0, "poured")
	inv.move(6, 7)
	check(inv.slots[6] == p and inv.slots[7] == b, "an empty container swaps as before")
