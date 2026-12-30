class_name Game
extends Node3D
## Root of game.tscn (03 §3) and typed accessor to its systems. Starts a new
## game or continues a save in `slot`, and registers the save sections of
## the systems it holds.

const SCENE := "res://scenes/game.tscn"
const SLOTS: Array[String] = ["slot_1", "slot_2", "slot_3"]
const CONSOLE_SCENE := "res://ui/debug_console.tscn"
const PERF_SCENE := "res://ui/perf_overlay.tscn"
## The player is placed this far above the terrain and settles onto it.
const SPAWN_LIFT_M := 0.05

static var current: Game

var slot := ""
var play_seconds := 0.0
## The player's appearance (11 §9, 04 §3.2 players[].appearance).
var player_look := {}

## Ground cover; configured only when the content has "grass" tuning.
var grass_field: GrassField
## The local player (Q-146), spawned by start_new / start_continue.
var player: Player
var prompt: InteractionPrompt
var toasts: Toasts
## The book, and in it the page of the bag.
var book: BookUi
var inventory_ui: InventoryUi
## What the local player can make.
var crafting := PlayerCrafting.new()
var touch_controls: TouchControls
var container_ui: ContainerUi
var fire_panel: FirePanel
## The fire panel's words (09 §7); null when the tuning is missing.
var fire_view: FireView
## Spreads fire from fires and burning objects to burnable ones; null when
## the fire tuning is missing.
var fire_spread: FireSpread
var sleep_panel: SleepPanel
var sleep_fade: ScreenFade
## Death and return (13 §7); ticked each physics frame.
var death := DeathSession.new()
var death_fade: ScreenFade
var wake_choice: WakeChoicePanel
var vitals_hud: VitalsHud
## This world's rules (11 §7), saved in the meta.
var rules := WorldRules.new()
var screen_fx: ScreenEffects
## Packs left at places of death, oldest first (13 §7, Q-174).
var packs: Array[DroppedPack] = []
## The player's sleep (13 §6); ticked each physics frame.
var sleep := SleepSession.new()
var terrain_collision: TerrainCollision
var trunk_colliders: TrunkColliders
var tree_cutting: TreeCutting
var stumps: Stumps
## The saved player state read by the players section, used at spawn.
var _saved_player := {}
var _sleep_place := {}
var _saved_packs: Array = []
var _sleep_morning := false

@onready var clock: GameClock = $Clock
@onready var weather: Weather = $Weather
@onready var wind: Wind = $Wind
@onready var rain: Rain = $Rain
@onready var lightning: Lightning = $Lightning
@onready var sky_lights: SkyLights = $SkyLights
@onready var sky_dome: SkyDome = $SkyDome
@onready var world: WorldData = $WorldData
@onready var terrain: Terrain = $Terrain
@onready var water: Water = $Water
@onready var outer_ring: OuterRing = $OuterRing
@onready var streamer: Streamer = $Streamer
@onready var tree_field: TreeField = $TreeField


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	UiState.reset()
	SaveGame.active_slot = ""
	for name: String in ["clock", "ids", "weather", "players", "packs", "trees"]:
		SaveGame.unregister_section(name)
	SaveGame.meta_source = func() -> Dictionary: return {}
	SaveGame.region_source = func() -> Dictionary: return {}
	if current == self:
		current = null


func _ready() -> void:
	sky_lights.use_preset(Quality.current)
	if not sky_lights.setup(clock, ContentDB.tuning("sky")):
		Log.error("sky", "; ".join(sky_lights.errors))
	else:
		var radiance: Variant = Quality.value("sky_radiance_size")
		var size := 128 if radiance == null else int(radiance)
		if not sky_dome.setup(clock, sky_lights, size, ContentDB.tuning("environment")):
			Log.error("sky", "; ".join(sky_dome.errors))
		weather.sky_dome = sky_dome
		weather.sky_lights = sky_lights
		var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
		sky_dome.volumetric = forward and Quality.value("volumetric_fog") == true
	if not world.load_dir(WorldData.default_dir()):
		Log.error("world", "; ".join(world.errors))
	else:
		if not terrain.setup(world):
			Log.error("terrain", "; ".join(terrain.errors))
		var layers: Array = ContentDB.tuning("terrain").get("layers", [])
		if not outer_ring.setup(world, layers, terrain.layer_means):
			Log.error("outer ring", "; ".join(outer_ring.errors))
		if not water.setup(world):
			Log.error("water", "; ".join(water.errors))
		elif terrain.is_ready():
			water.build(terrain.height_texture())
			terrain.set_water_levels(water.levels_image(), water.sea_level)
		streamer.setup(world)
		streamer.item_filter = _filter_items
		var trees: Array = ContentDB.ids("trees").map(
			func(id: String) -> Dictionary: return ContentDB.entry("trees", id)
		)
		var tiers: Variant = Quality.value("tree_tiers_m")
		tree_field.t2_shadows = Quality.value("t2_tree_shadows") == true
		var shadow_m: Variant = Quality.value("shadow_distance_m")
		tree_field.shadow_distance_m = float(shadow_m) if shadow_m != null else 0.0
		var sectors: Variant = Quality.value("tree_near_sectors")
		tree_field.near_sectors = int(sectors) if sectors != null else 1
		tree_field.near_splits_m = sky_lights.cascade_splits_m()
		if not tree_field.setup(
			world, trees, ContentDB.tuning("trees"), tiers if tiers is Array else []
		):
			Log.error("trees", "; ".join(tree_field.errors))
		var leaves := LeafParticles.new()
		leaves.name = "LeafParticles"
		tree_field.add_child(leaves)
		var mult: Variant = Quality.value("particle_mult")
		leaves.setup(
			tree_field,
			world,
			trees,
			wind,
			ContentDB.tuning("trees").get("leaf_particles", {}),
			float(mult) if mult != null else 1.0
		)
		grass_field = GroundCover.add_to(self)
		rain.roofs = Landmarks.add_to(self, world)
		Memories.add_to(self)
		PondFish.add_to(self, world, water)
		terrain_collision = TerrainCollision.new()
		terrain_collision.name = "TerrainCollision"
		add_child(terrain_collision)
		terrain_collision.setup(world)
		trunk_colliders = TrunkColliders.new()
		trunk_colliders.name = "TrunkColliders"
		add_child(trunk_colliders)
		trunk_colliders.setup(tree_field, world, trees)
		tree_cutting = TreeCutting.new()
		tree_cutting.name = "TreeCutting"
		add_child(tree_cutting)
		var now := func() -> float: return clock.now_gmin
		var felling := ContentDB.tuning("felling")
		if tree_cutting.setup(tree_field, world, trees, wind.vector_at, now, felling):
			tree_cutting.listen(trunk_colliders)
			tree_cutting.place_item = streamer.place_item
			stumps = Stumps.new()
			stumps.name = "Stumps"
			add_child(stumps)
			stumps.setup(world, ContentDB.root)
			tree_cutting.stumps = stumps
			SaveGame.register_section("trees", tree_cutting.to_save, tree_cutting.load_save)
		else:
			Log.warn("trees", "; ".join(tree_cutting.errors))
		GameAnimals.add_to(self, GameSpots.add_to(self))
		Camp.add_to(self)
		weather.terrain = terrain
		wind.world = world
		rain.world = world
		sky_dome.find_glow_target(world)
		sky_dome.know_land(world)
		var many: Variant = Quality.value("particle_mult")
		var amount := float(many) if many != null else 1.0
		sky_dome.add_mist(ContentDB.tuning("mist"), world.height_at, water.depth_at, amount)
		StormPeaks.add_to(self, amount)
		SaveGame.region_source = streamer.deltas
	_setup_fire_spread()
	var capture := MouseCapture.new()
	capture.name = "MouseCapture"
	capture.game = self
	add_child(capture)
	if App.is_dev():
		var console: DebugConsole = (load(CONSOLE_SCENE) as PackedScene).instantiate()
		var perf: PerfOverlay = (load(PERF_SCENE) as PackedScene).instantiate()
		$UI.add_child(perf)
		$UI.add_child(console)
		console.register(
			"perf", func(_a: PackedStringArray) -> String: return perf.toggle(), "perf"
		)
		console.register("weather", _weather_command, "weather <state>")
		console.register("vitals", _vitals_command, "vitals <name> <v>")
		GiveCommand.register(console, self)


## Focus loss and OS pause stop a single-player game behind the pause menu;
## focus loss also saves (an OS pause is saved by SaveGame at once).
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		var menu := get_node_or_null("UI/PauseMenu")
		if menu and not menu.visible:
			menu.open()
		if what == NOTIFICATION_APPLICATION_FOCUS_OUT and slot != "":
			SaveGame.save_slot_async(slot)


func _process(delta: float) -> void:
	play_seconds += delta
	ShaderClock.tick(get_viewport().use_taa)
	if vitals_hud != null and player != null:
		vitals_hud.always = Settings.get_value("gameplay", "always_vitals") == true
		vitals_hud.minimal = Settings.get_value("gameplay", "minimal_hud") == true
		vitals_hud.show_fire(_near_fire_share())
		vitals_hud.show_vitals(player.vitals, clock.now_gmin, delta)
	if screen_fx != null and player != null:
		screen_fx.show_vitals(player.vitals, delta)
	if prompt != null:
		prompt.minimal = Settings.get_value("gameplay", "minimal_hud") == true


## Fuel share of the nearest fire within the "hud" fire_near_m of the
## player (18 §4), or -1 when none is in reach.
func _near_fire_share() -> float:
	var reach := float(ContentDB.tuning("hud").get("fire_near_m", 0.0))
	var fires := get_tree().get_nodes_in_group(FireSource.GROUP)
	var f := FireView.nearest(fires, player.motor.global_position, reach)
	return FireView.fuel_share(f) if f != null else -1.0


func _physics_process(delta: float) -> void:
	sleep.tick()
	if player != null and player.vitals.health <= 0.0 and death.begin():
		_collapse()
	death.tick(delta)


func _save_players() -> Variant:
	var entry := {"appearance": player_look.duplicate(true)}
	if player != null and player.motor != null:
		var p := world.world_to_map(player.motor.global_position)
		entry["pos"] = [p.x, p.y, p.z]
		entry["ground"] = WorldMatch.id(world, WorldMatch.HEIGHTS)
		entry["yaw"] = player.cam.yaw
		entry["pitch"] = player.cam.pitch
		entry["inventory"] = player.inventory.to_save()
		entry["equipment"] = player.equipment.to_save()
		entry["held_slot"] = player.held_slot
		var from_world := player.held_stack != null and player.held_slot < 0
		entry["held_stack"] = player.held_stack.to_save() if from_world else null
		entry["offhand_slot"] = player.offhand.slot if player.offhand.held() != null else -1
		var vitals := player.vitals.to_save()
		vitals["stamina"] = player.stamina.value
		entry["vitals"] = vitals
		entry["effects"] = player.effects.to_save()
		entry["crafting"] = crafting.to_save()
		entry["wake_deaths"] = player.wake_deaths
		entry["wake_gmin"] = player.wake_gmin
		if not player.respawn.is_empty():
			var at: Vector3 = world.world_to_map(player.respawn.pos)
			entry["respawn"] = {
				"kind": player.respawn.kind, "uid": player.respawn.uid, "pos": [at.x, at.y, at.z]
			}
		entry["effect_rolls"] = player.effects.rolls
		if player.safe.has_pos():
			var sp := world.world_to_map(player.safe.pos)
			entry["safe_pos"] = [sp.x, sp.y, sp.z]
	return [entry]


## Accepts the saved players section (SaveGame loaders return true).
func _load_players(data: Variant) -> bool:
	var first: Variant = data[0] if data is Array and not (data as Array).is_empty() else {}
	var look: Dictionary = (
		(first as Dictionary).get("appearance", {}) if first is Dictionary else {}
	)
	player_look = _checked_look(look)
	_saved_player = (first as Dictionary).duplicate(true) if first is Dictionary else {}
	return true


## `look` checked against the customization data (unknown values become
## the defaults, with a warning); empty when the content has no data.
func _checked_look(look: Dictionary) -> Dictionary:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary:
		return look.duplicate(true)
	var r: Array = Appearance.validated(look, cust)
	for w: String in r[1]:
		Log.warn("appearance", w)
	return r[0]


## Loose-item rules for region loads and saves (Q-150); homes come with the
## build system.
func _filter_items(entries: Array) -> Array:
	var cfg := ContentDB.tuning("inventory")
	if not ItemRules.KEYS.all(func(k: String) -> bool: return cfg.has(k)):
		return entries
	return ItemRules.apply(entries, clock.now_gmin, [], cfg)


## Builds the player with player_look and places it at its saved position
## and view, or at the start place; tracks it in the streamer and the
## collision builders. Does nothing without body scenes in the content.
func spawn_player() -> void:
	if terrain_collision == null:
		Log.error("player", "no world: no player")
		return
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		Log.warn("player", "content has no body scenes: no player")
		return
	if player != null:
		player.queue_free()
	player = Player.new()
	player.name = "Player"
	$Players.add_child(player)
	if not player.setup(player_look, cust):
		Log.error("player", "; ".join(player.errors))
		return
	var ground := str(_saved_player.get("ground", ""))
	var pos: Variant = _saved_player.get("pos")
	if pos is Array and (pos as Array).size() == 3 and not ExploreMode.on():
		player.motor.global_position = WorldMatch.place(world, pos, ground)
		player.cam.yaw = float(_saved_player.get("yaw", 0.0))
		player.cam.pitch = float(_saved_player.get("pitch", 0.0))
	else:
		player.motor.global_position = start_position()
		player.cam.yaw = ExploreMode.yaw(world.world_to_map(player.motor.global_position))
	var worn: Variant = _saved_player.get("equipment")
	if worn is Dictionary:  # before the inventory: a worn bag sets its size (Q-161)
		player.equipment.load_save(worn, ContentDB.item)
	var vitals: Variant = _saved_player.get("vitals")
	if vitals is Dictionary:
		player.vitals.load_save(vitals)
		var st: Variant = (vitals as Dictionary).get("stamina")
		if st is float or st is int:
			player.stamina.value = clampf(float(st), 0.0, player.stamina.max_value)
	player.effects.load_save(_saved_player.get("effects"), _saved_player.get("effect_rolls"))
	player.wake_deaths = int(_saved_player.get("wake_deaths", 0))
	player.wake_gmin = float(_saved_player.get("wake_gmin", clock.now_gmin))  # new: woke now
	var rp: Variant = _saved_player.get("respawn")
	if rp is Dictionary and rp.get("pos") is Array and (rp.pos as Array).size() == 3:
		player.respawn = {
			"kind": str(rp.get("kind", "")),
			"uid": int(rp.get("uid", 0)),
			"pos": WorldMatch.place(world, rp.pos, ground)
		}
	var sp: Variant = _saved_player.get("safe_pos")
	if sp is Array and (sp as Array).size() == 3:
		player.safe.pos = WorldMatch.place(world, sp, ground)
	var items: Variant = _saved_player.get("inventory")
	if items is Array:
		player.inventory.load_save(items, ContentDB.item)
	var held := int(_saved_player.get("held_slot", -1))
	var held_stack: Variant = _saved_player.get("held_stack")
	if held >= 0:
		player.select_belt(held)
	elif held_stack is Dictionary:
		var s := ItemStack.from_save(held_stack, ContentDB.item)
		if s != null:
			player.hold_stack(s, -1)
	var off := int(_saved_player.get("offhand_slot", -1))
	if off >= 0:
		player.offhand.hold_slot(off, player.held_stack, player.held_slot)
	player.motor.water = water
	player.motor.land_at = world.height_at
	player.cam.land_at = world.height_at
	player.place_item = streamer.place_item
	var camp := get_node_or_null("Camp") as Camp
	if camp != null:
		camp.serve(player)
	player.clock_now = func() -> float: return clock.now_gmin
	GameFishing.join(self)
	GameSounds.join(self)
	Haptics.follow(player)
	player.vitals.gmin_real_s = clock.gmin_real_s()
	sleep.wake()  # a new player body ends any sleep of the old one
	if not sleep.setup(ContentDB.tuning("sleep")):
		Log.warn("player", ", ".join(sleep.rules.errors))
	if not sleep.woke.is_connected(_on_woke):
		sleep.woke.connect(_on_woke)
	if not death.setup(ContentDB.tuning("death")):
		Log.warn("player", ", ".join(death.rules.errors))
	apply_rules()
	if not death.returned.is_connected(_return_from_death):
		death.returned.connect(_return_from_death)
	_spawn_packs()
	player.climate_at = climate_at
	player.fire_at = func(pos: Vector3, enclosure: float) -> Array:
		return FireSource.effects_at(
			get_tree().get_nodes_in_group(FireSource.GROUP), pos, enclosure
		)
	player.cam.current = true
	if prompt == null:
		prompt = InteractionPrompt.new()
		prompt.name = "InteractionPrompt"
		prompt.fade.configure(ContentDB.tuning("hud"))
		$UI.add_child(prompt)
		$UI.move_child(prompt, 0)  # under the pause menu
	var info := func() -> Dictionary:
		return player.fire_use.info() if player.fire_use.lighting() else player.tools.target_info()
	prompt.follow(player.interactor, player.tools.can_strike, info)
	if toasts == null:
		toasts = Toasts.new()
		toasts.name = "Toasts"
		$UI.add_child(toasts)
		$UI.move_child(toasts, 0)
	player.message.connect(toasts.show_key)
	DevTools.add_to(self)
	PlaceNotice.add_to($UI, world, func() -> Vector3: return player.motor.global_position)
	ReliefMap.add_to(self)
	touch_controls = TouchControls.add_to($UI, player)
	ControlLabels.add_to($UI, player, crafting.rules)
	if book == null:
		book = BookUi.new()
		book.name = "BookUi"
		$UI.add_child(book)
		$UI.move_child(book, $UI/PauseMenu.get_index())  # under the pause menu
		book.setup(
			func() -> Dictionary: return BookUi.facts(player, clock),
			Quality.preset_id.begins_with("phone")
		)
	inventory_ui = book.bag
	inventory_ui.register_action(&"drop", func(i: int) -> void: player.drop_slot(i))
	inventory_ui.register_action(&"equip", func(i: int) -> void: player.equip_slot(i))
	for a: StringName in [&"eat", &"use", &"drink"]:
		inventory_ui.register_action(a, func(i: int) -> void: ItemUse.use(player, i))
	inventory_ui.register_action(&"sharpen", ToolCare.sharpener(player.inventory, player.message))
	inventory_ui.register_action(&"unequip", func(slot: StringName) -> void: player.unequip(slot))
	inventory_ui.follow(player.inventory, player.equipment, player.vitals)
	book.use_slot = func(i: int) -> bool: return ItemUse.use(player, i)
	book.page.use_hindrance = func(i: int) -> String: return ItemUse.hindrance(player, i)
	crafting.attach(player, book.maker, toasts, _saved_player.get("crafting"))
	book.follow(crafting.rules, player.clock_now)
	book.records = Memories.records_of.bind(self)
	if camp != null:
		book.maker.near = camp.near
	if container_ui == null:
		container_ui = ContainerUi.new()
		container_ui.name = "ContainerUi"
		$UI.add_child(container_ui)
		$UI.move_child(container_ui, $UI/PauseMenu.get_index())  # under the pause menu
	player.container_opened.connect(
		func(c: ItemContainer) -> void: container_ui.open_for(c, player.inventory)
	)
	if fire_panel == null:
		fire_panel = FirePanel.new()
		fire_panel.name = "FirePanel"
		$UI.add_child(fire_panel)
		$UI.move_child(fire_panel, $UI/PauseMenu.get_index())  # under the pause menu
		fire_panel.held_of = func() -> ItemStack: return player.held_stack
		fire_panel.clock_now = func() -> float: return clock.now_gmin
		fire_panel.light_with = func(p: FirePlace) -> void: player.fire_use.attempt(p)
		fire_panel.message.connect(toasts.show_key)
		fire_view = FireView.new()
		if not fire_view.setup(ContentDB.tuning("fire"), ContentDB.tuning("ignition")):
			Log.warn("fire", "; ".join(fire_view.errors) + ": no fire panel")
			fire_view = null
	if fire_view != null:
		player.fire_panel_requested.connect(
			func(place: FirePlace) -> void:
				fire_panel.open_for(place, fire_view, player.ignition, player.inventory)
		)
	if sleep_panel == null:
		sleep_panel = SleepPanel.new()
		sleep_panel.name = "SleepPanel"
		$UI.add_child(sleep_panel)
		$UI.move_child(sleep_panel, $UI/PauseMenu.get_index())
		sleep_fade = ScreenFade.new()
		sleep_fade.name = "SleepFade"
		$UI.add_child(sleep_fade)
		$UI.move_child(sleep_fade, $UI/PauseMenu.get_index())
		sleep.started.connect(func() -> void: sleep_fade.fade_to(1.0, sleep.rules.fade_s()))
		sleep.woke.connect(
			func(_reason: String) -> void: sleep_fade.fade_to(0.0, sleep.rules.fade_s())
		)
		death_fade = ScreenFade.new()
		death_fade.name = "DeathFade"
		death_fade.color = Color.WHITE
		$UI.add_child(death_fade)
		$UI.move_child(death_fade, $UI/PauseMenu.get_index())
		death.fading.connect(func(s: float) -> void: death_fade.fade_to(1.0, s))
		vitals_hud = VitalsHud.new()
		vitals_hud.name = "VitalsHud"
		vitals_hud.top = float(ContentDB.tuning("vitals").get("max", 100.0))
		if not vitals_hud.setup(ContentDB.tuning("hud")):
			Log.warn("hud", "hud tuning missing: no vitals HUD")
		vitals_hud.visible = not ExploreMode.on()
		$UI.add_child(vitals_hud)
		$UI.move_child(vitals_hud, 0)  # under every panel
		screen_fx = ScreenEffects.new()
		screen_fx.name = "ScreenEffects"
		if not screen_fx.setup(ContentDB.tuning("screen_fx")):
			Log.warn("hud", "screen_fx tuning missing: no screen effects")
		$UI.add_child(screen_fx)
		$UI.move_child(screen_fx, 0)  # under the HUD
		wake_choice = WakeChoicePanel.new()
		wake_choice.name = "WakeChoice"
		$UI.add_child(wake_choice)
		$UI.move_child(wake_choice, $UI/PauseMenu.get_index())
		wake_choice.chosen.connect(_finish_return)
		sleep_panel.chosen.connect(
			func(at: Dictionary, hours: float) -> void:
				sleep_at(at, float(at.get("enclosure", 0.0)), hours)
		)
	player.sleep_requested.connect(_on_sleep_requested)
	streamer.track(player.motor)
	terrain_collision.track(player.motor)
	trunk_colliders.track(player.motor)
	if stumps != null:
		stumps.track(player.motor)


## Engine position of the start place: the place the loop's journey starts
## from (tuning "loop" travel.from) in world/pois.json, on the terrain;
## the map centre when it is not found.
func start_position() -> Vector3:
	var id := String((ContentDB.tuning("loop").get("travel", {}) as Dictionary).get("from", ""))
	var doc: Variant = JSON.parse_string(world.read_text("pois.json"))
	var at := Vector3(1.0, 0.0, 1.0) * (world.corner_m + world.size_m * 0.5)
	if doc is Dictionary:
		for p: Dictionary in (doc as Dictionary).get("pois", []):
			if String(p.get("id", "")) == id:
				at = Vector3(float(p.x), 0.0, float(p.z))
				break
	var node := world.map_to_world(ExploreMode.start(at))
	node.y = world.height_at(node.x, node.z) + SPAWN_LIFT_M
	return node


static func clock_of() -> GameClock:
	return current.clock if current else null


static func world_of() -> WorldData:
	return current.world if current else null


## Prepares the systems for a new game in `slot` with the appearance `look`
## (empty: the default) and the world rules `world` ({difficulty, custom}
## as in the meta; empty: the default preset) and saves it at once.
func start_new(new_slot: String, look: Dictionary = {}, world: Dictionary = {}) -> Error:
	_begin(new_slot)
	if not world.is_empty() and not rules.load_meta(world):
		Log.warn("rules", "unknown world rules %s: the default" % world.get("difficulty"))
	player_look = _checked_look(look)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	Rng.save_seed = rng.randi()
	Ids.set_counter(Ids.FIRST_DYNAMIC)
	clock.new_game()
	weather.new_game(clock.now_gmin)
	_saved_player = {}
	apply_rules()  # also without a player (no body scenes)
	spawn_player()
	return SaveGame.save_slot(slot)


## Restores the systems from the save in `new_slot`.
func start_continue(new_slot: String) -> Error:
	_begin(new_slot)
	var meta: Variant = SaveGame.read_meta(slot)
	if meta is Dictionary:
		Rng.save_seed = int(meta.get("save_seed", 0))
		play_seconds = float(meta.get("play_seconds", 0.0))
		rules.load_meta(meta)
	var err := SaveGame.load_slot(slot)
	if err == OK:
		apply_rules()  # also without a player (no body scenes)
		spawn_player()
	return err


func _begin(new_slot: String) -> void:
	slot = new_slot
	clock.configure(ContentDB.tuning("clock"))
	if not rules.setup(ContentDB.tuning("world_rules")):
		Log.warn("rules", "; ".join(rules.errors))
	SaveGame.register_section("clock", clock.save_data, clock.load_data)
	SaveGame.register_section("players", _save_players, _load_players)
	SaveGame.register_section("packs", _save_packs, _load_packs)
	if not weather.configure(ContentDB.tuning("weather"), clock):
		Log.error("weather", "; ".join(weather.errors))
	if not wind.configure(ContentDB.tuning("wind")):
		Log.error("wind", "; ".join(wind.errors))
	weather.wind = wind
	if not rain.configure(ContentDB.tuning("rain")):
		Log.error("rain", "; ".join(rain.errors))
	else:
		rain.wind = wind
		var streaks: Variant = Quality.value("rain_streaks")
		if streaks == null:  # no preset applied yet (headless): the chosen one's value
			streaks = (Quality.presets().get(Quality.chosen(), {}) as Dictionary).get(
				"rain_streaks"
			)
		if streaks != null:
			# Mobile: A-17 fallback (no height field collisions).
			var collide := RenderingServer.get_current_rendering_method() == "forward_plus"
			rain.build_volume(int(streaks), collide)
		weather.rain = rain
	if not lightning.configure(ContentDB.tuning("lightning")):
		Log.error("lightning", "; ".join(lightning.errors))
	weather.lightning = lightning
	SaveGame.register_section("ids", func() -> Variant: return {"next": Ids.counter()}, _load_ids)
	SaveGame.register_section("weather", weather.save_data, weather.load_data)
	SaveGame.meta_source = _meta
	SaveGame.active_slot = slot


func _weather_command(args: PackedStringArray) -> String:
	if args.size() != 1 or not weather.force(args[0], clock.now_gmin):
		return "usage: weather <%s>" % "|".join(weather.state_ids())
	return "weather set to %s" % args[0]


## The climate at engine position `pos` for the player's thermal model
## (13 §4.1, 08 §4.2, §4.4, §5, Q-170): clock hour, the weather's day and
## night offsets blended for it, height above sea level, wind speed ×
## exposure, rain intensity × rain exposure. Unconfigured parts count as
## calm, dry and no offset.
func climate_at(pos: Vector3) -> Dictionary:
	var hours := clock.clock_hours()
	var offset := 0.0
	if weather.is_configured() and player != null:
		var p := weather.params(clock.now_gmin)
		offset = player.thermal.weather_offset_c(hours, p.temp_day_c, p.temp_night_c)
	var wr := _wind_rain(pos)
	return {
		"hours": hours,
		"weather_offset_c": offset,
		"height_m": pos.y - (water.sea_level if water != null else 0.0),
		"wind_eff_ms": wr[0],
		"rain_on": wr[1],
	}


## Places a fire of type `kind` (the "fire" tuning types) at engine
## transform `xform` (09 §2, §6): named after the build piece of the same
## id when there is one, running on the game clock with the wind and rain
## at its position. Null, with the errors logged, when it cannot be built.
func add_fire(kind: String, xform: Transform3D) -> FirePlace:
	var place := FirePlace.new()
	place.uid = Ids.next()
	var piece := ContentDB.piece(StringName(kind))
	place.name_key = piece.name_key if piece != null else ""
	var recipes: Array = ContentDB.ids("recipes").map(
		func(id: String) -> RecipeDef: return ContentDB.recipe(StringName(id))
	)
	var phone := Quality.preset_id.begins_with("phone")
	var fx := ContentDB.tuning("fire_fx")
	if not place.setup(
		ContentDB.tuning("fire"), kind, fx, recipes, ContentDB.item, phone, place.uid
	):
		Log.error("fire", "; ".join(place.errors))
		place.free()
		return null
	place.clock_now = func() -> float: return clock.now_gmin
	place.weather_at = _weather_at
	add_child(place)
	place.global_transform = xform
	return place


## [wind direction (toward, Vector3), effective wind m/s, rain load] at
## engine position `pos`, as fire places and the fire spread read it.
func _weather_at(pos: Vector3) -> Array:
	var wr := _wind_rain(pos)
	return [Vector3(wind.dir.x, 0.0, wind.dir.y), wr[0], wr[1]]


## One FireSpread on the game clock, the weather at a point and the
## world's regions; its scorch marks go to the streamer's regions.
func _setup_fire_spread() -> void:
	var spread := FireSpread.new()
	spread.name = "FireSpread"
	if not spread.setup(ContentDB.tuning("fire")):
		Log.warn("fire", "; ".join(spread.errors))
		spread.free()
		return
	spread.clock_now = func() -> float: return clock.now_gmin
	spread.weather_at = _weather_at
	spread.region_of = func(pos: Vector3) -> Vector2i: return world.region_of(pos)
	if world.is_loaded:
		spread.scorched.connect(streamer.add_scorch)
	add_child(spread)
	fire_spread = spread


## [effective wind m/s (speed × exposure), rain load (intensity ×
## exposure)] at engine position `pos`.
func _wind_rain(pos: Vector3) -> Array:
	var wind_eff := 0.0
	if wind.is_configured():
		wind_eff = wind.speed_at(pos) * wind.exposure_at(pos)
	var rain_on := 0.0
	if rain.is_configured() and rain.intensity > 0.0:
		rain_on = rain.intensity * rain.exposure_at(pos)
	return [wind_eff, rain_on]


## Sleeps the player at `place` ({kind, uid, pos} with pos an engine
## position) of `enclosure` until the morning wake hour, or for `hours`
## when given (13 §6). Returns the refusal reason ("" when asleep) and
## shows its line.
func sleep_at(place: Dictionary, enclosure: float, hours := -1.0) -> String:
	if player == null:
		return "no_player"
	var r := sleep.rules
	var gmin := r.until_morning_gmin(clock.now_gmin) if hours < 0.0 else r.rest_gmin(hours)
	var refused := sleep.begin(player, clock, str(place.get("kind", "")), enclosure, gmin)
	if refused != "":
		if toasts != null and SleepSession.REFUSAL_LINES.has(refused):
			toasts.show_key(SleepSession.REFUSAL_LINES[refused])
		return refused
	_sleep_place = place.duplicate()
	_sleep_morning = hours < 0.0
	return ""


## Interact on a sleep place: the refusal line, or the sleep choice.
func _on_sleep_requested(at: Dictionary) -> void:
	var refused := sleep.refusal_for(player, clock)
	if refused != "":
		if toasts != null and SleepSession.REFUSAL_LINES.has(refused):
			toasts.show_key(SleepSession.REFUSAL_LINES[refused])
		return
	var r := sleep.rules
	var q := r.quality(str(at.get("kind", "")), float(at.get("enclosure", 0.0)))
	sleep_panel.open_for(at, r.quality_key(q), r.rest_max_h())


## Waking (13 §6): the line for the reason, the respawn point at the place,
## an autosave.
func _on_woke(reason: String) -> void:
	var line := "wake.morning" if reason == "" and _sleep_morning else ""
	if reason != "":
		line = SleepSession.WAKE_LINES.get(reason, "")
	if toasts != null and line != "":
		toasts.show_key(line)
	if player != null and not _sleep_place.is_empty():
		if int(_sleep_place.get("uid", 0)) != int(player.respawn.get("uid", -1)):
			player.wake_deaths = 0  # slept elsewhere (13 §7)
		player.wake_gmin = clock.now_gmin
		player.respawn = {
			"kind": str(_sleep_place.get("kind", "")),
			"uid": int(_sleep_place.get("uid", 0)),
			"pos": _sleep_place.get("pos", player.motor.global_position),
		}
	_sleep_place = {}
	if slot != "" and reason != "death":
		SaveGame.save_slot_async(slot)


## Health 0 (13 §7): a sleep ends, the player collapses without input and
## leaves a pack by the drop rule.
func _collapse() -> void:
	sleep.wake("death")
	_drop_pack()
	player.reads_input = false
	player.motor.move = Vector2.ZERO
	player.motor.sprint = false


## Unstuck (10 §9, pause menu): moves the player to the last safe ground
## position and drops what is carried where the player was. Refused without
## a safe position, within the damage wait, while dying or asleep (the
## stand-ins for cutscenes until they exist), and within the cooldown.
## Returns the ui key of the result.
func unstuck() -> String:
	if player == null or not player.safe.is_configured() or not player.safe.has_pos():
		return "pause.unstuck.no"
	if death.active() or sleep.active or player.since_damage_s < player.safe.damage_wait_s():
		return "pause.unstuck.no"
	if player.since_unstuck_s < player.safe.cooldown_s():
		return "pause.unstuck.wait"
	if player.held_stack != null and player.held_slot < 0:
		player.drop_held()
	player.motor.velocity = Vector3.ZERO
	player.motor.global_position = player.safe.pos
	player.motor.reset_physics_interpolation()
	player.since_unstuck_s = 0.0
	Log.info("player", "unstuck to %s" % player.safe.pos)
	return "pause.unstuck.done"


## Applies the world rules (11 §7) from now on: drain, cold and damage to
## the player's vitals, the day length to the clock (and the vitals' real
## second conversion), the on-death choice to the death rules. Without
## configured rules nothing changes.
func apply_rules() -> void:
	if not rules.is_configured():
		return
	clock.set_gmin_real_s(rules.mult("gmin_real_s"))
	if death.rules != null:
		death.rules.drop = rules.on_death()
	if player == null:
		return
	player.vitals.drain_mult = rules.mult("drain")
	player.vitals.cold_mult = rules.mult("cold")
	player.vitals.damage_mult = rules.mult("damage")
	player.tools.use.wear = rules.mult("wear")
	player.vitals.gmin_real_s = clock.gmin_real_s()


## Moves the bag contents (rule "bag": every inventory slot and a stack
## held from the world) or those and the worn items ("all") into a pack at
## the place of death, on land when the player was swimming (13 §7).
func _drop_pack() -> void:
	var rule := death.rules.drop
	if rule == "keep":
		return
	var stacks: Array = []
	if player.held_slot < 0 and player.held_stack != null:
		stacks.append(player.held_stack)
	player.release_held()
	for i in player.inventory.slots.size():
		stacks.append(player.inventory.remove(i))
	if rule == "all":
		for slot: StringName in player.equipment.worn.keys():
			stacks.append(player.equipment.unequip(slot))
	stacks = stacks.filter(func(x: Variant) -> bool: return x != null)
	if stacks.is_empty():
		return
	var at := player.motor.global_position
	if player.motor.is_swimming():
		at = land_near(
			at,
			world.height_at,
			func(p: Vector3) -> bool: return water.kind_at(p) != &"" and p.y <= water.surface_y(p)
		)
	at.y = world.height_at(at.x, at.z)
	_add_pack(Ids.next(), at, stacks)


## The nearest point on land around `pos` (rings 2 m apart, 16 directions,
## up to 128 m), or `pos` when there is none. `height_at(x, z)` gives the
## ground; `is_water(p)` tells whether ground point `p` is under water.
static func land_near(pos: Vector3, height_at: Callable, is_water: Callable) -> Vector3:
	for ring in range(1, 65):
		for k in 16:
			var a := TAU * k / 16.0
			var p := pos + Vector3(cos(a), 0.0, sin(a)) * (ring * 2.0)
			p.y = float(height_at.call(p.x, p.z))
			if not is_water.call(p):
				return p
	return pos


## Adds a pack holding `stacks` at engine position `at`; the oldest goes
## beyond the limit.
func _add_pack(uid: int, at: Vector3, stacks: Array) -> DroppedPack:
	var pack := DroppedPack.new()
	pack.uid = uid
	pack.fill(stacks)
	add_child(pack)
	pack.global_position = at
	packs.append(pack)
	while packs.size() > death.rules.max_packs():
		packs.pop_front().queue_free()
	return pack


func _save_packs() -> Variant:
	var out := []
	for pack in packs:
		if not is_instance_valid(pack) or pack.is_queued_for_deletion():
			continue
		var m := world.world_to_map(pack.global_position)
		(
			out
			. append(
				{
					"uid": pack.uid,
					"pos": [m.x, m.y, m.z],
					"ground": WorldMatch.id(world, WorldMatch.HEIGHTS),
					"items": pack.item_container().items.to_save(),
				}
			)
		)
	return out


func _load_packs(data: Variant) -> bool:
	_saved_packs = data if data is Array else []
	return true


## Puts the saved packs into the world (after it exists).
func _spawn_packs() -> void:
	for d: Variant in _saved_packs:
		if not d is Dictionary or not d.get("pos") is Array or not d.get("items") is Array:
			continue
		var stacks: Array = []
		for e: Variant in d.items:
			stacks.append(ItemStack.from_save(e, ContentDB.item) if e is Dictionary else null)
		var at := WorldMatch.place(world, d.pos, str(d.get("ground", "")))
		_add_pack(int(d.get("uid", 0)), at, stacks)
	_saved_packs = []


## After the fade to white: the player wakes at the respawn point (the start
## place without one) at the next wake hour with the return vitals, full
## stamina and no effects; the death-loop count moves on; the line shows,
## the screen fades back and the game autosaves.
func _return_from_death() -> void:
	if player == null:
		return
	var r := death.rules
	player.wake_deaths = r.count_death(player.wake_deaths, player.wake_gmin, clock.now_gmin)
	if r.offers_way_home(player.wake_deaths) and wake_choice != null:
		wake_choice.open()  # 13 §7 death loop: the choice decides where to wake
		return
	_finish_return(false)


## The rest of the return; `home` moves the respawn point to the home place
## (the start place until the forest house exists, Q-174) and resets the
## death-loop count.
func _finish_return(home: bool) -> void:
	var r := death.rules
	if home:
		player.respawn = {"kind": "home", "uid": 0, "pos": start_position()}
		player.wake_deaths = 0
	clock.set_now(r.next_wake_gmin(clock.now_gmin))
	player.wake_gmin = clock.now_gmin
	var at: Vector3 = player.respawn.get("pos", start_position())
	player.motor.global_position = at + Vector3.UP * SPAWN_LIFT_M
	player.motor.velocity = Vector3.ZERO
	player.vitals.load_save(r.return_vitals())
	player.stamina.value = player.stamina.max_value
	player.effects.load_save([], player.effects.rolls)
	player.reads_input = true
	if toasts != null:
		toasts.show_key("death.return")
	if death_fade != null:
		death_fade.fade_to(0.0, r.fade_s())
	if slot != "":
		SaveGame.save_slot_async(slot)


## `vitals <name> <v>`: sets one vital or stamina, clamped to its range.
func _vitals_command(args: PackedStringArray) -> String:
	if player == null:
		return "no player"
	var names: Array[String] = Vitals.VALUES.duplicate()
	names.append("stamina")
	if args.size() != 2 or not args[0] in names or not args[1].is_valid_float():
		return "usage: vitals <%s> <v>" % "|".join(names)
	var v := args[1].to_float()
	if args[0] == "stamina":
		player.stamina.value = clampf(v, 0.0, player.stamina.max_value)
		return "stamina set to %.2f" % player.stamina.value
	player.vitals.load_save({args[0]: v})
	return "%s set to %.2f" % [args[0], player.vitals.get(args[0])]


func _load_ids(data: Variant) -> bool:
	return data is Dictionary and (data.get("next") is int) and Ids.set_counter(data.next)


func _meta() -> Dictionary:
	return {
		"day": clock.day(),
		"clock": "%02d:%02d" % [clock.hour, clock.minute()],
		"play_seconds": int(play_seconds),
		"difficulty": rules.difficulty,
		"custom": rules.custom.duplicate(),
		"save_seed": Rng.save_seed,
	}


## Newest slot with a save, or "".
static func newest_slot() -> String:
	var best := ""
	var best_time := ""
	for s in SLOTS:
		var meta: Variant = SaveGame.read_meta(s)
		if meta is Dictionary and str(meta.get("saved_utc", "")) > best_time:
			best = s
			best_time = meta.saved_utc
	return best


## First slot without a save, or "" when all are used.
static func free_slot() -> String:
	for s in SLOTS:
		if not SaveGame.has_save(s):
			return s
	return ""
