extends TestCase
## Game scene: a new game enters the empty world and is saved at once;
## Continue restores the clock and the ids counter; slot choice.

const DIR := "user://tests/game_saves"

var _counter := 0


func before_each() -> void:
	_wipe(DIR)
	SaveGame.saves_dir = DIR
	_counter = Ids.counter()


func after_each() -> void:
	await App.show_title()
	SaveGame.saves_dir = SaveGame.SAVES_DIR
	Ids.set_counter(_counter)
	_wipe(DIR)


func test_new_game_enters_the_world_and_saves() -> void:
	check_eq(Game.free_slot(), "slot_1")
	check_eq(await App.start_game("slot_1", true), OK)
	check_eq(App.current_path, Game.SCENE)
	var clock := Game.clock_of()
	check(clock != null and clock.is_configured(), "clock ready")
	var start := float(ContentDB.tuning("clock").start_gmin)
	check_near(clock.now_gmin, start, 1.0, "clock at the start time")
	check(SaveGame.has_save("slot_1"), "saved at once")
	var game := Game.current
	check(game.wind.is_configured(), "wind configured")
	check(game.weather.wind == game.wind, "weather drives the wind")
	check(game.wind.world == game.world, "wind reads the world's biomes")
	check(game.rain.is_configured() and game.rain.particles != null, "rain volume built")
	check(game.weather.rain == game.rain and game.rain.wind == game.wind, "rain driven")
	check(game.rain.world == game.world, "rain reads the world's tree cover")
	check(game.lightning.is_configured(), "lightning configured")
	check(game.weather.lightning == game.lightning, "weather drives the lightning")
	await _check_player(game)
	var meta: Dictionary = SaveGame.read_meta("slot_1")
	check_eq([int(meta.day), meta.difficulty], [1, "standard"])
	check_eq(Game.newest_slot(), "slot_1")
	check_eq(Game.free_slot(), "slot_2")


func test_continue_restores_the_saved_state() -> void:
	await App.start_game("slot_2", true)
	Game.clock_of().set_now(5000.0)
	var moved := Vector3.ZERO
	if Game.current.player != null:
		var p := Game.current.player
		moved = p.motor.global_position + Vector3(3.0, 0.0, -2.0)
		moved.y = Game.current.world.height_at(moved.x, moved.z) + 0.05
		p.motor.global_position = moved
		p.cam.yaw = 1.25
		_fill(p.inventory)
		p.select_belt(0)
		for id: String in ContentDB.ids("items"):
			var d: ItemDef = ContentDB.item(StringName(id))
			if Equipment.slot_of(d) != &"" and p.equipment.worn[Equipment.slot_of(d)] == null:
				p.equipment.equip(ItemStack.of(d))
		var last := p.inventory.slots.size() - 1  # past the base size when a bag is worn
		p.inventory.slots[last] = p.inventory.slots[0].duplicate_stack()
		p.vitals.thirst = 12.5
		p.vitals.wetness = 0.3
		p.stamina.value = 40.0
		var ill := str(ContentDB.tuning("effects").illness)
		p.effects.apply(ill, Game.clock_of().now_gmin, 600.0)
		p.effects.roll(0.5)
	var saved_effects: Array = Game.current.player.effects.to_save() if Game.current.player else []
	var saved_items: Array = Game.current.player.inventory.to_save() if Game.current.player else []
	var saved_vitals: Dictionary = (
		Game.current.player.vitals.to_save() if Game.current.player else {}
	)
	var saved_worn: Dictionary = (
		Game.current.player.equipment.to_save() if Game.current.player else {}
	)
	var next_id := Ids.next()
	check_eq(SaveGame.save_slot("slot_2"), OK)
	await App.show_title()
	Ids.set_counter(Ids.FIRST_DYNAMIC)
	check_eq(await App.start_game("slot_2", false), OK)
	check_near(Game.clock_of().now_gmin, 5000.0, 1.0, "clock restored")
	check_eq(Ids.counter(), next_id + 1, "ids counter restored")
	if Game.current.player != null:
		var p := Game.current.player
		check(p.motor.global_position.distance_to(moved) < 0.5, "position restored")
		check_near(p.cam.yaw, 1.25, 1e-4, "view restored")
		check_eq(p.inventory.to_save(), saved_items, "T-12-9: every slot and its state restored")
		check_eq(p.equipment.to_save(), saved_worn, "worn items restored")
		for v: String in saved_vitals:  # a few frames of drain since the load
			check_near(p.vitals.get(v), float(saved_vitals[v]), 0.05, "vital restored: " + v)
		check_near(p.vitals.thirst, 12.5, 0.05, "a changed vital")
		check(p.stamina.value < 100.0, "stamina restored, not full")
		check_eq(p.effects.to_save(), saved_effects, "status effects restored")
		check(not saved_effects.is_empty(), "an effect was running")
		check_eq(p.effects.rolls, 1, "roll counter restored")
		var round_trip: Array = Game.current._save_players()
		Game.current._saved_player = round_trip[0]
		Game.current.spawn_player()
		var exact: Dictionary = (round_trip[0] as Dictionary).vitals
		var now := Game.current.player.vitals.to_save()
		now["stamina"] = Game.current.player.stamina.value
		check_eq(now, exact, "vitals and stamina restored exactly at spawn")
		check(
			saved_worn.values().any(func(x: Variant) -> bool: return x != null), "items were worn"
		)
		var want_held := 0 if saved_items[0] != null else -1
		check_eq(p.held_slot, want_held, "held belt slot restored")
		check(not saved_items.all(func(x: Variant) -> bool: return x == null), "slots were filled")
		# an older save without an inventory still restores its position
		var game := Game.current
		var at := game.world.world_to_map(moved)
		game._saved_player = {"pos": [at.x, at.y, at.z]}
		game.spawn_player()
		check(game.player.motor.global_position.distance_to(moved) < 0.01, "no inventory: position")
		# a stack held from the world comes back into the hands
		var first: ItemStack = null
		for x: Variant in game.player.inventory.slots:
			if x != null:
				first = x
				break
		if first != null:
			game.player.hold_stack(first.duplicate_stack(), -1)
			var saved: Array = game._save_players()
			game._saved_player = saved[0]
			game.spawn_player()
			var h := game.player.held_stack
			check(h != null and game.player.held_slot == -1, "held stack restored to the hands")
			check(h != null and h.to_save() == first.to_save(), "same stack")
	check_eq(SaveGame.active_slot, "slot_2")


func test_a_missing_save_returns_to_the_title() -> void:
	check_eq(await App.start_game("slot_3", false), ERR_FILE_CORRUPT)
	check_eq(App.current_path, App.TITLE_SCENE)
	check_eq(SaveGame.active_slot, "", "no active slot on the title")


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


## The player stands at the start place with its camera current (skipped
## when the content has no body scenes).
func _check_player(game: Game) -> void:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(game.player == null, "no player without body scenes")
		return
	var p := game.player
	if not check(p != null and p.motor != null, "player spawned"):
		return
	var start := game.start_position()
	var flat := Vector2(p.motor.global_position.x - start.x, p.motor.global_position.z - start.z)
	check(flat.length() < 0.01, "at the start place: %s vs %s" % [p.motor.global_position, start])
	check(p.cam.current, "player camera is current")
	var capture := game.get_node_or_null("MouseCapture") as MouseCapture
	check(capture != null and capture.game == game, "mouse capture follows the game")
	check(p.motor.water == game.water, "player reads the water")
	_check_eating(game, p)
	p.since_damage_s = 1e9
	var refused := game.sleep.begin(p, game.clock, "", 1.0, 60.0)
	check(refused in ["", "tired", "cold", "water"], "the game's sleep runs: " + refused)
	if refused == "":
		check(game.clock.time_scale > 1.0 and p.vitals.asleep, "asleep at the sleep speed")
		game.sleep.wake()
	check(game.clock.time_scale == 1.0 and not p.vitals.asleep, "awake at normal speed")
	check(p.climate_at.is_valid(), "player has a climate source")
	var at := p.motor.global_position
	var e: Dictionary = p.climate_at.call(at)
	check_near(float(e.hours), game.clock.clock_hours(), 1e-6, "clock hour")
	var w := game.weather.params(game.clock.now_gmin)
	var off := p.thermal.weather_offset_c(float(e.hours), w.temp_day_c, w.temp_night_c)
	check_near(float(e.weather_offset_c), off, 1e-6, "weather offset blended")
	check_near(float(e.height_m), at.y - game.water.sea_level, 1e-6, "height above the sea")
	var wind_eff := game.wind.speed_at(at) * game.wind.exposure_at(at)
	check_near(float(e.wind_eff_ms), wind_eff, 1e-4, "wind speed times exposure")
	check_near(float(e.rain_on), 0.0, 1e-6, "no rain on day 1")
	if game.rain.is_configured():
		var dry := game.rain.intensity
		game.rain.intensity = 0.5
		var wet: Dictionary = p.climate_at.call(at)
		var want := 0.5 * game.rain.exposure_at(at)
		check_near(float(wet.rain_on), want, 1e-6, "rain intensity times exposure")
		check(want > 0.0, "the start place is open to the rain")
		game.rain.intensity = dry
	for i in 30:
		await tree.physics_frame
	var ground := game.world.height_at(p.motor.global_position.x, p.motor.global_position.z)
	check(
		absf(p.motor.global_position.y - ground) < 0.3,
		"stands on the terrain: y %.2f ground %.2f" % [p.motor.global_position.y, ground]
	)


## The bag's eat action consumes one food item through the player's vitals
## (13 §9, Q-172); "use" has the same handler.
func _check_eating(game: Game, p: Player) -> void:
	var handlers := game.inventory_ui.handlers
	check(handlers.has(&"eat") and handlers.has(&"use"), "eat and use are handled")
	var food: ItemDef = null
	for id: String in ContentDB.ids("items"):
		var d: ItemDef = ContentDB.item(StringName(id))
		if d.effect.get("kind", "") == "food" and float(d.effect.get("hunger", 0.0)) > 0.0:
			food = d
			break
	if food == null or not handlers.has(&"eat"):
		return
	var slot := p.inventory.slots.size() - 1
	var before: Variant = p.inventory.slots[slot]
	p.inventory.slots[slot] = ItemStack.of(food, 1, game.clock.now_gmin)
	p.vitals.hunger = 0.0
	(handlers[&"eat"] as Callable).call(slot)
	check(p.inventory.slots[slot] == null, "the food is eaten")
	check_near(p.vitals.hunger, float(food.effect.hunger), 1e-6, "its hunger reaches the vitals")
	p.inventory.slots[slot] = before


## Fills `inv` with one stack per kind the content has (tool with worn
## durability, perishable, water container with water, garment variant,
## plain stack) so the save round trip covers every per-stack field.
func _fill(inv: Inventory) -> void:
	var picked := {}
	for id: String in ContentDB.ids("items"):
		var d: ItemDef = ContentDB.item(StringName(id))
		var kind := ""
		if d.tool != null:
			kind = "tool"
		elif ItemStack.holds_water(d):
			kind = "water"
		elif ItemStack.is_perishable(d):
			kind = "food"
		elif d.category == &"clothing":
			kind = "garment"
		elif ItemStack.stackable(d):
			kind = "plain"
		if kind == "" or picked.has(kind):
			continue
		picked[kind] = true
		var s := ItemStack.of(d, mini(3, d.stack) if ItemStack.stackable(d) else 1, 123.5)
		match kind:
			"tool":
				s.dur = maxi(1, s.dur - 7)
			"water":
				s.liters = 0.75
				s.clean = true
			"garment":
				s.variant = 2
		inv.take(s, false)
