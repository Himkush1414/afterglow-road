extends TestCase
## ToolCare: a whetstone gives a worn blade some of its uses back.

const CFG := {"classes": ["chop"], "share": 0.3}

var _bag: Inventory
var _told: Array[String] = []


static func _tool(id: StringName, tool_class: StringName, uses: int) -> ItemStack:
	var d := ItemDef.new()
	d.id = id
	d.name_key = "item." + id
	d.stack = 1
	d.tool = ItemDef.Tool.new()
	d.tool.tool_class = tool_class
	d.tool.durability = uses
	return ItemStack.of(d)


func _tell(key: String, _args: Dictionary) -> void:
	_told.append(key)


func before_each() -> void:
	_bag = Inventory.new()
	check(_bag.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), ", ".join(_bag.errors))
	_told.clear()


func test_only_a_worn_blade_is_dull() -> void:
	var axe := _tool(&"axe", &"chop", 100)
	check(not ToolCare.is_dull(axe, CFG), "a new one")
	axe.dur = 40
	check(ToolCare.is_dull(axe, CFG), "a worn one")
	check(not ToolCare.is_dull(axe, {}), "nothing without numbers")
	var rod := _tool(&"rod", &"fish", 60)
	rod.dur = 3
	check(not ToolCare.is_dull(rod, CFG), "no blade")
	check(not ToolCare.is_dull(null, CFG), "nothing")


func test_a_stone_sharpens_and_wears_away() -> void:
	var axe := _tool(&"axe", &"chop", 100)
	axe.dur = 50
	_bag.slots[0] = axe
	check(not ToolCare.sharpen(_bag, 0, CFG, _tell), "no stone")
	_bag.slots[3] = _tool(&"stone", ToolCare.STONE, 5)
	_bag.slots[4] = _tool(&"stone", ToolCare.STONE, 5)
	(_bag.slots[4] as ItemStack).dur = 1
	check_eq(ToolCare.stone_slot(_bag), 4, "the most used one first")
	check(ToolCare.sharpen(_bag, 0, CFG, _tell), "sharpened")
	check_eq(axe.dur, 80, "30 of 100 uses back")
	check(_bag.slots[4] == null, "the last use of a stone")
	check_eq(_told, ["msg.sharpened", "msg.stone_used_up"] as Array[String], "said")
	check(ToolCare.sharpen(_bag, 0, CFG, _tell), "with the next one")
	check_eq(axe.dur, 100, "never better than new")
	check_eq((_bag.slots[3] as ItemStack).dur, 4, "one use")
	check(not ToolCare.sharpen(_bag, 0, CFG, _tell), "sharp already")


func test_the_bag_offers_it_with_a_stone() -> void:
	var cfg := ToolCare.numbers()
	var classes: Array = cfg.get("classes", [])
	if classes.is_empty():
		return  # content without whetstones
	var ui := InventoryUi.new()
	tree.root.add_child(ui)
	ui.follow(_bag)
	ui.register_action(&"sharpen", func(_i: int) -> void: pass)
	var axe := _tool(&"axe", StringName(str(classes[0])), 100)
	axe.dur = 50
	_bag.slots[0] = axe
	check(not &"sharpen" in ui.shown_actions(0), "no stone")
	_bag.slots[1] = _tool(&"stone", ToolCare.STONE, 5)
	check(&"sharpen" in ui.shown_actions(0), "with a stone")
	axe.dur = 100
	check(not &"sharpen" in ui.shown_actions(0), "sharp")
	ui.free()
