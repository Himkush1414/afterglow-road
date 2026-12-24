extends TestCase
## The crafting column (15 §3): rows, counts, filter, holding to make.

const RULES := preload("res://src/tests/test_crafting.gd")

var _inv: Inventory
var _craft: Crafting
var _defs := {}
var _ui: CraftColumn
var _made: Array[StringName] = []


func before_each() -> void:
	for d: ItemDef in [RULES._def("fiber", 20), RULES._def("rope", 5), RULES._def("log", 5)]:
		_defs[d.id] = d
	_inv = Inventory.new()
	check(_inv.setup(ContentDB.tuning("inventory")), ", ".join(_inv.errors))
	_craft = Crafting.new()
	var list: Array[RecipeDef] = [
		RULES._recipe("r_rope", ["rope", 1], [[{"item": "fiber", "qty": 3}]], ["start"]),
		RULES._recipe(
			"r_log",
			["log", 1],
			[[{"item": "rope", "qty": 1}, {"item": "fiber", "qty": 9}]],
			["item:rope"],
			{"tool_class": ["chop"]}
		),
	]
	_craft.setup(list, _inv)
	_ui = CraftColumn.new(StyleBoxFlat.new(), StyleBoxFlat.new())
	_ui.item_of = func(id: StringName) -> ItemDef: return _defs.get(id)
	tree.root.add_child(_ui)
	_ui.set_process(false)
	_made.clear()
	_ui.made.connect(func(r: RecipeDef, _left: Array[ItemStack]) -> void: _made.append(r.id))
	_inv.changed.connect(_ui.refresh)
	_ui.follow(_craft)


func after_each() -> void:
	_ui.free()
	_craft = null


func _give(id: String, n: int) -> void:
	_inv.take(ItemStack.of(_defs[StringName(id)], n))


func test_rows_show_what_is_there_and_missing() -> void:
	check_eq(_ui.rows.keys(), [&"r_rope"], "one known recipe")
	_give("fiber", 2)
	var w: Dictionary = _ui.rows[&"r_rope"]
	var chip := (w.inputs as Control).get_child(0) as Button
	check("2/3" in chip.text, chip.text)
	check_eq(chip.get_theme_color(&"font_color"), CraftColumn.MISSING, "red while missing")
	check((w.make as Button).disabled, "not possible")
	_give("fiber", 2)
	check("4/3" in chip.text, chip.text)
	check(not (w.make as Button).disabled, "possible")


func test_holding_makes_and_letting_go_does_not() -> void:
	_give("fiber", 7)
	var make := _ui.rows[&"r_rope"].make as Button
	make.button_down.emit()
	_ui.advance(0.6)
	check_near((_ui.rows[&"r_rope"].bar as ProgressBar).value, 0.6, 1e-4, "the bar fills")
	make.button_up.emit()
	_ui.advance(0.6)
	check_eq([_made.size(), _inv.count_of(&"fiber")], [0, 7], "let go early: nothing lost")
	make.button_down.emit()
	for i in 40:
		_ui.advance(0.1)
	check_eq([_made.size(), _inv.count_of(&"fiber")], [2, 1], "two while it lasts, then it stops")
	check(_ui.making == null)


func test_a_new_recipe_has_a_mark_until_touched_and_names_its_tool() -> void:
	_give("rope", 1)
	var w: Dictionary = _ui.rows[&"r_log"]
	check((w.dot as Label).visible, "new")
	check((w.tool as Label).visible, "needs a tool")
	(w.make as Button).button_down.emit()
	check(not (w.dot as Label).visible, "looked at")
	check(_ui.making == null, "not made without the tool")


func test_the_filter_hides_what_cannot_be_made() -> void:
	_give("rope", 1)
	_ui.show_only_possible(true)
	check(not (_ui.rows[&"r_rope"].row as Control).visible)
	_give("fiber", 3)
	check((_ui.rows[&"r_rope"].row as Control).visible, "possible again")


func test_the_bag_shows_it_beside_or_behind_a_tab() -> void:
	var bag := InventoryUi.new()
	tree.root.add_child(bag)
	bag.follow(_inv)
	check(not bag.craft.visible, "no recipes: no column")
	bag.follow_crafting(_craft)
	check(bag.craft.visible, "beside the bag on a desktop")
	bag.set_phone(true)
	check(not bag.craft.visible, "behind its tab")
	(bag.tab_buttons[&"make"] as Button).pressed.emit()
	check(bag.craft.visible and not bag.grid.visible and not bag.gear.visible)
	check(bag.belt_row.visible, "the belt stays")
	bag.free()


func test_buildings_have_a_list_of_their_own() -> void:
	check(not _ui.build_button.visible, "nothing to build yet")
	var def := PieceDef.new()
	def.id = &"wall"
	def.slot = &"edge"
	def.cost = [[{"item": "log", "qty": 1}]]
	var wall := RecipeDef.for_piece(def)
	def.slot = &"free"
	check_eq([wall.station, RecipeDef.for_piece(def).station], [RecipeDef.BUILDING, &"hand"])
	_craft.setup([wall, RULES._recipe("r_rope", ["rope", 1], [], ["start"])], _inv)
	_give("log", 1)
	_ui.refresh()
	check(_ui.build_button.visible, "known now")
	check_eq(_ui.rows.keys(), [&"r_rope"], "not among what hands make")
	_ui.build_button.pressed.emit()
	check_eq(_ui.rows.keys(), [&"piece_wall"])
	_ui.build_button.pressed.emit()
	check_eq([_ui.station, _ui.rows.keys()], [&"hand", [&"r_rope"]], "and back")
