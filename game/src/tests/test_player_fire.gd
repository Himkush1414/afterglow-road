extends TestCase
## The player at a fire (09 §5) with made-up fire numbers: a tap runs the
## quick action and keeps the hands and bag right, hands-back go to the bag,
## messages show, a hold lights with an igniter after its hold time (letting
## go cancels) or asks for the panel.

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
	_place.fire.add(_item("bark", 2.0, "T"))
	var spark := ItemStack.of(_item("spark"))
	spark.dur = 2
	_hold_in_hands(spark)
	var stamina := _player.stamina.value
	_player.fire_use.hold()
	await tree.physics_frame
	check_eq(_place.fire.state, FireSource.State.LAID, "not before the hold time")
	for i in 20:
		await tree.physics_frame
	check_eq(_place.fire.state, FireSource.State.IGNITING, "lit after 0.5 s in all")
	check_eq(_messages, ["fire.caught"] as Array[String], "told")
	check_eq(spark.dur, 1, "the igniter paid")
	check(_player.stamina.value < stamina, "stamina paid")


func test_letting_go_cancels_the_lighting() -> void:
	if not _ready_scene():
		return
	_place.fire.add(_item("bark", 2.0, "T"))
	var spark := ItemStack.of(_item("spark"))
	spark.dur = 2
	_hold_in_hands(spark)
	_player.reads_input = true
	_player.fire_use.hold()
	InputRouter.intent.emit(&"interact", &"release")
	_player.reads_input = false
	for i in 20:
		await tree.physics_frame
	check_eq(_place.fire.state, FireSource.State.LAID, "no attempt")
	check_eq(spark.dur, 2, "nothing paid")


func test_an_attempt_from_the_panel_lights_at_once() -> void:
	if not _ready_scene():
		return
	_place.fire.add(_item("bark", 2.0, "T"))
	var spark := ItemStack.of(_item("spark"))
	spark.dur = 2
	_hold_in_hands(spark)
	_player.fire_use.attempt(_place)
	check_eq(_place.fire.state, FireSource.State.IGNITING, "lit without a hold")
	check_eq(spark.dur, 1, "the igniter paid")
	_player.held_stack = null
	_player.fire_use.attempt(_place)
	check_eq(_messages, ["fire.caught"] as Array[String], "empty hands: nothing")
