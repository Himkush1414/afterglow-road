extends TestCase
## Container panel (12 §5, 18 §6, Q-164): opening rolls once, moving both
## ways with a partial fit, Take all, Store same, closing by back and by
## the inventory intent without opening the bag panel.

const EQ := preload("res://src/tests/test_equipment.gd")

var _stone := EQ._worn("stone", "resource", "", 1.0)
var _stick := EQ._worn("stick", "resource", "", 0.2)
var _inv: Inventory
var _box: ItemContainer
var _ui: ContainerUi


func before_each() -> void:
	if Game.current != null:
		await App.show_title()
	_stone.stack = 5
	_stick.stack = 10
	_inv = Inventory.new()
	check(_inv.setup({"base_slots": 8, "belt_slots": 6, "base_kg": 12}), ", ".join(_inv.errors))
	_box = ItemContainer.new()
	_box.setup(42, 4, &"t")
	_ui = ContainerUi.new()
	_ui.item_of = func(id: StringName) -> ItemDef: return _stone if id == &"stone" else null
	_ui.table_of = func(_id: StringName) -> LootTable:
		var e := [{"item": "stone", "weight": 1, "min": 3, "max": 3}]
		return LootTable.from_dict({"id": "t", "rolls": 1, "entries": e})
	tree.root.add_child(_ui)


func after_each() -> void:
	if is_instance_valid(_ui):
		_ui.free()
	UiState.reset()
	tree.paused = false


func test_open_rolls_once_and_shows_both_sides() -> void:
	_ui.open_for(_box, _inv)
	check(_ui.visible and tree.paused, "open and paused")
	check_eq(UiState.panel, ContainerUi.KIND)
	check_eq(_ui.left_buttons.size(), 4, "container slots")
	check_eq(_ui.right_buttons.size(), 8, "belt and bag")
	check_eq(_ui.right_belt.get_child_count(), 6, "belt row")
	check_eq(_box.items.count_of(&"stone"), 3, "loot rolled")
	check(_ui.left_buttons[0].text.ends_with("×3"), "shown")
	_ui.close()
	_box.items.remove(0)
	_ui.open_for(_box, _inv)
	check_eq(_box.items.count_of(&"stone"), 0, "no second roll")


func test_both_panes_show_item_icons() -> void:
	var path := "user://tests/container_ui_icon.res"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	check_eq(ResourceSaver.save(ImageTexture.create_from_image(image), path), OK, "icon saved")
	_stone.icon = path
	_ui.open_for(_box, _inv)
	check(_ui.left_buttons[0].icon != null, "container pane")
	check_eq(_ui.left_buttons[0].text, "×3", "icon and count")
	_ui.move_from_container(0)
	check(
		_ui.right_buttons[6].icon != null and _ui.left_buttons[0].icon == null,
		"bag pane; emptied slot cleared"
	)
	_stone.icon = ""
	DirAccess.remove_absolute(path)


func test_moves_both_ways_with_a_partial_fit() -> void:
	_ui.open_for(_box, _inv)
	_ui.move_from_container(0)
	check_eq(_inv.count_of(&"stone"), 3, "moved into the bag")
	check(_box.items.slots[0] == null, "container slot emptied")
	check(_ui.right_buttons[6].text.ends_with("×3"), "the bag side refreshes")
	for i in 8:
		if _inv.slots[i] == null:
			_inv.slots[i] = ItemStack.of(_stick)
	_inv.slots[6] = ItemStack.of(_stone, 5)  # full
	_inv.slots[7] = ItemStack.of(_stone, 4)  # room for 1
	_box.items.slots[1] = ItemStack.of(_stone, 3)
	_ui.move_from_container(1)
	check_eq(_box.items.slots[1].n, 2, "only what fits moved: 2 stay")
	check_eq(_inv.slots[7].n, 5, "the bag stack is full")
	_ui.move_from_bag(6)
	check(_inv.slots[6] == null, "back the other way, all of it")
	check_eq(_box.items.count_of(&"stone"), 7, "2 + 5 in the container")


func test_take_all_and_store_same() -> void:
	_ui.open_for(_box, _inv)
	_box.items.remove(0)  # the rolled stones
	_box.items.slots[1] = ItemStack.of(_stick, 4)
	_ui.take_all()
	check(_box.items.slots.all(func(x: Variant) -> bool: return x == null), "container emptied")
	check_eq(_inv.count_of(&"stick"), 4, "all in the bag")
	_box.items.slots[0] = ItemStack.of(_stick, 1)
	_inv.slots[0] = ItemStack.of(_stick, 2)  # on the belt: stays
	_inv.slots[7] = ItemStack.of(_stone, 1)  # not in the container: stays
	_ui.store_same()
	check_eq(_box.items.count_of(&"stick"), 5, "bag sticks stored with the same item")
	check_eq(_inv.slots[0].n, 2, "the belt is not touched")
	check(_inv.slots[7] != null and _inv.slots[7].def == _stone, "other items stay")
	check_eq(_ui.take_all_button.text, "inv.take_all", "keyed text")


func test_back_and_inventory_close_without_the_book() -> void:
	var book := BookUi.new()
	tree.root.add_child(book)
	book.bag.follow(_inv, Equipment.new())
	var c := Crafting.new()
	c.setup([] as Array[RecipeDef], _inv)
	book.follow(c, func() -> float: return 0.0)
	for first_ui: Node in [_ui, book]:  # both orders of answering
		tree.root.move_child(first_ui, 0)
		_ui.open_for(_box, _inv)
		InputRouter.intent.emit(&"inventory", &"press")
		await tree.process_frame
		check(not _ui.visible and not book.visible, "the key closes it, the book stays shut")
		check(UiState.playing() and not tree.paused, "play resumes")
	_ui.open_for(_box, _inv)
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.visible, "back closes it")
	book.free()
