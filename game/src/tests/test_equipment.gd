extends TestCase
## Equipment (12 §5, 11 §4, Q-161): which items fit which slot, equip and
## unequip, worn weight, the save round trip.

const TIP := preload("res://src/tests/test_item_tooltip.gd")

var _eq: Equipment
var _coat := _worn("coat", "clothing", "outer", 1.5)
var _hat := _worn("hat", "clothing", "head", 0.2)
var _pack := _worn("pack", "bag", "back", 1.0)


static func _worn(id: String, cat: String, slot: String, kg := 1.0) -> ItemDef:
	var d := TIP._def({"id": id, "category": cat, "weight_kg": kg})
	d.effect = {"kind": cat, "slot": slot}
	return d


func before_each() -> void:
	_eq = Equipment.new()


func test_slots_and_what_fits() -> void:
	check_eq(Equipment.SLOTS.size(), 7, "seven slots")
	check_eq(Equipment.slot_of(_coat), &"outer")
	check_eq(Equipment.slot_of(_pack), &"back")
	check_eq(Equipment.slot_of(_worn("x", "resource", "head")), &"", "only clothing and bags")
	check_eq(Equipment.slot_of(_worn("y", "clothing", "tail")), &"", "only the seven slots")


func test_equip_swaps_and_unequip() -> void:
	var changes := [0]
	_eq.changed.connect(func() -> void: changes[0] += 1)
	var first := ItemStack.of(_hat)
	check(_eq.equip(first) == null, "nothing replaced")
	var second := ItemStack.of(_hat)
	check(_eq.equip(second) == first, "the old hat comes back")
	check(_eq.worn[&"head"] == second, "the new hat is worn")
	var stone := ItemStack.of(_worn("stone", "resource", ""))
	check(_eq.equip(stone) == stone, "a stone is not worn")
	check(_eq.unequip(&"head") == second and _eq.worn[&"head"] == null, "taken off")
	check(_eq.unequip(&"head") == null, "nothing to take off")
	check_eq(changes[0], 3, "a change per equip and unequip")


func test_weight_and_save_round_trip() -> void:
	_eq.equip(ItemStack.of(_coat))
	var pack := ItemStack.of(_pack)
	pack.variant = 2
	_eq.equip(pack)
	check_near(_eq.weight_kg(), 2.5, 1e-6, "coat and pack")
	var data := _eq.to_save()
	check_eq(data.keys().size(), 7, "every slot saved")
	check(data["head"] == null, "empty slot is null")
	var lookup := func(id: StringName) -> ItemDef: return {&"coat": _coat, &"pack": _pack}.get(id)
	var back := Equipment.new()
	data["feet"] = {"id": "nothing", "n": 1}
	data["head"] = data["outer"].duplicate()  # a coat saved in the wrong slot
	back.load_save(data, lookup)
	check(back.worn[&"outer"].def == _coat and back.worn[&"back"].variant == 2, "restored")
	check(back.worn[&"feet"] == null, "unknown item dropped")
	check(back.worn[&"head"] == null, "an item in the wrong slot is dropped")


func test_warmth_wet_gain_and_feet() -> void:
	check_eq(_eq.warmth_c(), 0.0, "nothing worn")
	check_eq(_eq.wet_gain_mult(), 1.0, "no outer garment")
	check(not _eq.feet_covered(), "bare feet")
	var hat := _worn("cap", "clothing", "head")
	hat.effect["warmth_c"] = 2.0
	var poncho := _worn("cape", "clothing", "outer")
	poncho.effect["warmth_c"] = 1.0
	poncho.effect["wet_gain_mult"] = 0.3
	_eq.equip(ItemStack.of(hat))
	_eq.equip(ItemStack.of(poncho))
	_eq.equip(ItemStack.of(_worn("shoe", "clothing", "feet")))
	check_near(_eq.warmth_c(), 3.0, 1e-6, "summed; a garment without warmth adds 0")
	check_near(_eq.wet_gain_mult(), 0.3, 1e-6, "outer garment")
	check(_eq.feet_covered(), "feet covered")
	_eq.unequip(&"outer")
	_eq.equip(ItemStack.of(_worn("cloak", "clothing", "outer")))
	check_eq(_eq.wet_gain_mult(), 1.0, "outer garment without the field")
