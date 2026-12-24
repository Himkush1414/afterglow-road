class_name TroughPanel
extends Control
## The panel of a mixing trough (15 §4.5): a slot for each material of its
## recipe, bars for the water, the mix in it and the time until that sets,
## and Mix, held down for the time of the recipe. Beside it the bag: a tap
## on a material puts it in, a tap on a container pours its water in; a tap
## on a slot of the trough takes the material out again. While open the UI
## state is PANEL(KIND) and the tree is paused; back or inventory closes it.

## A message for the HUD: a ui.csv key and its placeholder values.
signal message(key: String, args: Dictionary)
## A batch was mixed.
signal mixed
## One turn of the mix while Mix is held.
signal stirred
## The trough is to be taken apart.
signal packed

const KIND := &"trough"
const ACTION_PX := 110
## Seconds of work between two turns of the mix.
const STIR_S := 1.2

var mix: TroughMix
var inventory: Inventory
## Item id -> ItemDef.
var item_of: Callable = ContentDB.item
## Game minute now.
var clock_now: Callable = func() -> float: return 0.0
## How fast the player mixes (1: by hand).
var speed_of: Callable = func() -> float: return 1.0

var state_label: Label
## Item id -> its slot.
var slots := {}
var water_bar: ProgressBar
var fill_bar: ProgressBar
var time_label: Label
var time_bar: ProgressBar
var mix_button: Button
## The Mix hold so far, 0..1.
var mix_bar: ProgressBar
var pack_button: Button
## Bag slot buttons, in slot order.
var bag_buttons: Array[Button] = []

var _materials: HBoxContainer
var _bag_belt: HBoxContainer
var _bag_grid: GridContainer
## Seconds of work done on this batch; < 0 when Mix is not held.
var _held_s := -1.0


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var panes := PanelParts.row(PanelParts.box(self))
	panes.add_theme_constant_override(&"separation", InventoryUi.PAD_PX)
	var rows := PanelParts.column(panes)
	var bag := PanelParts.column(panes)
	_bag_belt = PanelParts.row(bag)
	_bag_grid = PanelParts.bag_grid(bag)
	state_label = PanelParts.label(rows, "")
	_materials = PanelParts.row(rows)
	PanelParts.label(rows, "trough.water")
	water_bar = PanelParts.bar(rows)
	PanelParts.label(rows, "trough.mixed")
	fill_bar = PanelParts.bar(rows)
	time_label = PanelParts.label(rows, "")
	time_bar = PanelParts.bar(rows)
	var actions := PanelParts.row(rows)
	var work := PanelParts.column(actions)
	mix_button = PanelParts.action(work, "trough.mix", ACTION_PX)
	mix_button.button_down.connect(func() -> void: _held_s = 0.0)
	mix_button.button_up.connect(_stop)
	mix_bar = PanelParts.bar(work)
	pack_button = PanelParts.action(actions, "prompt.take_apart", ACTION_PX)
	pack_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	pack_button.pressed.connect(_take_apart)
	hide()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		close()


## Opens the panel on the trough `m` with the bag `inv`.
func open_for(m: TroughMix, inv: Inventory) -> void:
	if visible or not UiState.playing():
		return
	mix = m
	inventory = inv
	inventory.changed.connect(refresh)
	_build()
	refresh()
	UiState.set_mode(UiState.Mode.PANEL, KIND)
	show()
	get_tree().paused = true


func close() -> void:
	if not visible:
		return
	hide()
	_stop()
	inventory.changed.disconnect(refresh)
	if UiState.panel == KIND:
		UiState.set_mode(UiState.Mode.GAME)
		get_tree().paused = false


## Bag slot `i` tapped: its material goes in, or its water.
func add_from_bag(i: int) -> void:
	var s: ItemStack = inventory.slots[i]
	if s == null:
		return
	if ItemStack.holds_water(s.def):
		WaterRules.drain(s, mix.pour(s.liters))
		inventory.changed.emit()
		return
	var before := s.n
	var used := mix.put(s)
	s.n = before
	if used > 0:
		inventory.remove(i, used)
	refresh()


## The slot of `item` tapped: what lies there goes into the bag.
func take(item: StringName) -> void:
	var s := _stack_of(item)
	if s == null:
		return
	if inventory.space_for(s) < s.n:
		message.emit("msg.no_room", {})
		return
	mix.take(item)
	inventory.take(s, false)
	refresh()


func _stack_of(item: StringName) -> ItemStack:
	var def: ItemDef = item_of.call(item)
	var n := int(mix.stores.get(item, 0))
	return ItemStack.of(def, n, clock_now.call()) if def != null and n > 0 else null


func _take_apart() -> void:
	close()
	packed.emit()


func _stop() -> void:
	_held_s = -1.0
	mix_bar.value = 0.0


func _process(delta: float) -> void:
	if _held_s < 0.0 or not visible:
		return
	var before := _held_s
	_held_s += delta * float(speed_of.call())
	if before == 0.0 or floorf(_held_s / STIR_S) > floorf(before / STIR_S):
		stirred.emit()
	mix_bar.value = clampf(_held_s / maxf(mix.batch_s(), 0.001), 0.0, 1.0)
	if _held_s < mix.batch_s():
		return
	_stop()
	if mix.mix(clock_now.call()):
		mixed.emit()
	refresh()


## Shows the trough as it is now.
func refresh() -> void:
	var now: float = clock_now.call()
	var why := mix.refusal(now)
	state_label.text = why
	if why == "" or (why in [TroughMix.MISSING, TroughMix.DRY] and mix.units > 0):
		state_label.text = "trough.wet" if mix.units > 0 else "trough.empty"
	for item: StringName in slots:
		var b: Button = slots[item]
		var s := _stack_of(item)
		PanelParts.show_stack(b, s)
		var def: ItemDef = item_of.call(item)
		if s == null and def != null:
			b.text = def.name_key
	water_bar.value = mix.water_share()
	fill_bar.value = mix.fill_share()
	time_bar.value = mix.time_share(now)
	var left := ceili(mix.expires_gmin - now) if mix.ready(now) > 0 else 0
	time_label.text = tr("trough.sets_in").format({"min": left}) if left > 0 else ""
	mix_button.disabled = why != ""
	if bag_buttons.size() != inventory.slots.size():
		_build_bag()
	for i in bag_buttons.size():
		PanelParts.show_stack(bag_buttons[i], inventory.slots[i])


func _build() -> void:
	for b: Button in slots.values():
		b.get_parent().remove_child(b)
		b.queue_free()
	slots.clear()
	for item: StringName in mix.needs():
		slots[item] = PanelParts.slot(_materials)
		(slots[item] as Button).pressed.connect(take.bind(item))


func _build_bag() -> void:
	for b in bag_buttons:
		b.get_parent().remove_child(b)
		b.queue_free()
	bag_buttons.clear()
	for i in inventory.slots.size():
		var b := PanelParts.slot(_bag_belt if i < inventory.belt_slots else _bag_grid)
		b.pressed.connect(add_from_bag.bind(i))
		bag_buttons.append(b)


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind != &"press" or not visible or UiState.panel != KIND:
		return
	if name == &"back":
		close()
	elif name == &"inventory":
		close.call_deferred()  # every listener still sees this panel: the bag must not open
