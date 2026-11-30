extends TestCase
## Container objects (07 §2.5): the Open prompt, the container from the
## region or its own, the player's open signal on Interact, and the game
## opening the container panel.

const DIR := "user://tests/container_object_saves"


func test_prompt_and_where_the_container_lives() -> void:
	var box := ContainerObject.new()
	box.sid = 501
	box.capacity = 6
	box.name_key = "inv.tab.bag"
	tree.root.add_child(box)
	check_eq(box.interactable.primary_key, "prompt.open", "the Open action")
	check(box.get_meta(Interactable.META) == box.interactable, "focusable")
	var own := box.item_container()
	check(own == box.item_container() and own.sid == 501, "its own outside a region")
	check_eq(own.items.slots.size(), 6, "capacity")
	box.free()
	var region := Region.new(Vector2i(1, 1))
	region.begin_load({})
	while not region.load_step():
		pass
	var inside := ContainerObject.new()
	inside.sid = 502
	inside.capacity = 4
	region.add_child(inside)
	tree.root.add_child(region)
	check(inside.item_container() == region.containers.get(502), "from its region")
	region.free()


func test_interact_opens_the_panel_in_the_game() -> void:
	if Game.current != null:
		await App.show_title()
	SaveGame.saves_dir = DIR
	await App.start_game("slot_1", true)
	var player := Game.current.player
	if player != null:  # content without body scenes (the sample) has no player
		var box := ContainerObject.new()
		box.sid = 503
		box.capacity = 4
		Game.current.add_child(box)
		var opened: Array = []
		player.container_opened.connect(func(c: ItemContainer) -> void: opened.append(c))
		player.interactor.focused = box.interactable
		InputRouter.intent.emit(&"interact", &"tap")
		check_eq(opened, [box.item_container()], "Interact on a container opens it")
		var ui: ContainerUi = Game.current.container_ui
		check(ui.visible and ui.container == box.item_container(), "the panel shows it")
		check(ui.inventory == player.inventory, "with the player's bag")
		InputRouter.intent.emit(&"back", &"press")
		check(not ui.visible, "back closes it")
		player.interactor.focused = null
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
