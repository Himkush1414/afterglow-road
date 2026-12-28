extends TestCase
## Crafting (15 §2): learning recipes, options, tools, making, overflow, save.

var _inv: Inventory
var _craft: Crafting
var _defs := {}
var _learned: Array[StringName] = []


static func _def(id: String, stack: int, tool_class := "") -> ItemDef:
	var d := ItemDef.new()
	d.id = id
	d.name_key = "item." + id
	d.category = &"resource" if tool_class == "" else &"tool"
	d.stack = stack
	d.weight_kg = 0.1
	if tool_class != "":
		d.tool = ItemDef.Tool.new()
		d.tool.tool_class = tool_class
		d.tool.durability = 10
	return d


static func _recipe(id: String, out: Array, inputs: Array, unlock: Array, more := {}) -> RecipeDef:
	var d := {
		"id": id,
		"output": out[0],
		"qty": out[1],
		"station": "hand",
		"tool_class": [],
		"inputs": inputs,
		"time": 1,
		"time_unit": "s",
		"unlock": unlock,
		"byproducts": []
	}
	return RecipeDef.from_dict(d.merged(more, true))


func before_each() -> void:
	for d: ItemDef in [
		_def("fiber", 20), _def("rope", 5), _def("log", 5), _def("chip", 20), _def("axe", 1, "chop")
	]:
		_defs[d.id] = d
	_inv = Inventory.new()
	check(_inv.setup(ContentDB.tuning("inventory")), ", ".join(_inv.errors))
	_craft = Crafting.new()
	_learned.clear()
	var list: Array[RecipeDef] = [
		_recipe("r_rope", ["rope", 1], [[{"item": "fiber", "qty": 3}]], ["start"]),
		_recipe(
			"r_axe",
			["axe", 2],
			[[{"item": "log", "qty": 1}, {"item": "chip", "qty": 4}], [{"item": "log", "qty": 1}]],
			["item:log"]
		),
		_recipe(
			"r_chip",
			["chip", 6],
			[[{"item": "log", "qty": 1}]],
			["item:log"],
			{"tool_class": ["chop"], "byproducts": [{"item": "fiber", "qty": 2}]}
		),
		_recipe(
			"r_oven",
			["rope", 2],
			[[{"item": "chip", "qty": 1}]],
			["station:oven"],
			{"station": "oven"}
		),
	]
	_craft.learned.connect(func(r: RecipeDef) -> void: _learned.append(r.id))
	_craft.setup(list, _inv)


func after_each() -> void:
	_craft = null


func _give(id: String, n: int) -> void:
	_inv.take(ItemStack.of(_defs[StringName(id)], n))


func _make(id: String) -> Variant:
	for r in _craft.listed():
		if r.id == StringName(id):
			return _craft.make(r, func(i: StringName) -> ItemDef: return _defs.get(i))
	return null


func test_recipes_are_learned_once_from_items_and_stations() -> void:
	check_eq(_craft.known.keys(), [&"r_rope"], "only the start recipes")
	check(not _craft.is_new(&"r_rope"), "nothing new at the start")
	_give("log", 2)
	check_eq(_learned, [&"r_axe", &"r_chip"] as Array[StringName], "both that need it")
	_inv.take_out(&"log", 2)
	_give("log", 1)
	check_eq(_learned.size(), 2, "told once")
	check(_craft.is_new(&"r_chip"), "new until looked at")
	_craft.looked_at(&"r_chip")
	check(not _craft.is_new(&"r_chip"))
	_craft.used_station(&"oven")
	check_eq(_craft.listed(&"oven").size(), 1, "learned by the station")
	check_eq(_craft.listed().size(), 3, "and not listed by hand")


func test_making_uses_the_inputs() -> void:
	_give("fiber", 7)
	check_eq(_make("r_rope"), [] as Array[ItemStack], "made, nothing left over")
	check_eq([_inv.count_of(&"fiber"), _inv.count_of(&"rope")], [4, 1])
	_make("r_rope")
	check_eq(_make("r_rope"), null, "one fibre is not enough")
	check_eq([_inv.count_of(&"fiber"), _inv.count_of(&"rope")], [1, 2])


func test_one_item_does_not_fill_two_slots() -> void:
	_give("log", 1)
	var r := _craft.listed()[1]
	check(not _craft.can_make(r), "one log for two slots")
	_give("chip", 4)
	check(_craft.can_make(r), "chips take the first slot")
	check_eq(_make("r_axe"), [] as Array[ItemStack])
	check_eq([_inv.count_of(&"log"), _inv.count_of(&"chip")], [0, 0], "both used")
	check_eq(_inv.count_of(&"axe"), 2, "two tools in two slots")


func test_the_player_chooses_between_options() -> void:
	_give("log", 3)
	_give("chip", 8)
	var r := _craft.listed()[1]
	check_eq(((_craft.plan(r)[0] as Array)[0] as Dictionary).item, "log", "the first in the list")
	_craft.cycle(r, 0)
	check_eq(((_craft.plan(r)[0] as Array)[0] as Dictionary).item, "chip", "the chosen one")
	_inv.take_out(&"chip", 8)
	check_eq(((_craft.plan(r)[0] as Array)[0] as Dictionary).item, "log", "what there is")


func test_a_needed_tool_must_be_there_and_is_kept() -> void:
	_give("log", 1)
	check_eq(_make("r_chip"), null, "no tool")
	_give("axe", 1)
	check_eq(_make("r_chip"), [] as Array[ItemStack])
	check_eq(_inv.count_of(&"axe"), 1, "kept")
	check_eq([_inv.count_of(&"chip"), _inv.count_of(&"fiber")], [6, 2], "and the byproduct")


func test_what_finds_no_room_is_returned() -> void:
	_give("fiber", 20)
	for i in _inv.slots.size():
		if _inv.slots[i] == null:
			_inv.slots[i] = ItemStack.of(_defs[&"axe"])
	var left: Array = _make("r_rope")
	check_eq(left.size(), 1, "for the caller to lay down")
	check_eq((left[0] as ItemStack).def.id, &"rope")


func test_known_recipes_are_saved() -> void:
	_give("log", 1)
	_craft.looked_at(&"r_axe")
	var data: Dictionary = JSON.parse_string(JSON.stringify(_craft.to_save()))
	(data.known as Array).append("r_gone")
	var other := Crafting.new()
	var told: Array[StringName] = []
	other.learned.connect(func(r: RecipeDef) -> void: told.append(r.id))
	var empty := Inventory.new()
	empty.setup(ContentDB.tuning("inventory"))
	other.setup(_craft._recipes, empty)
	check_eq(other.load_save(data), PackedStringArray(["r_gone"]), "an unknown id is reported")
	check_eq(other.listed().size(), 3, "all known again")
	check(other.is_new(&"r_chip") and not other.is_new(&"r_axe"), "looked at or not")
	empty.take(ItemStack.of(_defs[&"log"]))
	check(told.is_empty(), "not told again")


func test_free_making_needs_and_uses_nothing() -> void:
	_craft.free = true
	var all := _craft.listed()
	check_eq(all.size(), _craft.all().size(), "everything is listed by hand")
	for r in all:
		check(_craft.can_make(r), "%s without anything" % r.id)
	_inv.take(ItemStack.of(_defs["fiber"], 5), true)
	var item_of := func(id: StringName) -> ItemDef: return _defs.get(id)
	for r in all:
		if r.id == &"r_rope":
			check(_craft.make(r, item_of) != null, "made")
	check_eq(_inv.count_of(&"rope"), 1)
	check_eq(_inv.count_of(&"fiber"), 5, "nothing was used")


func test_every_item_can_be_had_in_explore_mode() -> void:
	var list := PlayerCrafting.every_item([] as Array[RecipeDef])
	check_eq(list.size(), ContentDB.ids("items").size())
	var had := PlayerCrafting.every_item(list)
	check_eq(had.size(), list.size(), "none twice")
