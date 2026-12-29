extends TestCase
## Fire panel walkthrough (09 §5, §7; 18 §4) in a new game: a fire placed
## where the player looks gets the focus; Interact tapped with tinder in
## hand lays it; Interact held without an igniter opens the panel, paused;
## the bag adds kindling; Light makes one attempt with an igniter in hand;
## back closes the panel and the HUD shows the fire; Smother held to its
## end turns the burning fire to embers (or says it is too big); the
## inventory key closes the panel without opening the bag. Items come from
## the content by fuel class; parts whose content is missing are skipped.

const DIR := "user://tests/fire_walkthrough"

var _counter := 0
var _messages: Array[String] = []


func before_each() -> void:
	_wipe(DIR)
	SaveGame.saves_dir = DIR
	_counter = Ids.counter()
	_messages.clear()


func after_each() -> void:
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	Ids.set_counter(_counter)
	_wipe(DIR)


func test_fire_panel_walkthrough() -> void:
	var kind := _fire_kind()
	var tinder := _fuel(&"T")
	var kindling := _fuel(&"K")
	if kind == "" or tinder == null or kindling == null:
		check(true, "skipped: no fire type with tinder and kindling in the content")
		return
	check_eq(await App.start_game("slot_1", true), OK)
	var game := Game.current
	var p := game.player
	if p == null:
		check(true, "skipped: content has no body scenes")
		return
	var ui := game.fire_panel
	if not check(game.fire_view != null, "the panel words are set up"):
		return
	ui.message.connect(func(key: String, _args: Dictionary) -> void: _messages.append(key))
	var st := game.get_tree()
	await _frames(st, 5)

	# The view comes to rest first: the player looks up while waking.
	var still := 0
	var from := p.cam.global_basis.z
	for i in 1200:
		await st.physics_frame
		still = still + 1 if from.is_equal_approx(p.cam.global_basis.z) else 0
		from = p.cam.global_basis.z
		if still >= 20:
			break
	check(still >= 20, "the view is at rest")

	# A fire on the look ray, low enough for its body to be hit.
	var eye := p.cam.global_position
	var at := eye - p.cam.global_basis.z * 1.5 - Vector3(0.0, 0.3, 0.0)
	var place := game.add_fire(kind, Transform3D(Basis.IDENTITY, at))
	if not check(place != null, "the fire is placed"):
		return
	await _frames(st, 5)
	check(p.interactor.focused == place.interactable, "the player focuses the fire")

	# Tinder in hand: a tap lays it.
	p.inventory.slots[0] = ItemStack.of(tinder, 2)
	p.select_belt(0)
	InputRouter.intent.emit(&"interact", &"tap")
	check(not place.fire.tinder.is_empty(), "the tap laid the tinder")
	check_eq((p.inventory.slots[0] as ItemStack).n, 1, "one piece left the hand")
	check_eq(place.fire.state, FireSource.State.LAID, "the fire is laid")

	# Empty hands: a hold opens the panel.
	p.release_held()
	p.inventory.slots[1] = ItemStack.of(kindling, 2)
	InputRouter.intent.emit(&"interact", &"hold")
	if not check(ui.visible and ui.place == place, "the hold opened the panel on this fire"):
		return
	check(UiState.panel == FirePanel.KIND, "the UI is in the fire panel")
	check(st.paused, "the game is paused")

	# The bag adds kindling.
	ui.bag_buttons[1].pressed.emit()
	check_eq(place.fire.kindling.size(), 1, "kindling added from the bag")
	check_eq((p.inventory.slots[1] as ItemStack).n, 1, "one piece left the bag")

	# An igniter in hand: Light makes one attempt.
	var igniter := _igniter(p)
	if igniter == null:
		check(true, "skipped: no igniter item in the content")
	else:
		p.inventory.slots[2] = ItemStack.of(igniter)
		p.select_belt(2)
		ui.refresh()
		check(not ui.light_button.disabled, "Light is enabled with an igniter")
		ui.light_button.pressed.emit()
		check_eq(place.fire.attempts, 1, "one lighting attempt")

	# Back closes the panel; the game runs again.
	InputRouter.intent.emit(&"back", &"press")
	check(not ui.visible, "back closed the panel")
	check(not st.paused and UiState.playing(), "the game runs again")
	if place.fire.state == FireSource.State.LAID:  # the roll failed
		if place.fire.tinder.is_empty():
			place.fire.add(tinder)  # and took the tinder
		check(place.fire.ignite(game.clock.now_gmin), "lit by hand after a failed roll")
	game.clock.set_now(game.clock.now_gmin + tinder.fuel_gmin + 0.01)
	await _frames(st, 3)
	check_eq(place.fire.state, FireSource.State.BURNING, "the kindling burns")
	var share := FireView.fuel_share(place.fire)
	check_near(game.vitals_hud.fire_fuel, share, 1e-6, "the HUD shows the fire's fuel")

	# Smother held to its end.
	InputRouter.intent.emit(&"interact", &"hold")
	check(ui.visible, "the panel opens again")
	check(not ui.smother_button.disabled, "Smother is enabled on a burning fire")
	var small := place.fire.heat_level() <= int(ContentDB.tuning("fire").smother_max_heat)
	ui.smother_button.button_down.emit()
	var hold := game.fire_view.smother_hold_s()
	var end_ms := Time.get_ticks_msec() + int((hold + 0.5) * 1000.0)
	var halfway := false
	while Time.get_ticks_msec() < end_ms and place.fire.state == FireSource.State.BURNING:
		if not _messages.has("fire.too_big"):
			halfway = halfway or ui.smother_bar.value >= 0.5
			await st.process_frame
		else:
			break
	ui.smother_button.button_up.emit()
	check(halfway, "the hold bar filled while held")
	if small:
		check_eq(place.fire.state, FireSource.State.EMBERS, "smothered to embers")
	else:
		check(_messages.has("fire.too_big"), "too big to smother, and told")

	# The inventory key closes the panel without opening the bag.
	InputRouter.intent.emit(&"inventory", &"press")
	await _frames(st, 2)
	check(not ui.visible, "the inventory key closed the panel")
	check(not game.inventory_ui.visible, "the bag did not open")
	check(UiState.playing() and not st.paused, "back in the game")


func _frames(t: SceneTree, n: int) -> void:
	for i in n:
		await t.physics_frame
		await t.process_frame


## The first fire type that takes tinder and kindling, or "".
func _fire_kind() -> String:
	var types: Dictionary = ContentDB.tuning("fire").get("types", {})
	for k: String in types:
		var classes: Array = types[k].get("classes", [])
		if classes.has("T") and classes.has("K"):
			return k
	return ""


## The first item of fuel class `cls`, or null.
func _fuel(cls: StringName) -> ItemDef:
	for id: Variant in ContentDB.ids("items"):
		var def := ContentDB.item(StringName(str(id)))
		if def != null and def.fuel_gmin > 0.0 and def.fuel_class == cls:
			return def
	return null


## The first igniter item of the player's lighting rules, or null.
func _igniter(p: Player) -> ItemDef:
	for id: Variant in ContentDB.ids("items"):
		var s := str(id)
		if s != p.ignition.flame() and p.ignition.is_igniter(s):
			return ContentDB.item(StringName(s))
	return null


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
