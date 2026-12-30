extends TestCase
## The book: bending pages and the pointer on them, opening at the bag, the
## building pieces or where it was, chapters with everything of the content,
## the page about one thing with its needs, reasons and buttons, and using.

const DESK := Vector2(1600.0, 900.0)

var _ui: BookUi
var _inv: Inventory
var _worn: Equipment
var _craft: Crafting
var _used: Array[int] = []


func before_each() -> void:
	if Game.current != null:  # an earlier test's game: its book would answer the keys too
		await App.show_title()
	_ui = BookUi.new()
	tree.root.add_child(_ui)
	_ui.size = DESK
	_inv = Inventory.new()
	check(_inv.setup(ContentDB.tuning("inventory")), ", ".join(_inv.errors))
	_worn = Equipment.new()
	_craft = Crafting.new()
	var list: Array[RecipeDef] = []
	for id: String in ContentDB.ids("recipes"):
		list.append(ContentDB.recipe(StringName(id)))
	for p in Camp.known():
		list.append(RecipeDef.for_piece(p))
	_craft.setup(list, _inv)
	_ui.bag.follow(_inv, _worn)
	_ui.follow(_craft, func() -> float: return 0.0)
	_used.clear()
	_ui.use_slot = func(i: int) -> bool:
		_used.append(i)
		return true
	_ui.setup(
		func() -> Dictionary: return {"heading": "Me", "vitals": {"rest": 0.1}, "lines": ["x"]},
		true
	)


func after_each() -> void:
	_ui.free()
	UiState.reset()
	tree.paused = false


func _finish_turning() -> void:
	if _ui._tween != null and _ui._tween.is_valid():
		_ui._tween.custom_step(BookUi.OPEN_S + BookUi.TURN_S)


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


func test_the_pointer_finds_its_place_on_the_bent_paper() -> void:
	var sheet := BookPage.new()
	sheet.setup(1.0, 1.4, 24, null, null)
	for at: float in [0.0, 1.0]:
		sheet.turn = at
		var line := BookPage.outline(at, 1.0, 24)
		var over := Vector3(line[6].x, 3.0, 0.35)
		var uv: Variant = sheet.hit(over, Vector3.DOWN)
		if check(uv != null, "above the paper"):
			check_near(uv.x, 0.25 if at == 0.0 else 0.75, 1e-3, "a quarter from the spine")
			check_near(uv.y, 0.75, 1e-3, "below the middle")
		check(sheet.hit(Vector3(5.0, 3.0, 0.0), Vector3.DOWN) == null, "beside it")
		check(sheet.hit(over, Vector3.UP) == null, "looking away")
	sheet.free()


func test_the_keys_open_and_close_it() -> void:
	for keys: Array in [
		[&"inventory", &"press", &"bag"],
		[&"build", &"press", &"home"],
		[&"journal", &"tap", &"home"],
	]:
		InputRouter.intent.emit(keys[0], keys[1])
		check(_ui.visible and tree.paused, "%s opens" % keys[0])
		check_eq(UiState.panel, BookUi.KIND, "panel state")
		check_eq(_ui.chapter, keys[2], "at its chapter")
		InputRouter.intent.emit(keys[0], keys[1])
		check(not _ui.visible and not tree.paused and UiState.playing(), "%s closes" % keys[0])
	InputRouter.intent.emit(&"inventory", &"press")
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.visible, "back closes it")
	UiState.set_mode(UiState.Mode.MENU)
	InputRouter.intent.emit(&"inventory", &"press")
	check(not _ui.visible, "not over the menu")


func test_back_closes_the_split_slider_first() -> void:
	_inv.slots[0] = ItemStack.of(ContentDB.item(StringName(_stacking())), 4)
	_ui.open(&"bag")
	_ui.bag.begin_split(0)
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.bag.split_box.visible and _ui.visible, "only the slider")
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.visible and _ui.bag.selected == -1, "then the book")


func _stacking() -> String:
	for id: String in ContentDB.ids("items"):
		if ItemStack.stackable(ContentDB.item(StringName(id))):
			return id
	return ""


func test_every_thing_is_in_one_chapter_and_its_page_is_complete() -> void:
	_ui.open(&"tools")
	var told := 0
	for t in _ui.things:
		check(t.chapter() in BookThing.CHAPTERS, "%s has a chapter" % t.id)
		check(t.title() != "" and not t.title().begins_with("item."), "%s has a name" % t.id)
		check(not t.steps().is_empty(), "%s: how it is used" % t.id)
		for step in t.steps():
			check(not step.contains("{"), "%s: %s" % [t.id, step])
		_ui.page.show_thing(t)
		told += 1
		var b: Dictionary = _ui.page.buttons
		check(b.has(&"use") or b.has(&"make"), "%s has a button" % t.id)
		var need := _ui.page.area.get_combined_minimum_size().y
		check(need <= BookText.SIZE.y - 2.0 * Paper.TOP, "%s fits on its page: %d" % [t.id, need])
	var seen := {}
	for chapter in BookThing.CHAPTERS:
		for t in _ui.things:
			if t.chapter() == chapter:
				seen[t] = true
	check_eq(seen.size(), told, "each once")
	for id: String in ContentDB.ids("items"):
		check(_ui._by.has(StringName(id)), "%s is in the book" % id)


func test_making_from_the_page() -> void:
	var r := _simple()
	if r == null:
		return
	_ui.open(&"stuff")
	_ui.tell(r.output)
	_ui.page.start(1)
	check(_ui.page.said.text != "" and _ui.maker.making == null, "says what is missing")
	for options: Array in r.inputs:
		_inv.take(
			ItemStack.of(ContentDB.item(StringName(options[0].item)), int(options[0].qty)), true
		)
	_ui._process(0.0)
	(_ui.page.buttons[&"make"] as Button).pressed.emit()
	check(_ui.maker.making != null, "one press starts it")
	_ui._process(r.time + 0.1)
	check(_inv.count_of(r.output) >= r.qty, "made")
	check(_ui.page.said.text != "", "and says so")
	(_ui.page.buttons[&"use"] as Button).pressed.emit()
	check_eq(_used.size(), 1, "used")
	check(not _ui.visible, "with the book shut: it goes to the hand")


## A recipe of the hand that is known from the start and gives something for the
## hand.
func _simple() -> RecipeDef:
	for r in _craft.listed():
		var d := ContentDB.item(r.output)
		if d != null and r.tool_classes.is_empty() and not r.inputs.is_empty():
			if not ItemUse.kind(d) in ItemUse.IN_THE_BAG:
				return r
	return null


func test_a_button_without_use_says_why() -> void:
	for t in _ui.things:
		if t.item == null or ItemUse.kind(t.item) != ItemUse.EAT:
			continue
		_ui.open(&"food")
		_ui.tell(t.id)
		(_ui.page.buttons[&"use"] as Button).pressed.emit()
		check(_ui.page.said.text != "", "none there yet")
		_inv.slots[0] = ItemStack.of(t.item, 1)
		_inv.changed.emit()
		_ui._process(0.0)
		(_ui.page.buttons[&"use"] as Button).pressed.emit()
		check(_ui.visible and _used.size() == 1, "eaten with the book open")
		return


func test_a_material_leads_to_its_own_page_and_back() -> void:
	_ui.open(&"tools")
	for t in _ui.things:
		if not t.recipes.is_empty() and not t.recipes[0].inputs.is_empty():
			var need := StringName(str(t.recipes[0].inputs[0][0].item))
			_ui.tell(t.id)
			_ui.page.wanted.emit(need)
			check_eq(_ui.page.thing.id, need, "the material")
			check(_ui.tell_before(), "goes back")
			check_eq(_ui.page.thing.id, t.id, "the thing before")
			return


func test_pages_turn_through_all_chapters() -> void:
	_ui.open(&"bag")
	_finish_turning()
	check(not _ui.turn(-1), "nothing before the bag")
	var turns := 0
	while _ui.turn(1) and turns < 60:
		_finish_turning()
		turns += 1
	check_eq(_ui.chapter, &"me", "up to the last chapter")
	check(turns >= BookUi.CHAPTERS.size() - 1, "through all of them")
	check(_ui.prints[0].visible and _ui.prints[0].heading == "Me", "how the player is")
	check(_ui.turn(-1), "and back")


func test_with_everything_free_a_thing_is_given_and_used() -> void:
	var list := PlayerCrafting.every_item(_craft.all())
	_craft = Crafting.new()
	_craft.setup(list, _inv)
	_craft.free = true
	_ui.follow(_craft, func() -> float: return 0.0)
	_ui.open(&"tools")
	for t in _ui.things:
		check(t.known(_craft), "%s is known" % t.id)
		if t.item != null:
			check(not t.recipes.is_empty(), "%s can be given" % t.id)
	var tool: BookThing = _ui.grid.things[0]
	_ui.tell(tool.id)
	(_ui.page.buttons[&"use"] as Button).pressed.emit()
	check_eq(_inv.count_of(tool.id), 1, "given")
	check_eq(_used.size(), 1, "and used at once")


func test_what_is_worn_can_be_taken_off() -> void:
	for t in _ui.things:
		if t.item == null or Equipment.slot_of(t.item) == &"":
			continue
		var taken: Array[StringName] = []
		_ui.bag.register_action(&"unequip", func(at: StringName) -> void: taken.append(at))
		_worn.equip(ItemStack.of(t.item))
		_ui.open(&"bag")
		_ui.bag.press_worn(Equipment.slot_of(t.item))
		check(_ui.page.thing == t, "its page")
		(_ui.page.buttons[&"unequip"] as Button).pressed.emit()
		check_eq(taken, [Equipment.slot_of(t.item)] as Array[StringName], "taken off")
		return
