extends TestCase
## Using things (ItemUse): each item of the content is used in the way its data
## says, by the player with real hands and a real bag.

const BELT := preload("res://src/tests/test_player_belt.gd")

var _root: Node3D
var _p: Player


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)


func after_each() -> void:
	InputRouter.placing = false
	_root.free()


func _ready_player() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return false
	_p = Player.new()
	_p.reads_input = false
	_root.add_child(_p)
	return check(_p.setup(Appearance.default_of(cust), cust), ", ".join(_p.errors))


func _empty() -> void:
	if _p.placing():
		_p.cancel_placement()
	if _p.held_stack != null:
		_p.release_held()
	_p.inventory.slots.fill(null)


func test_every_item_of_the_content_can_be_used() -> void:
	if not _ready_player():
		return
	var bag := _p.inventory
	var at := bag.belt_slots  # the first place that is not on the belt
	var drinks := [0]
	_p.drank.connect(func(_t: float, _i: float) -> void: drinks[0] += 1)
	var calls: Array[String] = []
	_p.called.connect(func(what: String, _reach_m: float) -> void: calls.append(what))
	for id: String in ContentDB.ids("items"):
		var d := ContentDB.item(StringName(id))
		var way := ItemUse.kind(d)
		check(way in ItemUse.ALL, "%s has a way" % id)
		_empty()
		var s := ItemStack.of(d, 1, _p.clock_now.call())
		bag.slots[at] = s
		match way:
			ItemUse.DRINK:
				check(ItemUse.use(_p, at) and _p.held_stack == s, "%s: empty, into the hand" % id)
				_empty()
				bag.slots[at] = s
				WaterRules.fill(s, true)
			ItemUse.HONE:
				check(not ItemUse.use(_p, at), "%s: nothing is blunt" % id)
				var axe := ItemStack.of(ContentDB.item(_blunt_tool()))
				axe.dur = 1
				bag.slots[at + 1] = axe
			ItemUse.AMMO:
				check(not ItemUse.use(_p, at), "%s: nothing to shoot it with" % id)
				bag.slots[at + 1] = ItemStack.of(ContentDB.item(_shooter_of(d)))
		var drunk: int = drinks[0]
		check(ItemUse.use(_p, at), "%s is used (%s)" % [id, way])
		match way:
			ItemUse.EAT, ItemUse.HEAL:
				check(bag.slots[at] == null, "%s is used up" % id)
			ItemUse.DRINK:
				check_eq(drinks[0], drunk + 1, "%s: drank" % id)
			ItemUse.CALL:
				check(id in calls, "%s is heard" % id)
			ItemUse.WEAR:
				check(_p.equipment.worn[Equipment.slot_of(d)].def == d, "%s is worn" % id)
			ItemUse.HONE:
				check((bag.slots[at + 1] as ItemStack).dur > 1, "%s sharpens" % id)
			ItemUse.AMMO:
				check(ItemUse.kind(_p.held_stack.def) == ItemUse.SHOOT, "%s: bow in hand" % id)
			_:
				var flame := StringName(_p.torch_rules.struck(d))  # a box gives a match
				var held := d.id if flame == &"" else flame
				check(_p.held_stack != null and _p.held_stack.def.id == held, "%s in the hand" % id)
				check(_p.held_slot < bag.belt_slots, "%s on the belt" % id)
				check_eq(_p.placing(), way == ItemUse.PLACE, "%s: a place is chosen" % id)


func _blunt_tool() -> StringName:
	for id: String in ContentDB.ids("items"):
		var t := ContentDB.item(StringName(id)).tool
		if t != null and String(t.tool_class) in ToolCare.numbers().get("classes", []):
			return StringName(id)
	return &""


func _shooter_of(ammo: ItemDef) -> StringName:
	for id: String in ContentDB.ids("items"):
		var bag := Inventory.new()
		bag.slots.assign([ItemStack.of(ContentDB.item(StringName(id)))])
		if ItemUse.shooter_slot(bag, ammo) == 0:
			return StringName(id)
	return &""


func test_from_a_full_belt_it_changes_places_with_what_is_held() -> void:
	if not _ready_player():
		return
	_empty()
	var bag := _p.inventory
	for i in bag.belt_slots:
		bag.slots[i] = ItemStack.of(BELT._def("axe", 1, "tool_1h"))
	_p.select_belt(2)
	var out: ItemStack = bag.slots[2]
	var stick := ItemStack.of(BELT._def("stick", 20, "small_1h"), 5)
	bag.slots[bag.belt_slots] = stick
	check(ItemUse.take_in_hand(_p, bag.belt_slots), "taken")
	check(_p.held_stack == stick and _p.held_slot == 2, "in the hand, in the same place")
	check(bag.slots[bag.belt_slots] == out, "the axe went into the bag")
	check(ItemUse.take_in_hand(_p, 2) and _p.held_stack == stick, "it stays in the hand")
	check(not ItemUse.take_in_hand(_p, bag.belt_slots + 1), "nothing there")


func test_spoiled_food_is_not_eaten() -> void:
	if not _ready_player():
		return
	_empty()
	for id: String in ContentDB.ids("items"):
		var d := ContentDB.item(StringName(id))
		if not ItemStack.is_perishable(d):
			continue
		_p.clock_now = func() -> float: return 60.0 * 24.0 * 365.0
		_p.inventory.slots[0] = ItemStack.of(d, 1, 0.0)
		check_eq(ItemUse.hindrance(_p, 0), "book.no.spoiled", id)
		check(not ItemUse.use(_p, 0) and _p.inventory.slots[0] != null, "%s stays" % id)
		return
