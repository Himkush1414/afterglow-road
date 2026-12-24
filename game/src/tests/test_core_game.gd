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
	var rules_cfg := ContentDB.tuning("world_rules")
	check_eq(Game.current.rules.difficulty, str(rules_cfg.default), "default world rules")
	check_eq(SaveGame.read_meta("slot_1").get("difficulty"), str(rules_cfg.default), "in the meta")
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


## Custom world rules in the middle of every range, the last on-death choice.
func _mid_rules() -> Dictionary:
	var cfg := ContentDB.tuning("world_rules")
	var out := {WorldRules.ON_DEATH: str((cfg.on_death_choices as Array)[-1])}
	for rule: String in cfg.ranges:
		var r: Array = cfg.ranges[rule]
		out[rule] = (float(r[0]) + float(r[1])) * 0.5
	return out


## The first piece of the content for which `fits` is true, or null.
func _piece(fits: Callable) -> PieceDef:
	for id: String in ContentDB.ids("pieces"):
		if fits.call(ContentDB.piece(StringName(id))):
			return ContentDB.piece(StringName(id))
	return null


func test_a_house_comes_back_with_its_open_door() -> void:
	var base := _piece(
		func(d: PieceDef) -> bool: return d.slot == &"cell_floor" and d.support_base > 0.0
	)
	var wall := _piece(func(d: PieceDef) -> bool: return d.slot == &"edge" and d.opening == &"door")
	var door := _piece(func(d: PieceDef) -> bool: return d.slot == &"door")
	await App.start_game("slot_1", true)
	var camp := Game.current.get_node_or_null("Camp") as Camp
	if base == null or wall == null or door == null or camp == null or Game.current.player == null:
		check(true, "no pieces of buildings in this content")
		return
	var at := Game.current.player.motor.global_position + Vector3(6.0, 1.0, 0.0)
	var spot := BuildSnap.Spot.new()
	spot.xform = Transform3D(Basis(Vector3.UP, 0.4), at)
	for step: Array in [[base, 0], [wall, 1], [door, 6]]:
		spot.key = Vector4i(0, 0, 0, step[1])
		check(camp.buildings.put(spot, step[0], [{"item": "x", "qty": 3}]) != null, step[0].slot)
		spot.structure = camp.buildings.structures[0]
	var hung := spot.structure.at(Vector4i(0, 0, 0, 6))
	camp.buildings.leaf_of(spot.structure, hung).gather()
	check_eq(SaveGame.save_slot("slot_1"), OK)
	await App.show_title()
	check_eq(await App.start_game("slot_1", false), OK)
	var back := (Game.current.get_node("Camp") as Camp).buildings
	check_eq(back.structures.size(), 1, "one house")
	if back.structures.size() != 1:
		return
	var s := back.structures[0]
	check(s.xform.is_equal_approx(spot.xform) or s.xform.origin.distance_to(at) < 0.01, "there")
	check_near(s.xform.basis.get_euler().y, 0.4, 1e-3, "turned as before")
	check_eq(s.all().size(), 3)
	var p := s.at(Vector4i(0, 0, 0, 6))
	check(p != null and back.leaf_of(s, p).is_open(), "its door is still open")
	check_eq(p.paid, [{"item": "x", "qty": 3}], "what it cost is known")
	for i in 40:
		await tree.physics_frame
	check_eq(s.all().size(), 3, "and it stands")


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
		p.respawn = {"kind": "bedroll", "uid": 5, "pos": moved}
		p.wake_deaths = 1
		p.wake_gmin = 4321.0
		var first: ItemDef = ContentDB.item(StringName(ContentDB.ids("items")[0]))
		Game.current._add_pack(77, moved, [ItemStack.of(first, 1, 5000.0)])
		var ill := str(ContentDB.tuning("effects").illness)
		p.effects.apply(ill, Game.clock_of().now_gmin, 600.0)
		p.effects.roll(0.5)
	var picked := _mid_rules()
	Game.current.rules.use_custom(picked)
	Game.current.apply_rules()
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
	var r := Game.current.rules
	check_eq([r.difficulty, r.custom], [WorldRules.CUSTOM, picked], "world rules restored")
	check_near(Game.clock_of().gmin_real_s(), float(picked.gmin_real_s), 1e-6, "day length applied")
	check_eq(Game.current.death.rules.drop, str(picked.on_death), "on-death applied")
	if Game.current.player != null:
		var vit := Game.current.player.vitals
		check_near(vit.drain_mult, float(picked.drain), 1e-6, "drain applied")
		check_near(vit.cold_mult, float(picked.cold), 1e-6, "cold applied")
		check_near(vit.damage_mult, float(picked.damage), 1e-6, "damage applied")
		check_near(vit.gmin_real_s, float(picked.gmin_real_s), 1e-6, "vitals day length")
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
		check_eq(p.wake_deaths, 1, "death-loop count restored")
		var kept := Game.current.packs.filter(func(k: DroppedPack) -> bool: return k.uid == 77)
		check_eq(kept.size(), 1, "the pack restored")
		if kept.size() == 1:
			var k: DroppedPack = kept[0]
			check(k.global_position.distance_to(moved) < 0.01, "at its place")
			check(k.item_container().items.slots[0] != null, "with its contents")
		check_near(p.wake_gmin, 4321.0, 1e-6, "last wake restored")
		check_eq(p.respawn.get("kind"), "bedroll", "respawn kind restored")
		check_eq(p.respawn.get("uid"), 5, "respawn id restored")
		var rp: Vector3 = p.respawn.get("pos", Vector3.INF)
		check(rp.distance_to(moved) < 0.01, "respawn position restored: %s" % rp)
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
		var put := game.player.motor.global_position  # without a world id: on the ground
		check(Vector2(put.x - moved.x, put.z - moved.z).length() < 0.01, "no inventory: position")
		var ground := game.world.height_at(put.x, put.z)
		check_near(put.y - ground, WorldMatch.LIFT_M, 0.01, "no world id: on the ground")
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
		_check_offhand_saved(game)
	check_eq(SaveGame.active_slot, "slot_2")


## The off-hand torch comes back into the left hand (04 §3.2 offhand_slot).
func _check_offhand_saved(game: Game) -> void:
	var p := game.player
	var torch_id := StringName(
		str((ContentDB.tuning("fire").get("torch", {}) as Dictionary).get("item", ""))
	)
	var torch := ContentDB.item(torch_id)
	if torch == null:
		check(true, "skipped: no torch item in the content")
		return
	p.release_held()
	p.inventory.slots[p.inventory.belt_slots - 1] = ItemStack.of(torch)
	p.offhand.toggle(null, -1, game.clock.now_gmin)
	var want := p.offhand.slot
	check(want >= 0, "a torch in the off hand")
	var saved: Array = game._save_players()
	check_eq(int((saved[0] as Dictionary).get("offhand_slot", -2)), want, "saved")
	game._saved_player = saved[0]
	game.spawn_player()
	check_eq(game.player.offhand.slot, want, "back in the off hand")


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
	p.vitals.health = 40.0
	await tree.process_frame
	await tree.process_frame
	check(game.vitals_hud != null and game.vitals_hud.bar_shown, "the HUD shows the health bar")
	check(p.breath != null and p.breath.get_parent() == p.cam, "breath under the camera")
	var air := p.thermal.air_c(p.vitals.climate) if p.vitals.climate != null else INF
	p.breath.cold = not p.breath.is_cold(air)  # wrong on purpose: the vitals tick corrects it
	await tree.physics_frame
	await tree.physics_frame
	air = p.thermal.air_c(p.vitals.climate) if p.vitals.climate != null else INF
	check_eq(p.breath.cold, p.breath.is_cold(air), "breath follows the air temperature")
	p.vitals.health = float(ContentDB.tuning("vitals").get("max", 100.0))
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
	_check_fire(game, p, at)
	await _check_add_fire(game, p, at)
	_check_eating(game, p)
	_check_sleep(game, p)
	await _check_death(game, p)
	for i in 30:
		await tree.physics_frame
	var ground := game.world.height_at(p.motor.global_position.x, p.motor.global_position.z)
	check(
		absf(p.motor.global_position.y - ground) < 0.3,
		"stands on the terrain: y %.2f ground %.2f" % [p.motor.global_position.y, ground]
	)


## Death at health 0 (13 §7): collapse without input, then the return at
## the start place (no respawn point) at the next wake hour with the return
## vitals, no effects, the line, and a death-loop count of 1.
func _check_death(game: Game, p: Player) -> void:
	var r := game.death.rules
	p.effects.apply(str(ContentDB.tuning("effects").illness), game.clock.now_gmin, 600.0)
	var died_at := game.clock.now_gmin
	var thing: ItemDef = ContentDB.item(StringName(ContentDB.ids("items")[0]))
	p.inventory.slots[1] = ItemStack.of(thing, 1, died_at)
	var death_pos := p.motor.global_position
	var packs_before := game.packs.size()
	p.vitals.health = 0.0
	for i in 2:  # the signal comes before the nodes' physics step
		await tree.physics_frame
	check(game.death.active() and not p.reads_input, "collapsed, no input")
	if r.drop != "keep":
		check_eq(game.packs.size(), packs_before + 1, "a pack is left")
		var pack: DroppedPack = game.packs[-1]
		var flat_d := Vector2(
			pack.global_position.x - death_pos.x, pack.global_position.z - death_pos.z
		)
		check(flat_d.length() < 0.01, "at the place of death")
		var held: Array = pack.item_container().items.slots
		check(held.size() >= 1 and (held[0] as ItemStack).def == thing, "holding the bag's stack")
		check(p.inventory.slots.all(func(x: Variant) -> bool: return x == null), "the bag is empty")
		for i in r.max_packs():
			game._add_pack(Ids.next(), death_pos, [ItemStack.of(thing, 1, died_at)])
		check_eq(game.packs.size(), r.max_packs(), "at most the pack limit")
		check(not is_instance_valid(pack) or pack.is_queued_for_deletion(), "the oldest went")
	game.death.tick(r.collapse_s())
	check(game.death_fade.visible, "fading to white")
	game.death.tick(r.fade_s())
	check(not game.death.active() and p.reads_input, "returned")
	check(game.clock.now_gmin >= r.next_wake_gmin(died_at) - 1e-3, "at the next wake hour")
	var start := game.start_position()
	var flat := Vector2(p.motor.global_position.x - start.x, p.motor.global_position.z - start.z)
	check(flat.length() < 0.01, "at the start place without a respawn point")
	check_near(p.vitals.health, float(r.return_vitals().health), 0.5, "return health")
	check_eq(p.effects.to_save(), [], "no effects")
	check_eq(p.wake_deaths, 1, "death-loop count")
	check(game.toasts.texts().has(tr("death.return")), "the return line")
	SaveGame._wait_for_writer()
	var bed := p.motor.global_position + Vector3(2.0, 0.0, 0.0)
	p.respawn = {"kind": "", "uid": 3, "pos": bed}
	p.vitals.health = 0.0
	for i in 2:
		await tree.physics_frame
	game.death.tick(r.collapse_s())
	game.death.tick(r.fade_s())
	check_eq(p.wake_deaths, 2, "second death within the window")
	check(game.wake_choice.visible and tree.paused, "T-27-6: the way-home choice")
	InputRouter.intent.emit(&"back", &"press")  # the default: home
	check(not game.wake_choice.visible and not tree.paused, "chosen")
	var home := game.start_position()
	var hp: Vector3 = p.respawn.get("pos", Vector3.INF)
	check(Vector2(hp.x - home.x, hp.z - home.z).length() < 0.01, "respawn moved home")
	check_eq(p.wake_deaths, 0, "count reset")
	var at := p.motor.global_position
	check(Vector2(at.x - home.x, at.z - home.z).length() < 0.01, "woke at home")
	SaveGame._wait_for_writer()
	p.respawn = {"kind": "", "uid": 3, "pos": bed}
	p.wake_deaths = 1
	p.wake_gmin = game.clock.now_gmin
	p.vitals.health = 0.0
	for i in 2:
		await tree.physics_frame
	game.death.tick(r.collapse_s())
	game.death.tick(r.fade_s())
	check(game.wake_choice.visible, "offered again")
	game.wake_choice.here_button.pressed.emit()
	check(p.motor.global_position.distance_to(bed) < 0.2, "woke here at the respawn point")
	check_eq(p.wake_deaths, 2, "count kept")
	SaveGame._wait_for_writer()
	p.respawn = {}
	game.clock.set_now(died_at)  # the rest of the flow expects day 1
	p.wake_deaths = 0
	check(SaveGame.save_slot(game.slot) == OK, "saved again on day 1")


## Sleeping at a place (13 §6): asleep at the sleep speed; waking shows
## the reason's line, sets the respawn point and autosaves; a refusal
## shows its line.
func _check_sleep(game: Game, p: Player) -> void:
	var keep := [p.vitals.rest, p.vitals.warmth]
	p.since_damage_s = 1e9
	p.vitals.rest = 0.0
	p.vitals.warmth = 100.0
	var place := {"kind": "", "uid": 7, "pos": p.motor.global_position + Vector3(1, 0, 0)}
	check_eq(game.sleep_at(place, 1.0, 2.0), "", "asleep at a place")
	check(game.clock.time_scale > 1.0 and p.vitals.asleep, "asleep at the sleep speed")
	game.sleep_fade.advance(game.sleep.rules.fade_s())
	check_near(game.sleep_fade.modulate.a, 1.0, 1e-6, "faded to black")
	game.sleep.wake("warmth")
	game.sleep_fade.advance(game.sleep.rules.fade_s())
	check(not game.sleep_fade.visible, "faded back on waking")
	check(game.clock.time_scale == 1.0 and not p.vitals.asleep, "awake at normal speed")
	check(game.toasts.texts().has(tr("wake.cold")), "the cold line: %s" % [game.toasts.texts()])
	check_eq(int(p.respawn.get("uid", -1)), 7, "respawn at the place")
	check(SaveGame.is_writing() or game.slot == "", "autosave started")
	p.vitals.warmth = 0.0
	check_eq(game.sleep_at(place, 1.0), "cold", "refused")
	check(game.toasts.texts().has(tr("sleep.no.cold")), "the refusal line")
	var bed := SleepPlace.new()
	bed.uid = 9
	bed.enclosure = 1.0
	game.add_child(bed)
	p.interactor.focused = bed.interactable
	InputRouter.intent.emit(&"interact", &"tap")
	check(not game.sleep_panel.visible, "too cold: no choice")
	p.vitals.warmth = 100.0
	InputRouter.intent.emit(&"interact", &"tap")
	check(game.sleep_panel.visible, "Interact on a sleep place opens the choice")
	game.sleep_panel.morning_button.pressed.emit()
	check(p.vitals.asleep and not game.sleep_panel.visible, "asleep until morning")
	game.sleep.wake("hunger")
	check_eq(int(p.respawn.get("uid", -1)), 9, "respawn at the bed")
	p.interactor.focused = null
	bed.free()
	SaveGame._wait_for_writer()
	p.vitals.rest = keep[0]
	p.vitals.warmth = keep[1]
	p.respawn = {}
	SaveGame._wait_for_writer()


## The bag's eat action consumes one food item through the player's vitals
## (13 §9, Q-172); "use" has the same handler.
## A lit fire at the player's feet reaches the player through fire_at.
func _check_fire(game: Game, p: Player, at: Vector3) -> void:
	var cfg := ContentDB.tuning("fire")
	var kind := ""
	for k: String in cfg.get("types", {}):
		var classes: Array = cfg.types[k].get("classes", [])
		if classes.has("T") and classes.has("K"):
			kind = k
			break
	var first := {}
	for id: Variant in ContentDB.ids("items"):
		var def := ContentDB.item(StringName(str(id)))
		if def != null and def.fuel_gmin > 0.0 and not first.has(def.fuel_class):
			first[def.fuel_class] = def
	if kind == "" or not first.has(&"T") or not first.has(&"K"):
		check(true, "skipped: no fire type or fuel in the content")
		return
	var f := FireSource.new()
	check(f.setup(cfg, kind), ", ".join(f.errors))
	f.add(first[&"T"])
	f.add(first[&"K"])
	f.ignite(0.0)
	f.advance_to((first[&"T"] as ItemDef).fuel_gmin + 0.01)
	game.add_child(f)
	f.global_position = at
	var r: Array = p.fire_at.call(at, 0.0)
	check(f.warmth_at(0.0) > 0.0, "a lit fire warms")
	check_near(float(r[0]), f.warmth_at(0.0), 1e-6, "the player feels the fire at its centre")
	f.free()
	check_eq(p.fire_at.call(at, 0.0), [0.0, 0.0, 0.0], "no fire, nothing")


## A fire added through the game stands where asked, runs on the game
## clock and gets the wind and rain the climate reports there; an unknown
## type adds nothing.
func _check_add_fire(game: Game, p: Player, at: Vector3) -> void:
	var kinds: Array = (ContentDB.tuning("fire").get("types", {}) as Dictionary).keys()
	if kinds.is_empty():
		check(true, "skipped: no fire type in the content")
		return
	var xform := Transform3D(Basis(Vector3.UP, 0.5), at + Vector3(2.0, 0.0, 0.0))
	var place := game.add_fire(str(kinds[0]), xform)
	check(place != null, "the fire is built")
	if place == null:
		return
	check(place.is_inside_tree(), "it is in the world")
	check(place.global_transform.is_equal_approx(xform), "at the transform asked")
	check(place.fire.is_in_group(FireSource.GROUP), "in the fire group")
	check(place.uid > 0, "it has a dynamic id")
	check_near(float(place.clock_now.call()), game.clock.now_gmin, 1e-6, "on the game clock")
	var pos := place.global_position
	var w: Array = place.weather_at.call(pos)
	var c: Dictionary = game.climate_at(pos)
	var d := Vector3(game.wind.dir.x, 0.0, game.wind.dir.y)
	check((w[0] as Vector3).is_equal_approx(d), "the wind direction")
	check_near(float(w[1]), float(c.wind_eff_ms), 1e-6, "the wind the climate reports")
	check_near(float(w[2]), float(c.rain_on), 1e-6, "the rain the climate reports")
	for i in 2:  # process_frame comes before the frame's _process
		await game.get_tree().process_frame
	var share := FireView.fuel_share(place.fire)
	check_near(game.vitals_hud.fire_fuel, share, 1e-6, "the HUD shows the fire's fuel")
	var reach := float(ContentDB.tuning("hud").fire_near_m)
	place.global_position = p.motor.global_position + Vector3(reach + 1.0, 0.0, 0.0)
	for i in 2:  # process_frame comes before the frame's _process
		await game.get_tree().process_frame
	check_eq(game.vitals_hud.fire_fuel, -1.0, "out of reach: no indicator")
	_check_fire_panel(game, p, place)
	_check_fire_spread(game, place)
	place.free()
	check(game.add_fire("no_such_fire", xform) == null, "an unknown type: nothing")


## The game's fire spread runs in the world on the game clock, with the
## same weather as the fire place and the world's regions; its scorch
## marks are saved with their region.
func _check_fire_spread(game: Game, place: FirePlace) -> void:
	var spread := game.fire_spread
	check(spread != null and spread.is_inside_tree(), "one fire spread in the world")
	if spread == null:
		return
	check(spread.is_processing(), "stepping every frame")
	check_near(float(spread.clock_now.call()), game.clock.now_gmin, 1e-6, "on the game clock")
	var pos := place.global_position
	check_eq(spread.weather_at.call(pos), place.weather_at.call(pos), "the fire place's weather")
	var far := pos + Vector3(WorldData.REGION_M, 0.0, 0.0)
	check_eq(spread.region_of.call(far), game.world.region_of(far), "the world's regions")
	spread.scorched.emit(pos, 0.45)
	var saved: Dictionary = game.streamer.deltas().get(game.world.region_of(pos), {})
	var marks: Array = saved.get("burnt", [])
	check(
		marks.any(func(m: Dictionary) -> bool: return is_equal_approx(float(m.r), 0.45)),
		"a scorch mark is saved with its region"
	)


## The player's panel request opens the game's fire panel on that fire with
## the player's lighting rules and bag, paused; it reads the player's hand
## and the game clock, and its messages reach the toasts.
func _check_fire_panel(game: Game, p: Player, place: FirePlace) -> void:
	var ui := game.fire_panel
	check(ui != null and ui.get_parent() == game.get_node("UI"), "the panel is in the UI")
	check(ui.get_index() < game.get_node("UI/PauseMenu").get_index(), "under the pause menu")
	check(not ui.visible, "closed at the start")
	check(game.fire_view != null, "the panel words are set up")
	p.fire_panel_requested.emit(place)
	check(ui.visible, "a request opens it")
	check(ui.place == place, "on that fire")
	check(ui.inventory == p.inventory and ui.ignition == p.ignition, "the player's bag and rules")
	check(ui.view == game.fire_view, "the game's panel words")
	check(game.get_tree().paused, "the game is paused")
	check(ui.held_of.call() == p.held_stack, "the player's hand")
	check_near(float(ui.clock_now.call()), game.clock.now_gmin, 1e-6, "the game clock")
	check(ui.message.is_connected(game.toasts.show_key), "messages become toasts")
	var real := p.fire_use
	var spy := SpyFireUse.new(p)
	p.fire_use = spy
	ui.light_with.call(place)
	p.fire_use = real
	check_eq(spy.asked, [place], "Light is the player's lighting attempt")
	ui.close()
	check(not ui.visible and not game.get_tree().paused, "closing resumes the game")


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


## Records the lighting attempts it is asked for.
class SpyFireUse:
	extends PlayerFireUse
	var asked: Array = []

	func attempt(place: FirePlace) -> void:
		asked.append(place)
