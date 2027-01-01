extends TestCase
## Making fire in the hand: matches and lighters are struck anywhere, their
## flame lights what it is held to, the next match follows; the hints say
## what the keys do; loose things come back when they fall through the ground.

var _root: Node3D
var _p: Player
var _now := [0.0]
var _said: Array[String] = []


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_now[0] = 0.0
	_said.clear()


func after_each() -> void:
	InputRouter.placing = false
	ExploreMode.forced = false
	_root.free()


## A player with real hands, or false when the content has no bodies or no
## things to strike.
func _ready_player() -> bool:
	var cust: Variant = ContentDB.file_data("customization.json")
	var strikes: Dictionary = ContentDB.tuning("fire").get("torch", {}).get("strikes", {})
	var bodies: bool = (
		cust is Dictionary and not (cust as Dictionary).get("body_scenes", {}).is_empty()
	)
	if not bodies or strikes.is_empty():
		check(true, "skipped: the content has no bodies or nothing to strike")
		return false
	_p = Player.new()
	_p.reads_input = false
	_root.add_child(_p)
	_p.clock_now = func() -> float: return _now[0]
	_p.message.connect(func(key: String, _a: Dictionary) -> void: _said.append(key))
	return check(_p.setup(Appearance.default_of(cust), cust), ", ".join(_p.errors))


func _take(id: StringName, n := 1) -> ItemStack:
	var s := ItemStack.of(ContentDB.item(id), n, _now[0])
	_p.inventory.slots.fill(null)
	_p.inventory.slots[0] = s
	_p.select_belt(0)
	return s


func test_a_match_burns_in_the_hand_and_the_next_one_follows() -> void:
	if not _ready_player():
		return
	var box := _take(&"match", 3)
	check(_p.fire_use.strike(), "struck")
	check_eq(box.n, 2, "one is gone from the bag")
	check(_p.held_slot < 0 and TorchRules.is_lit(_p.held_stack, _now[0]), "a flame in the hand")
	check_eq(_p.ignition.igniter_of(_p.held_stack, _now[0]), _p.ignition.flame(), "it lights fires")
	_now[0] = 60.0
	_p._tick_torches()
	check(_p.held_stack == box and _p.held_slot == 0, "the rest is in the hand again")
	_p.fire_use.strike()
	_p.belt.put_away()
	check(_p.held_stack == null, "a burning match is thrown away")
	check_eq(box.n, 1, "and not put back unburnt")


func test_a_box_gives_a_burning_match_and_a_lighter_burns_itself() -> void:
	if not _ready_player():
		return
	var box := _take(&"matchbox")
	var left := box.dur
	_p.fire_use.strike()
	check_eq(box.dur, left - 1, "one match less in the box")
	check(_p.held_stack != box and _p.held_stack.def.id == ItemUse.MATCH, "a match is in the hand")
	var lighter := _take(&"lighter")
	_p.fire_use.strike()
	check(_p.held_stack == lighter and TorchRules.is_lit(lighter, _now[0]), "the lighter burns")
	check(not _p.fire_use.strike() and _p.fire_use.light_in_hand(), "again: it goes out")
	check(not TorchRules.is_lit(lighter, _now[0]) and lighter.dur > 0, "with fuel left")


func test_sparks_need_a_laid_fire() -> void:
	if not _ready_player():
		return
	_take(&"flint_steel")
	check(_p.fire_use.strike(), "taken")
	check_eq(_said, ["fire.aim"] as Array[String], "told where to use it")


func test_thin_wood_catches_from_a_flame_without_tinder() -> void:
	var ign := Ignition.new()
	if not ign.setup(ContentDB.tuning("ignition")) or not ign.bare(ign.flame()):
		check(true, "skipped: no numbers for it")
		return
	var f := FireSource.new()
	check(f.setup(ContentDB.tuning("fire"), "campfire"), ", ".join(f.errors))
	FireLay.give(f)
	check(f.tinder.size() > 0 and f.kindling.size() > 0 and f.fuel.size() > 0, "laid from nothing")
	f.tinder = []
	var inv := Inventory.new()
	check_eq(FireLay.missing(f, inv), "fire.needs_tinder", "sparks need tinder")
	check_eq(FireLay.missing(f, inv, true), "", "a flame does not")
	check(not f.ignite(0.0) and f.ignite(0.0, true), "it burns")
	check_eq(f.state, FireSource.State.BURNING, "at once")
	var logs := FireSource.new()
	logs.setup(ContentDB.tuning("fire"), "campfire")
	FireLay.give(logs)
	logs.tinder = []
	logs.kindling = []
	check_eq(FireLay.missing(logs, inv, true), "fire.needs_kindling", "thick wood alone: no")
	f.free()
	logs.free()


func test_the_hints_name_a_key_for_every_item() -> void:
	if not _ready_player():
		return
	check(ItemUse.hints(_p).is_empty(), "empty hands")
	for id: String in ContentDB.ids("items"):
		_take(StringName(id))
		if _p.held_stack == null:
			continue
		var lines := ItemUse.hints(_p)
		check(not lines.is_empty(), "%s says something" % id)
		for line: Array in lines:
			var words := String(TranslationServer.translate(line[1]))
			check(words != line[1] and words != "", "%s: '%s' is in the texts" % [id, line[1]])


func test_a_flame_is_held_to_what_burns() -> void:
	if not _ready_player():
		return
	_p.process_mode = Node.PROCESS_MODE_DISABLED  # no ground here, and a still view
	var candle := WorldItem.new()
	candle.setup(ItemStack.of(ContentDB.item(&"candle")))
	candle.freeze = true
	_root.add_child(candle)
	candle.global_position = _p.cam.global_position + _p.cam.aim_dir() * 1.0
	await tree.physics_frame
	await tree.physics_frame
	_take(&"match", 2)
	_p.fire_use.strike()
	check(_p.fire_use.touch(), "it catches")
	check(TorchRules.is_lit(candle.stack, _now[0]) and candle.flame != null, "the candle burns")


func test_a_thing_that_fell_through_the_ground_comes_back() -> void:
	var w := WorldItem.new()
	w.setup(ItemStack.of(ContentDB.item(StringName(str(ContentDB.ids("items")[0])))))
	w.ground_at = func(_x: float, _z: float) -> float: return 5.0
	_root.add_child(w)
	w.global_position = Vector3(3.0, 1.0, 0.0)
	w.linear_velocity = Vector3(0.0, -3.0, 0.0)
	w._physics_process(0.016)
	check(w.global_position.y < 2.0, "slowly under the ground, as in a cave: it stays")
	w.linear_velocity = Vector3(0.0, -20.0, 0.0)
	w._physics_process(0.016)
	check(w.global_position.y >= 5.0, "falling for good: back on top")
	check_eq(w.linear_velocity, Vector3.ZERO, "and at rest")
