extends TestCase
## Fire panel display (09 §7) with made-up numbers: open paused and close
## by back, the state word and warnings, the fuel bar, the lay slots, grill
## progress, the pot's water and boiling, the Light button and its chance
## word; the bag beside it: adding from a bag slot, taking the grill piece
## and the pot into the bag, no room; Light through the player's attempt;
## the Smother hold, cancelled, and refused on a big fire.

const VIS := preload("res://src/tests/test_fire_visual.gd")
const COOK := preload("res://src/tests/test_fire_cooking.gd")
const IGN := preload("res://src/tests/test_fire_ignition.gd")
const VIEW := {
	"burning_words": ["small", "small", "small", "steady", "roaring"],
	"chance_likely_pct": 70.0,
	"chance_uncertain_pct": 30.0,
	"smother_hold_s": 4.0,
	"place_radius_m": 0.6,
}

var _root: Node3D
var _ui: FirePanel
var _place: FirePlace
var _items := {}
var _held: Array = [null]
var _weather := [Vector3.ZERO, 0.0, 0.0]
var _inv: Inventory
var _messages: Array[String] = []


func before_each() -> void:
	if Game.current != null:
		await App.show_title()
	_held = [null]
	_weather = [Vector3.ZERO, 0.0, 0.0]
	_root = Node3D.new()
	tree.root.add_child(_root)
	var cfg := VIS.FIRE.duplicate(true)
	cfg.merge(VIEW)
	cfg.types.pit.grill = 2
	cfg.types.pit.pot = 1
	var item_of := func(id: StringName) -> ItemDef: return _items.get(String(id))
	_item("raw", 0.0, "")
	var pot := _item("pot", 0.0, "")
	pot.effect = {"kind": "container", "liters": 2.0}
	var recipes := [COOK.new()._recipe("k_raw", "raw", 1, "pit", "gmin")]
	_place = FirePlace.new()
	_root.add_child(_place)
	check(_place.setup(cfg, "pit", VIS.FX, recipes, item_of), ", ".join(_place.errors))
	_place.weather_at = func(_pos: Vector3) -> Array: return _weather
	var view := FireView.new()
	check(view.setup(cfg, IGN.CFG), ", ".join(view.errors))
	var ign := Ignition.new()
	check(ign.setup(IGN.CFG), ", ".join(ign.errors))
	_inv = Inventory.new()
	check(_inv.setup({"base_slots": 4, "belt_slots": 2, "base_kg": 12}), ", ".join(_inv.errors))
	_messages.clear()
	_ui = FirePanel.new()
	_ui.message.connect(func(key: String, _a: Dictionary) -> void: _messages.append(key))
	_ui.item_of = item_of
	_ui.held_of = func() -> ItemStack: return _held[0]
	tree.root.add_child(_ui)
	_ui.open_for(_place, view, ign, _inv)


func after_each() -> void:
	if is_instance_valid(_ui):
		_ui.free()
	_root.free()
	UiState.reset()
	tree.paused = false


func _item(id: String, gmin: float, cls: String) -> ItemDef:
	if not _items.has(id):
		var d := ItemDef.new()
		d.id = StringName(id)
		d.name_key = "item." + id
		d.stack = 10
		d.fuel_gmin = gmin
		d.fuel_class = StringName(cls)
		_items[id] = d
	return _items[id]


func test_opens_paused_and_closes_by_back() -> void:
	check(_ui.visible and tree.paused, "open and paused")
	check_eq(UiState.panel, FirePanel.KIND)
	check_eq(_ui.kindling_buttons.size(), 2, "kindling_max slots")
	check_eq(_ui.grill_buttons.size(), 2, "the type's grill slots")
	check(_ui.pot_button.visible, "a pot slot")
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.visible and not tree.paused, "closed")
	check(UiState.playing(), "back to the game")


func test_shows_the_lay_and_the_fuel() -> void:
	var f := _place.fire
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("twig", 5.0, "K"))
	f.add(_item("wood", 20.0, "F"))
	_ui.refresh()
	check_eq(_ui.state_label.text, "fire.state.laid", "state word key")
	check_eq(_ui.tinder_button.text, tr("item.bark"), "tinder shown")
	check_eq(_ui.kindling_buttons[0].text, tr("item.twig"), "first kindling")
	check_eq(_ui.kindling_buttons[1].text, "", "second empty")
	check_near(_ui.fuel_bar.value, FireView.fuel_share(f), 1e-6, "fuel share")
	check(_ui.fuel_bar.value > 0.0 and not _ui.fuel_bar.show_percentage, "no digits")


func test_shows_warnings() -> void:
	_place.fire.add(_item("bark", 2.0, "T"))
	_weather = [Vector3.FORWARD, 9.0, 1.0]
	_ui.refresh()
	var shown := PackedStringArray()
	for l: Label in _ui.warnings.get_children():
		shown.append(l.text)
	var want := _ui.view.warning_keys(_place.fire, 9.0, 1.0)
	check(not want.is_empty(), "the weather warns")
	check_eq(shown, want, "every warning shown")


func test_shows_grill_progress_and_the_pot() -> void:
	var c := _place.fire.cooking
	check(c.put(1, ItemStack.of(_item("raw", 0.0, ""))), "on the grill")
	c.grill[1].gmin = 5.0
	var pot := ItemStack.of(_items.pot)
	pot.liters = 1.0
	check(c.put_pot(0, pot), "pot on")
	_ui.refresh()
	check_eq(_ui.grill_buttons[1].text, tr("item.raw"), "the piece shown")
	check_near(_ui.grill_bars[1].value, 0.5, 1e-6, "half its recipe time")
	check_near(_ui.grill_bars[0].value, 0.0, 1e-6, "empty slot")
	check_near(_ui.pot_bar.value, 0.5, 1e-6, "half full")
	check_eq(_ui.pot_label.text, "", "not boiling on a cold fire")
	(c.pots[0].stack as ItemStack).clean = true
	_ui.refresh()
	check_eq(_ui.pot_label.text, "fire.boiled", "boiled")


func test_light_button_and_chance_word() -> void:
	_ui.refresh()
	check(_ui.light_button.disabled, "no igniter: disabled")
	var spark := ItemStack.of(_item("spark", 0.0, ""))
	spark.dur = 2
	_held[0] = spark
	_ui.refresh()
	check(_ui.light_button.disabled and _ui.needs_label.visible, "nothing laid: says so")
	check_eq(_ui.needs_label.text, tr("fire.needs_kindling"), "what it needs first")
	_place.fire.add(_item("bark", 2.0, "T"))
	_place.fire.add(_item("twig", 5.0, "K"))
	_held[0] = null
	_ui.refresh()
	check(_ui.light_button.disabled and _ui.needs_label.visible, "now an igniter")
	_inv.slots[0] = spark
	_ui.refresh()
	check(not _ui.light_button.disabled, "one in the bag is enough")
	_inv.slots[0] = null
	_held[0] = spark
	_ui.refresh()
	check(not _ui.light_button.disabled, "igniter on a laid fire")
	check(not _ui.needs_label.visible, "nothing missing")
	var pct := _ui.ignition.chance("spark", 0.0, 0.0, 0.0, "bark")
	check(
		_ui.light_button.text.ends_with(tr(_ui.view.chance_key(pct))),
		"chance word: " + _ui.light_button.text
	)
	_place.fire.ignite(0.0)
	_ui.refresh()
	check(_ui.light_button.disabled, "not laid: disabled")


func test_shows_the_bag_and_adds_from_it() -> void:
	check_eq(_ui.bag_buttons.size(), 4, "belt and bag")
	check_eq(_ui.bag_belt.get_child_count(), 2, "belt row")
	_inv.slots[3] = ItemStack.of(_item("wood", 20.0, "F"), 3)
	_inv.slots[2] = ItemStack.of(_item("bark", 2.0, "T"), 1)
	_ui.refresh()
	check_eq(_ui.bag_buttons[3].text, InventoryUi.stack_text(_inv.slots[3]), "shown")
	_ui.add_from_bag(3)
	check_eq((_inv.slots[3] as ItemStack).n, 2, "one piece used")
	check_eq(_place.fire.fuel.size(), 1, "on the fire")
	check(_ui.bag_buttons[3].text.ends_with("2"), "refreshed: " + _ui.bag_buttons[3].text)
	_ui.add_from_bag(2)
	check(_inv.slots[2] == null, "the last piece leaves the slot")
	check_eq(_ui.tinder_button.text, tr("item.bark"), "tinder shown")
	_inv.slots[2] = ItemStack.of(_item("bark", 2.0, "T"), 1)
	_ui.add_from_bag(2)
	check_eq(_messages, ["fire.full"] as Array[String], "refusal told")
	check_eq((_inv.slots[2] as ItemStack).n, 1, "nothing used")


func test_takes_grill_and_pot_into_the_bag() -> void:
	var c := _place.fire.cooking
	c.put(0, ItemStack.of(_items.raw))
	var pot := ItemStack.of(_items.pot)
	pot.liters = 1.5
	c.put_pot(0, pot)
	_ui.refresh()
	_ui.grill_buttons[0].pressed.emit()
	check(c.grill[0].is_empty(), "off the grill")
	check_eq(_inv.count_of(&"raw"), 1, "in the bag")
	_ui.pot_button.pressed.emit()
	check(c.pots[0].is_empty(), "the pot is off")
	var taken: ItemStack = null
	for x: Variant in _inv.slots:
		if x != null and (x as ItemStack).def.id == &"pot":
			taken = x
	check(taken != null and is_equal_approx(taken.liters, 1.5), "with its water")


func test_no_room_leaves_it_on_the_fire() -> void:
	var full := _item("stone", 0.0, "")
	full.stack = 1
	for i in _inv.slots.size():
		_inv.slots[i] = ItemStack.of(full)
	var c := _place.fire.cooking
	c.put(1, ItemStack.of(_items.raw))
	c.grill[1].gmin = 3.0
	_ui.take_grill(1)
	check(not c.grill[1].is_empty() and is_equal_approx(c.grill[1].gmin, 3.0), "still cooking")
	check_eq(_messages, ["msg.no_room"] as Array[String], "told")


func test_light_asks_for_one_attempt() -> void:
	var asked := []
	_ui.light_with = func(p: FirePlace) -> void: asked.append(p)
	_ui.light_button.pressed.emit()
	check(asked.size() == 1 and asked[0] == _place, "one attempt on this fire")


func _burning() -> FireSource:
	var f := _place.fire
	f.add(_item("bark", 2.0, "T"))
	f.add(_item("twig", 5.0, "K"))
	f.ignite(0.0)
	f.advance_to(3.0)
	check_eq(f.state, FireSource.State.BURNING, "burning on kindling")
	_ui.clock_now = func() -> float: return 3.0
	_ui.refresh()
	return f


func test_smother_after_the_hold() -> void:
	_ui.refresh()
	check(_ui.smother_button.disabled, "nothing to smother")
	var f := _burning()
	check(not _ui.smother_button.disabled, "a burning fire")
	_ui.smother_button.button_down.emit()
	_ui._process(1.0)
	check_near(_ui.smother_bar.value, 0.25, 1e-6, "the hold shows")
	check_eq(f.state, FireSource.State.BURNING, "not yet")
	_ui._process(3.0)
	check_eq(f.state, FireSource.State.EMBERS, "smothered")
	check_near(_ui.smother_bar.value, 0.0, 1e-6, "hold reset")


func test_only_a_cold_clear_fire_of_the_player_is_taken_apart() -> void:
	check(not _ui.pack_button.visible, "not one that belongs to the place")
	var asked := [0]
	_place.packed.connect(func() -> void: asked[0] += 1)
	_place.can_pack = true
	_ui.refresh()
	check(_ui.pack_button.visible and not _ui.pack_button.disabled, "cold and clear")
	_place.fire.cooking.put_pot(0, ItemStack.of(_items["pot"], 1))
	_ui.refresh()
	check(_ui.pack_button.disabled, "a pot stands on it")
	_place.fire.cooking.take_pot(0)
	_place.fire.state = FireSource.State.BURNING
	_ui.refresh()
	check(_ui.pack_button.disabled, "it burns")
	_place.fire.state = FireSource.State.OUT
	_ui.refresh()
	_ui.pack_button.pressed.emit()
	check_eq(asked[0], 1)
	check(not _ui.visible and not tree.paused, "closed first")


func test_letting_go_cancels_the_smother() -> void:
	var f := _burning()
	_ui.smother_button.button_down.emit()
	_ui._process(3.0)
	_ui.smother_button.button_up.emit()
	_ui._process(3.0)
	check_eq(f.state, FireSource.State.BURNING, "still burning")


func test_a_big_fire_is_not_smothered() -> void:
	var f := _burning()
	for i in 3:
		f.add(_item("wood", 20.0, "F"))
	check(f.heat_level() > 2, "too big")
	_ui.smother_button.button_down.emit()
	_ui._process(5.0)
	check_eq(f.state, FireSource.State.BURNING, "still burning")
	check_eq(_messages, ["fire.too_big"] as Array[String], "told")


func test_the_next_working_fire_has_its_button_too() -> void:
	var rows := FireWorkRows.new()
	var slot_of := func(parent: Control) -> Button:
		var b := Button.new()
		parent.add_child(b)
		return b
	for slots: int in [2, 1]:
		var work := FireWork.new()
		work.inputs.resize(slots)
		rows.build(work, slot_of)
		check_eq(rows.input_buttons.size(), slots, "one button for each slot")
		check(not rows.hands_button.is_queued_for_deletion(), "the button stays")
		check(rows.hands_button.get_parent() == rows, "in its place")
	check_eq(rows.get_child_count(), 4, "nothing of the first fire is left")
	rows.free()
