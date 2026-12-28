extends TestCase
## The journal book: bending pages, the printed contents (vitals, then the
## bag's items by kind), turning, and the paused panel state.

var _ui: BookUi
var _items: Array = []


func before_each() -> void:
	_ui = BookUi.new()
	tree.root.add_child(_ui)
	_ui.size = Vector2(1280.0, 720.0)
	_items = []
	_ui.setup(_facts, true)


func after_each() -> void:
	_ui.free()
	UiState.reset()
	tree.paused = false


func _facts() -> Dictionary:
	return {
		"heading": "Book",
		"vitals": {"health": 1.0, "stamina": 0.5, "thirst": 0.1},
		"lines": ["Day 2"],
		"items": _items,
	}


static func _stack(key: String, n: int) -> ItemStack:
	var s := ItemStack.new()
	s.def = ItemDef.new()
	s.def.name_key = key
	s.n = n
	return s


func test_a_page_bends_and_keeps_its_length() -> void:
	for at: float in [0.0, 0.3, 0.5, 0.8, 1.0]:
		var line := BookPage.outline(at, 1.0, 24)
		var length := 0.0
		for i in 24:
			length += line[i].distance_to(line[i + 1])
		check_near(length, 1.0, 1e-4, "paper does not stretch at %.1f" % at)
	var flat := BookPage.outline(0.0, 1.0, 24)
	check(flat[6].y > 0.05 and flat[6].y > flat[24].y, "arched near the spine")
	check(flat[24].x > 0.9, "lies on the right")
	var over := BookPage.outline(1.0, 1.0, 24)
	check_near(over[24].x, -flat[24].x, 1e-4, "lies mirrored on the left")
	var half := BookPage.outline(0.5, 1.0, 24)
	check(half[24].y > 0.4, "stands up halfway")


func test_the_pages_tell_vitals_and_items() -> void:
	_items = [_stack("item.log", 3), null, _stack("item.axe", 1), _stack("item.log", 2)]
	var pages := BookUi.contents(_facts())
	check_eq(pages.size(), 2, "one page each")
	check_eq(pages[0].rows[1], {"name": tr("vital.stamina"), "share": 0.5}, "stamina")
	check_eq(pages[0].rows[-1], {"name": "Day 2"}, "plain lines last")
	check_eq(pages[1].rows.size(), 2, "one row per kind")
	check_eq(pages[1].rows[0].count, 5, "counts of all stacks together")
	for p in pages:
		p.free()


func test_an_empty_bag_says_so() -> void:
	var pages := BookUi.contents(_facts())
	check_eq(pages[1].rows, [{"name": tr("journal.empty")}] as Array[Dictionary], "one line")
	for p in pages:
		p.free()


func test_open_turn_and_close() -> void:
	for i in BookText.ROWS * 2 + 1:
		_items.append(_stack("kind %d" % i, i + 1))
	InputRouter.intent.emit(&"journal", &"tap")
	check(_ui.visible and tree.paused, "open and paused")
	check_eq(UiState.panel, BookUi.KIND, "panel state")
	check_eq(_ui.pages.size(), 4, "vitals and three pages of items")
	check(not _ui.turn(-1), "nothing before the first page")
	_ui._tween.custom_step(BookUi.OPEN_S + 0.1)
	check(_ui.turn(1), "turns forward")
	check_eq(_ui.spread, 1, "the second spread")
	check(not _ui.turn(-1), "one sheet at a time")
	_ui._tween.custom_step(BookUi.TURN_S + 0.1)
	check(not _ui.turn(1), "nothing after the last page")
	check(_ui.turn(-1), "and back")
	_ui._tween.custom_step(BookUi.TURN_S + 0.1)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_DPAD_RIGHT
	pad.pressed = true
	_ui._unhandled_input(pad)
	check_eq(_ui.spread, 1, "the gamepad's right turns forward")
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.visible and not tree.paused, "closed")
	check(UiState.playing(), "playing again")
	InputRouter.intent.emit(&"journal", &"tap")
	check(_ui.visible, "opens again")
	check_eq(_ui.spread, 0, "at the first page")
	InputRouter.intent.emit(&"journal", &"tap")
	check(not _ui.visible, "the same key closes it")


func test_recipes_have_chapters_and_what_is_unknown_is_only_counted() -> void:
	var c := Crafting.new()
	var list: Array[RecipeDef] = []
	for id: String in ContentDB.ids("recipes"):
		list.append(ContentDB.recipe(StringName(id)))
	var bag := Inventory.new()
	c.setup(list, bag)
	check_eq(BookRecipes.unknown(c), list.size() - c.known.size())
	var rows := 0
	for chapter in BookRecipes.chapters(c):
		rows += (chapter.rows as Array).size()
		for r: Dictionary in chapter.rows:
			check(r.name != "" and r.note != "", "says what it takes")
	check_eq(rows, c.known.size(), "every known one once")
	var facts := _facts()
	facts["crafting"] = c
	var pages := BookUi.contents(facts)
	check(pages.size() > 2 or c.known.is_empty(), "after the bag")
	for p in pages:
		check(p.rows.size() <= BookText.ROWS, "fits its page")
		p.free()


func test_leafing_goes_from_chapter_to_chapter() -> void:
	for i in BookText.ROWS * 5:
		_items.append(_stack("kind %d" % i, 1))
	_ui.open()
	_ui._tween.custom_step(BookUi.OPEN_S + 0.1)
	check_eq(_ui.starts, [0, 1], "the first page and the bag")
	_ui.spread = 2
	check(_ui.leaf_to(-1), "back to where a chapter begins")
	check_eq(_ui.spread, 0)
	check(not _ui.leaf_to(1), "no chapter begins later")
