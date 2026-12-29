extends TestCase
## The player at a fire (09 §5) with made-up fire numbers: a tap runs the
## quick action and keeps the hands and bag right, hands-back go to the bag,
## messages show, an igniter lights after its time (leaving stops it), a hold
## without one asks for the panel.

const VIS := preload("res://src/tests/test_fire_visual.gd")
const IGN := preload("res://src/tests/test_fire_ignition.gd")

var _root: Node3D
var _player: Player
var _place: FirePlace
var _items := {}
var _messages: Array[String] = []


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_messages.clear()
	UiState.reset()


func after_each() -> void:
	_root.free()
	UiState.reset()


func _item(id: String, gmin := 0.0, cls := "") -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.stack = 10
		d.fuel_gmin = gmin
		d.fuel_class = StringName(cls)
		_items[id] = d
	return _items[id]


## A still player focusing a fire place; false when the content has no
## body scenes. The fire's charcoal is the content's first item.
func _ready_scene() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	if not cust is Dictionary or (cust as Dictionary).get("body_scenes", {}).is_empty():
		check(true, "skipped: content has no body scenes")
		return false
	_player = Player.new()
	_player.reads_input = false
	_root.add_child(_player)
	if not check(_player.setup(Appearance.default_of(cust), cust), ", ".join(_player.errors)):
		return false
	_player.motor.process_mode = Node.PROCESS_MODE_DISABLED
	_player.clock_now = func() -> float: return 0.0
	_player.interactor.reach_m = 0.0  # focus set by the test
	_player.message.connect(func(key: String, _args: Dictionary) -> void: _messages.append(key))
	var cfg := VIS.FIRE.duplicate(true)
	cfg.place_radius_m = 0.6
	cfg.charcoal_item = str(ContentDB.ids("items")[0])
	_place = FirePlace.new()
	_root.add_child(_place)
	var item_of := func(id: StringName) -> ItemDef:
		return _items[String(id)] if _items.has(String(id)) else ContentDB.item(id)
	check(_place.setup(cfg, "pit", VIS.FX, [], item_of), ", ".join(_place.errors))
	_player.interactor.focused = _place.interactable
	var ign := IGN.CFG.duplicate(true)
	ign.max_chance = 100.0
	ign.igniters.spark.chance = 200.0
	ign.igniters.spark.hold_s = 0.5
	check(_player.ignition.setup(ign), ", ".join(_player.ignition.errors))
	return true


func _hold_in_hands(s: ItemStack) -> void:
	_player.held_stack = s
	_player.held_slot = -1


func _lay() -> void:
	_place.fire.add(_item("bark", 2.0, "T"))
	_place.fire.add(_item("twig", 5.0, "K"))


func test_a_tap_adds_fuel_from_the_hands_or_the_bag() -> void:
	if not _ready_scene():
		return
	var bark := ItemStack.of(_item("bark", 2.0, "T"))
	_hold_in_hands(bark)
	check(_player.fire_use.tap(), "the fire took the tap")
	check_eq(_place.fire.tinder.size(), 2, "tinder laid")
	check(_player.held_stack == null, "the last piece left the hands")
	var twigs := ItemStack.of(_item("twig", 5.0, "K"), 3)
	_player.inventory.slots[0] = twigs
	_player.held_stack = twigs
	_player.held_slot = 0
	_player.fire_use.tap()
	check_eq((_player.inventory.slots[0] as ItemStack).n, 2, "one taken from the bag slot")
	check(_player.held_stack == twigs, "still held")


func test_a_refusal_shows_its_message() -> void:
	if not _ready_scene():
		return
	_place.fire.add(_item("bark", 2.0, "T"))
	var bark := ItemStack.of(_item("bark", 2.0, "T"), 2)
	_hold_in_hands(bark)
	_player.fire_use.tap()
	check_eq(_messages, ["fire.full"] as Array[String], "the tinder slot is taken")
	check_eq(bark.n, 2, "nothing used")


func test_empty_hands_take_charcoal_into_the_bag() -> void:
	if not _ready_scene():
		return
	_place.fire.charcoal = 2
	_player.fire_use.tap()
	var stored := 0
	for s: Variant in _player.inventory.slots:
		if s != null and (s as ItemStack).def.id == _place.fire.charcoal_item:
			stored += (s as ItemStack).n
	check_eq(stored, 2, "in the bag")
	check_eq(_place.fire.charcoal, 0, "taken from the fire")


func test_a_hold_without_an_igniter_asks_for_the_panel() -> void:
	if not _ready_scene():
		return
	var asked := []
	_player.fire_panel_requested.connect(func(p: FirePlace) -> void: asked.append(p))
	check(_player.fire_use.hold(), "taken")
	check(asked.size() == 1 and asked[0] == _place, "the panel of this fire")


func test_a_hold_with_an_igniter_lights_after_its_time() -> void:
	if not _ready_scene():
		return
	_lay()
	var spark := ItemStack.of(_item("spark"))
	spark.dur = 2
	_hold_in_hands(spark)
	var stamina := _player.stamina.value
	var struck: Array[String] = []
	_player.fire_use.striking.connect(func(id: String, _at: Vector3) -> void: struck.append(id))
	_player.fire_use.hold()
	await tree.physics_frame
	check_eq(_place.fire.state, FireSource.State.LAID, "not before the hold time")
	for i in 40:
		await tree.physics_frame
	check_eq(_place.fire.state, FireSource.State.IGNITING, "lit after 0.5 s in all")
	check_eq(_messages, ["fire.caught"] as Array[String], "told")
	check_eq(spark.dur, 1, "the igniter paid")
	check_eq(struck, ["spark"] as Array[String], "struck once")
	check(_player.stamina.value < stamina, "stamina paid")


func test_a_short_press_lights_from_the_bag() -> void:
	if not _ready_scene():
		return
	var spark := ItemStack.of(_item("spark"))
	spark.dur = 2
	_hold_in_hands(spark)
	_player.fire_use.show_prompt()
	check_eq(_place.interactable.primary_key, "prompt.light", "the prompt offers it")
	_player.fire_use.tap()
	check_eq(_messages, ["fire.needs_kindling"] as Array[String], "no wood: told at once")
	_player.inventory.slots[0] = ItemStack.of(_item("twig", 5.0, "K"), 9)
	_player.fire_use.tap()
	check_eq(_messages[-1], "fire.needs_tinder", "nothing dry: told at once")
	check(not _player.fire_use.lighting() and spark.dur == 2, "nothing started, nothing paid")
	check_eq(_player.inventory.count_of(&"twig"), 9, "nothing used")
	_player.inventory.slots[1] = ItemStack.of(_item("bark", 2.0, "T"), 3)
	_player.fire_use.tap()
	check(_player.fire_use.lighting(), "it works by itself now")
	check_eq(_player.inventory.count_of(&"bark"), 2, "one tinder out of the bag")
	check(_player.inventory.count_of(&"twig") < 9, "and kindling")
	for i in 10:
		await tree.physics_frame
	var share := float(_player.fire_use.info().left)
	check(share > 0.0 and share < 1.0, "its progress: %.2f" % share)
	_player.fire_use.tap()
	check(float(_player.fire_use.info().left) >= share, "pressing again changes nothing")
	for i in 30:
		await tree.physics_frame
	check_eq(_place.fire.state, FireSource.State.IGNITING, "lit")
	check(_player.fire_use.info().is_empty(), "no progress any more")


func test_leaving_or_putting_it_away_stops_the_lighting() -> void:
	if not _ready_scene():
		return
	_lay()
	var spark := ItemStack.of(_item("spark"))
	spark.dur = 2
	_hold_in_hands(spark)
	_player.fire_use.tap()
	_player.release_held()
	await tree.physics_frame
	check(not _player.fire_use.lighting(), "put away")
	_hold_in_hands(spark)
	_player.fire_use.tap()
	_place.position.x += PlayerFireUse.LEAVE_M + 1.0
	await tree.physics_frame
	check(not _player.fire_use.lighting(), "too far")
	check_eq(_place.fire.state, FireSource.State.LAID, "no attempt")
	check_eq(spark.dur, 2, "nothing paid")


## A burning fire at game minute 5 (lit at 0 on 2 minutes of tinder) and
## a carry hold of 0.5 s.
func _burning_fire() -> void:
	_place.fire.add(_item("bark", 2.0, "T"))
	_place.fire.add(_item("twig", 30.0, "K"))
	_place.fire.ignite(0.0)
	_place.fire.advance_to(5.0)
	_place.clock_now = func() -> float: return 5.0
	_player.clock_now = func() -> float: return 5.0
	var ign := _player.ignition._cfg.duplicate(true)
	ign.carry_hold_s = 0.5
	check(_player.ignition.setup(ign), ", ".join(_player.ignition.errors))
	check_eq(_place.fire.state, FireSource.State.BURNING, "burning")


func test_a_hold_with_the_carry_item_takes_a_flame() -> void:
	if not _ready_scene():
		return
	_burning_fire()
	var carry := _item(str(_player.ignition._cfg.carry_item))
	_player.inventory.slots[0] = ItemStack.of(carry, 3)
	_player.select_belt(0)
	var asked := []
	_player.fire_panel_requested.connect(func(p: FirePlace) -> void: asked.append(p))
	check(_player.fire_use.hold(), "taken")
	check(_player.fire_use.lighting() and asked.is_empty(), "a hold, not the panel")
	for i in 40:
		await tree.physics_frame
	var lit := _player.held_stack
	check(lit != null and lit.n == 1 and lit.lit_until > 5.0, "one lit unit in the hands")
	check_eq(_player.held_slot, -1, "split off its slot")
	check_eq((_player.inventory.slots[0] as ItemStack).n, 2, "the rest stays in the bag")
	var single := ItemStack.of(carry, 1)
	_hold_in_hands(single)
	_player.fire_use.hold()
	for i in 40:
		await tree.physics_frame
	check(_player.held_stack == single and single.lit_until > 5.0, "a single unit lit in place")


func test_a_flame_hold_from_the_world_keeps_the_rest_and_needs_the_fire() -> void:
	if not _ready_scene():
		return
	_burning_fire()
	var carry := _item(str(_player.ignition._cfg.carry_item))
	var pair := ItemStack.of(carry, 2)
	_hold_in_hands(pair)
	_player.fire_use.hold()
	for i in 40:
		await tree.physics_frame
	check(_player.held_stack != pair and _player.held_stack.n == 1, "one lit unit held")
	check_eq(_player.inventory.count_of(carry.id), 1, "the rest went to the bag")
	var more := ItemStack.of(carry, 1)
	_hold_in_hands(more)
	_player.fire_use.hold()
	_place.fire.smother(5.0)  # the fire stops burning before the end
	for i in 40:
		await tree.physics_frame
	check(more.lit_until <= 5.0, "no flame from a fire that went down")


func test_a_hold_with_an_unlit_torch_lights_one_torch() -> void:
	if not _ready_scene():
		return
	_burning_fire()
	var cfg: Dictionary = ContentDB.tuning("fire").get("torch", {})
	check(_player.torch_rules.setup(cfg), "the content's torch")
	var torch := _item(str(cfg.get("item", "")))
	_player.inventory.slots[0] = ItemStack.of(torch, 2)
	_player.select_belt(0)
	check(_player.fire_use.hold() and _player.fire_use.lighting(), "a flame hold")
	for i in 40:
		await tree.physics_frame
	var lit := _player.held_stack
	check(lit != null and lit.n == 1 and TorchRules.is_lit(lit, 5.0), "one lit torch in hand")
	check_near(lit.lit_until, 5.0 + float(cfg.get("burn_gmin", 0.0)), 1e-6, "its full burn")
	check(not TorchRules.is_lit(_player.inventory.slots[0], 5.0), "the other stays unlit")
	_player.fire_use.hold()
	check(not _player.fire_use.lighting(), "a lit torch takes no flame")


func test_an_attempt_from_the_panel_lights_at_once() -> void:
	if not _ready_scene():
		return
	_lay()
	var spark := ItemStack.of(_item("spark"))
	spark.dur = 2
	_hold_in_hands(spark)
	_player.fire_use.attempt(_place)
	check_eq(_place.fire.state, FireSource.State.IGNITING, "lit without a hold")
	check_eq(spark.dur, 1, "the igniter paid")
	_place.fire.state = FireSource.State.LAID
	_player.held_stack = null
	_player.fire_use.attempt(_place)
	check_eq(_messages, ["fire.caught"] as Array[String], "no igniter: nothing")
	_player.inventory.slots[2] = spark
	_player.fire_use.attempt(_place)
	check_eq(_place.fire.state, FireSource.State.IGNITING, "with the one in the bag")
	check(_player.inventory.slots[2] == null, "its last use")


func test_a_lamp_is_filled_and_lit_in_the_hands_and_put_out_again() -> void:
	if not _ready_scene():
		return
	var cfg := {
		"item": "brand",
		"burn_gmin": 50.0,
		"out_gmin": 3.0,
		"rain_above": 0.4,
		"level": 2,
		"ground_reach_m": 0.5,
		"lit_with": ["spark"],
		"lamps": {"lamp": {"fuel_item": str(ContentDB.ids("items")[0])}},
	}
	check(_player.torch_rules.setup(cfg), ", ".join(_player.torch_rules.errors))
	var def := _item("lamp")
	def.tool = ItemDef.Tool.new()
	def.tool.durability = 100
	var lamp := ItemStack.of(def)
	lamp.dur = 0
	var use := _player.fire_use
	check(not use.light_in_hand(), "empty hands: not its business")
	_hold_in_hands(lamp)
	check(use.light_in_hand(), "it takes the press")
	check_eq(_messages, ["msg.no_flame"] as Array[String], "nothing to light it with")
	var spark := ItemStack.of(_item("spark"))
	spark.dur = 2
	_player.inventory.slots[4] = spark
	check(use.light_in_hand())
	check_eq(_messages[-1], "msg.no_ammo", "no fuel")
	check_eq(spark.dur, 2, "nothing was struck")
	_player.inventory.slots[5] = ItemStack.of(ContentDB.item(ContentDB.ids("items")[0]), 1)
	check(use.light_in_hand())
	check(TorchRules.is_lit(lamp, 0.0), "lit")
	check_near(lamp.lit_until, 100.0, 1e-6, "full")
	check_eq(spark.dur, 1, "struck once")
	check(_player.inventory.slots[5] == null, "its fuel is used")
	check(use.light_in_hand())
	check(not TorchRules.is_lit(lamp, 0.0) and lamp.dur == 100, "put out, the fuel stays")
