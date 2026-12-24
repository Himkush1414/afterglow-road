extends TestCase
## The panel of the mixing trough (15 §4.5) with made-up numbers.

const MIX := preload("res://src/tests/test_trough_mix.gd")

var _ui: TroughPanel
var _mix: TroughMix
var _inv: Inventory
var _items := {}
var _messages: Array[String] = []
var _now := 0.0


func before_each() -> void:
	if Game.current != null:
		await App.show_title()
	_now = 0.0
	_items.clear()
	_messages.clear()
	for id: String in ["lime", "grit", "wood", "can"]:
		var d := ItemDef.new()
		d.id = StringName(id)
		d.name_key = "item." + id
		d.stack = 10
		d.weight_kg = 0.1
		_items[d.id] = d
	_items[&"can"].stack = 1
	_items[&"can"].effect = {"kind": "container", "liters": 3.0}
	_inv = Inventory.new()
	check(_inv.setup({"base_slots": 4, "belt_slots": 2, "base_kg": 12}), ", ".join(_inv.errors))
	var r := RecipeDef.new()
	r.qty = 4
	r.time = 10.0
	r.inputs = [
		[{"item": "lime", "qty": 1}], [{"item": "grit", "qty": 2}], [{"item": "rain", "qty": 2}]
	]
	_mix = TroughMix.new()
	check(_mix.setup(r, MIX.CFG), "setup")
	_ui = TroughPanel.new()
	_ui.item_of = func(id: StringName) -> ItemDef: return _items.get(id)
	_ui.clock_now = func() -> float: return _now
	_ui.message.connect(func(key: String, _a: Dictionary) -> void: _messages.append(key))
	tree.root.add_child(_ui)
	_ui.open_for(_mix, _inv)


func after_each() -> void:
	if is_instance_valid(_ui):
		_ui.free()
	UiState.reset()
	tree.paused = false


func _give(id: StringName, n: int) -> ItemStack:
	var s := ItemStack.of(_items[id], n)
	_inv.take(s, false)
	return s


func _slot_of(id: StringName) -> int:
	for i in _inv.slots.size():
		if _inv.slots[i] != null and _inv.slots[i].def.id == id:
			return i
	return -1


func test_open_and_close() -> void:
	check(_ui.visible and tree.paused, "open and paused")
	check_eq(_ui.state_label.text, TroughMix.MISSING)
	check(_ui.mix_button.disabled, "nothing to mix")
	check_eq((_ui.slots[&"grit"] as Button).text, "item.grit", "an empty slot says what it is for")
	InputRouter.intent.emit(&"back", &"press")
	check(not _ui.visible and not tree.paused, "closed")


func test_materials_go_in_and_out() -> void:
	_give(&"grit", 5)
	_give(&"wood", 1)
	_ui.add_from_bag(_slot_of(&"grit"))
	check_eq([_inv.count_of(&"grit"), _mix.stores[&"grit"]], [0, 5])
	_ui.add_from_bag(_slot_of(&"wood"))
	check_eq(_inv.count_of(&"wood"), 1, "wood stays in the bag")
	_ui.take(&"grit")
	check_eq([_inv.count_of(&"grit"), _mix.stores], [5, {}], "back in the bag")


func test_nothing_is_lost_without_room() -> void:
	_give(&"grit", 5)
	_ui.add_from_bag(_slot_of(&"grit"))
	for i in _inv.slots.size():
		_inv.slots[i] = ItemStack.of(_items[&"wood"], 10)
	_ui.take(&"grit")
	check_eq([_mix.stores[&"grit"], _messages], [5, ["msg.no_room"]])


func test_water_is_poured_in() -> void:
	var can := _give(&"can", 1)
	can = _inv.slots[_slot_of(&"can")]
	WaterRules.fill(can, true)
	_ui.add_from_bag(_slot_of(&"can"))
	check_eq([_mix.water_l, can.liters, can.clean], [3.0, 0.0, false], "all of it")
	WaterRules.fill(can, true)
	_ui.add_from_bag(_slot_of(&"can"))
	check_eq([_mix.water_l, can.liters, can.clean], [4.0, 2.0, true], "what has room")
	check_near(_ui.water_bar.value, 1.0, 0.001)


func test_mix_is_held_down() -> void:
	_give(&"lime", 1)
	_give(&"grit", 2)
	_ui.add_from_bag(_slot_of(&"lime"))
	_ui.add_from_bag(_slot_of(&"grit"))
	_mix.pour(2.0)
	_ui.refresh()
	check(not _ui.mix_button.disabled, "ready")
	var done := [0]
	_ui.mixed.connect(func() -> void: done[0] += 1)
	var turns := [0]
	_ui.stirred.connect(func() -> void: turns[0] += 1)
	_ui.mix_button.button_down.emit()
	for i in 90:
		_ui._process(0.1)
	check_eq(turns[0], 8, "at once and then every 1.2 s")
	check_near(_ui.mix_bar.value, 0.9, 0.001)
	_ui.mix_button.button_up.emit()
	_ui._process(9.0)
	check_eq(_mix.units, 0, "let go too early")
	_ui.speed_of = func() -> float: return 2.0
	_ui.mix_button.button_down.emit()
	_ui._process(5.0)
	check_eq([_mix.units, done[0]], [4, 1], "half the time with a shovel")
	check_eq(_ui.state_label.text, "trough.wet")
	check_near(_ui.fill_bar.value, 0.5, 0.001)
	_now = 60.0
	_ui.refresh()
	check_near(_ui.time_bar.value, 0.5, 0.001)
	check(_ui.time_label.text != "", "says how long")
	_now = 120.0
	_ui.refresh()
	check_eq([_ui.state_label.text, _ui.time_bar.value], [TroughMix.HARD, 0.0])
	check_eq(_ui.time_label.text, "")


func test_take_apart_closes_first() -> void:
	var seen := []
	_ui.packed.connect(func() -> void: seen.append(_ui.visible))
	_ui.pack_button.pressed.emit()
	check_eq(seen, [false])
