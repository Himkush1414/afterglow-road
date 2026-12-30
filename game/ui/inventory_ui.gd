class_name InventoryUi
extends Control
## The bag as a page of the book (12 §9, 18 §6): what is worn, the belt, the
## bag's slots and the load. The page beside it tells about the chosen stack.
## Moving (12 §9): drag a stack onto a slot, or tap a stack (it is selected
## in the accent colour) and then the target slot; Inventory.move merges or
## swaps. A tap on the selected slot clears the selection. `Sort` orders
## the bag by Inventory.sort with the shown names. Holding a stack of two or
## more opens the SplitBox when a slot is free (Q-158); a drag cancels the
## hold. What can be done with a stack is asked from here (`shown_actions`,
## `run_action`): the ItemActions it allows that have a handler (Q-159:
## register_action; splitting and pouring out are handled here); a right-click
## runs the first of them. The constants also serve the other panels.

## Another stack was selected or none: `slot` of the bag, -1 for none.
signal selection_changed(slot: int)
## A stack was double-clicked: it is to be used.
signal use_wanted(slot: int)
## What is worn in `slot` was selected.
signal worn_selected(slot: StringName)

const COLUMNS := 4
const SLOT_PX := 72
const GAP_PX := 8
const PAD_PX := 16
const CORNER_PX := 6
const FONT_SIZE := 14
const DIM := Color(0.0, 0.0, 0.0, 0.4)
const PANEL_BG := Color(0.078, 0.086, 0.102, 0.8)  # #14161A at 80%
const TEXT := Color(0.949, 0.929, 0.894)  # #F2EDE4
const ACCENT := Color(0.910, 0.514, 0.227)  # ember #E8833A
const RULE_PX := 1
## The bag's slots on the page.
const PAGE_COLUMNS := 8
const PAGE_SLOT_PX := 90

var inventory: Inventory
var belt_row: HBoxContainer
var grid: GridContainer
var load_label: Label
var load_bar: ProgressBar
## What the air feels like and why (FeltWords).
var felt_label: Label
var vitals: Vitals
var sort_button: Button
var split_box: SplitBox
var gear: GearColumn
var equipment: Equipment
## Selected worn slot, or "".
var selected_worn := &""
## Action -> Callable(slot: int) that performs it.
var handlers := {}
## Slot buttons in inventory order (belt first).
var slot_buttons: Array[Button] = []
## Selected slot, or -1.
var selected := -1
## Game minute now, for the tooltip's freshness (set by the game).
var clock_now: Callable = func() -> float: return 0.0
## Slot being split, or -1.
var split_slot := -1

var _hold_slot := -1  # slot pressed and not yet released, or -1
var _hold_s := 0.0
var _hold_fired := false  # the release after a hold is not a tap
var _slot_style := Paper.box(Color(Paper.INK, 0.3), Color(Paper.INK, 0.05))
var _selected_style := Paper.box(Paper.EMBER, Color(Paper.EMBER, 0.16), 3)


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for style: StyleBox in [_slot_style, _selected_style]:
		style.set_content_margin_all(5.0)
	var area := Paper.area(self)
	var title := Paper.label(area, "inv.tab.bag", Paper.TITLE_PX)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Paper.rule(area)
	Paper.label(area, "inv.tab.gear", 24, Paper.EMBER)
	gear = GearColumn.new()
	gear.slot_pressed.connect(press_worn)
	area.add_child(gear)
	Paper.label(area, "inv.belt", 24, Paper.EMBER)
	belt_row = Paper.row(area, GAP_PX)
	Paper.label(area, "inv.tab.bag", 24, Paper.EMBER)
	grid = GridContainer.new()
	grid.columns = PAGE_COLUMNS
	grid.add_theme_constant_override(&"h_separation", GAP_PX)
	grid.add_theme_constant_override(&"v_separation", GAP_PX)
	area.add_child(grid)
	split_box = SplitBox.new()
	split_box.confirmed.connect(_on_split_confirmed)
	split_box.cancelled.connect(func() -> void: split_slot = -1)
	area.add_child(split_box)
	var load_row := Paper.row(area, GAP_PX)
	Paper.label(load_row, "inv.load", 24)
	load_bar = ProgressBar.new()
	load_bar.show_percentage = false
	load_bar.max_value = 1.0
	load_bar.step = 0.0
	load_bar.custom_minimum_size.y = 20.0
	load_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	load_row.add_child(load_bar)
	load_label = Paper.label(load_row, "", 24)
	sort_button = Paper.button(load_row, "inv.sort", sort, 24)
	felt_label = Paper.text(area, "", Paper.SMALL_PX, Paper.SOFT)
	register_action(&"split", func(i: int) -> void: begin_split(i))
	register_action(&"empty", _pour_out)


## Shows `inv` (the local player's inventory) and `eq` (what is worn)
## from now on.
func follow(inv: Inventory, eq: Equipment = null, body: Vitals = null) -> void:
	vitals = body
	if inventory != null and inventory.changed.is_connected(refresh):
		inventory.changed.disconnect(refresh)
	if equipment != null and equipment.changed.is_connected(refresh):
		equipment.changed.disconnect(refresh)
	inventory = inv
	equipment = eq
	inventory.changed.connect(refresh)
	if equipment != null:
		equipment.changed.connect(refresh)
	refresh()


## Nothing is selected, held down or being split any more.
func let_go() -> void:
	select(-1)
	selected_worn = &""
	if split_box.visible:
		split_box.cancel()
	_hold_slot = -1


func select(i: int) -> void:
	if i == selected:
		return
	selected = i
	selection_changed.emit(i)


## Rebuilds the slots when their number changed, then fills every slot
## and the load line.
func refresh() -> void:
	if inventory == null:
		return
	if slot_buttons.size() != inventory.slots.size():
		_build_slots()
	if selected >= 0 and (selected >= inventory.slots.size() or inventory.slots[selected] == null):
		select(-1)
	for i in slot_buttons.size():
		show_stack(slot_buttons[i], inventory.slots[i])
		paint_slot(slot_buttons[i], _selected_style if i == selected else _slot_style)
	load_bar.value = inventory.load_ratio()
	var kg := {"kg": kg_text(inventory.weight_kg()), "cap": kg_text(inventory.capacity_kg)}
	load_label.text = tr("inv.load_value").format(kg)
	gear.show_worn(equipment, selected_worn, _slot_style, _selected_style)


## Kilograms with one decimal, "5" rather than "5.0".
static func kg_text(x: float) -> String:
	return ("%.1f" % x).trim_suffix(".0")


## Slot caption: the item name, and the count when more than one.
func slot_text(s: ItemStack) -> String:
	return stack_text(s)


static func stack_text(s: ItemStack) -> String:
	if s == null:
		return ""
	var text := TranslationServer.translate(s.def.name_key)
	if s.n > 1:
		text += "\n" + count_text(s)
	return text


static func count_text(s: ItemStack) -> String:
	return TranslationServer.translate("fmt.count").format({"n": s.n})


## The item's icon, or null when it has none or the file is missing.
static func icon_of(s: ItemStack) -> Texture2D:
	return icon_of_def(s.def) if s != null else null


static func icon_of_def(d: ItemDef) -> Texture2D:
	if d == null or d.icon == "" or not ResourceLoader.exists(d.icon):
		return null
	return load(d.icon) as Texture2D


## Fills a slot button (Q-167): the icon and the count line when the item
## has an icon, otherwise the name and count text.
static func show_stack(b: Button, s: ItemStack) -> void:
	b.icon = icon_of(s)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	if b.icon == null:
		b.text = stack_text(s)
	else:
		b.text = count_text(s) if s.n > 1 else ""


func _build_slots() -> void:
	for b in slot_buttons:
		b.get_parent().remove_child(b)
		b.queue_free()
	slot_buttons.clear()
	for i in inventory.slots.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(PAGE_SLOT_PX, PAGE_SLOT_PX)
		b.clip_text = true
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_theme_font_size_override(&"font_size", 19)
		b.pressed.connect(_on_slot_pressed.bind(i))
		b.button_down.connect(_on_slot_down.bind(i))
		b.button_up.connect(func() -> void: _hold_slot = -1)
		b.gui_input.connect(_on_slot_gui_input.bind(i))
		b.set_drag_forwarding(_drag_from.bind(i), _can_drop_on.bind(i), _drop_on.bind(i))
		(belt_row if i < inventory.belt_slots else grid).add_child(b)
		slot_buttons.append(b)


## `handler` (Callable(slot: int)) performs action `a` from now on.
func register_action(a: StringName, handler: Callable) -> void:
	handlers[a] = handler


## Actions shown for slot `i`: allowed by the item, with a handler; a split
## only while a slot is free, sharpening only with a whetstone in the bag.
## Empty for an empty or no slot.
func shown_actions(i: int) -> Array[StringName]:
	var out: Array[StringName] = []
	if i < 0 or i >= inventory.slots.size() or inventory.slots[i] == null:
		return out
	for a in ItemActions.allowed(inventory.slots[i], clock_now.call()):
		var can := handlers.has(a) and (a != &"split" or inventory.has_free_slot())
		if can and (a != &"sharpen" or ToolCare.stone_slot(inventory) >= 0):
			out.append(a)
	return out


## Performs action `a` on slot `i` when it is shown for it.
func run_action(a: StringName, i: int) -> void:
	if a in shown_actions(i):
		(handlers[a] as Callable).call(i)
		refresh()


func _pour_out(i: int) -> void:
	var s: ItemStack = inventory.slots[i]
	s.liters = 0.0
	s.clean = false
	inventory.changed.emit()


## Right-click on slot `i` runs its first shown action (18 §6).
func _on_slot_gui_input(event: InputEvent, i: int) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.double_click and inventory.slots[i] != null:
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_hold_slot = -1
			use_wanted.emit(i)
			accept_event()
			return
	if mb == null or mb.button_index != MOUSE_BUTTON_RIGHT or not mb.pressed:
		return
	var shown := shown_actions(i)
	if not shown.is_empty():
		run_action(shown[0], i)
	accept_event()


## Tap on slot `i`: selects a stack, moves the selection there, or clears it.
func press_slot(i: int) -> void:
	selected_worn = &""
	if selected == i:
		select(-1)
	elif selected >= 0 and inventory.slots[i] == null:
		var from := selected
		select(-1)
		inventory.move(from, i)
	elif inventory.slots[i] != null:
		select(i)
	refresh()


## Tap on worn slot `slot`: selects it (or clears it when tapped again or
## empty); the bag selection clears.
func press_worn(slot: StringName) -> void:
	select(-1)
	var worn := equipment != null and equipment.worn.get(slot) != null
	selected_worn = slot if worn and selected_worn != slot else &""
	refresh()
	if selected_worn != &"":
		worn_selected.emit(selected_worn)


## Where `d` is worn now, or "".
func worn_slot(d: ItemDef) -> StringName:
	for at: StringName in equipment.worn if equipment != null else {}:
		var s: ItemStack = equipment.worn[at]
		if s != null and s.def.id == d.id:
			return at
	return &""


## Takes off what is worn in `at` through the "unequip" handler.
func take_off_slot(at: StringName) -> void:
	if equipment == null or equipment.worn.get(at) == null or not handlers.has(&"unequip"):
		return
	selected_worn = &""
	(handlers[&"unequip"] as Callable).call(at)
	refresh()


## Opens the split slider for slot `i`: only for a stack of two or more
## and while a slot is free. Returns whether it opened.
func begin_split(i: int) -> bool:
	var s: ItemStack = inventory.slots[i]
	if s == null or s.n < 2 or not inventory.has_free_slot():
		return false
	split_slot = i
	split_box.ask(s.n)
	return true


func _process(delta: float) -> void:
	advance_hold(delta)
	if is_visible_in_tree():
		felt_label.text = felt_text()


## "It feels: Cold · Wet · In the wind"; "" without a climate.
func felt_text() -> String:
	if vitals == null or vitals.climate == null or vitals.thermal == null:
		return ""
	var parts: Array[String] = [tr(FeltWords.word(vitals.thermal.felt_c(vitals.climate)))]
	for key in FeltWords.conditions(vitals):
		parts.append(tr(key))
	return "%s: %s" % [tr("felt.label"), " · ".join(parts)]


## Counts a held slot press; at InputRouter.HOLD_SECONDS it becomes a split.
func advance_hold(delta: float) -> void:
	if _hold_slot < 0:
		return
	_hold_s += delta
	if _hold_s >= InputRouter.HOLD_SECONDS:
		_hold_fired = begin_split(_hold_slot)
		_hold_slot = -1


func _on_slot_down(i: int) -> void:
	_hold_slot = i
	_hold_s = 0.0
	_hold_fired = false


func _on_slot_pressed(i: int) -> void:
	if _hold_fired:
		_hold_fired = false
		return
	press_slot(i)


func _on_split_confirmed(count: int) -> void:
	var from := split_slot
	split_slot = -1
	select(-1)
	inventory.split_off(from, count)


## Sorts the bag by category, then by the shown name (12 §5).
func sort() -> void:
	select(-1)
	inventory.sort(func(d: ItemDef) -> String: return tr(d.name_key))


## Gives button `b` the frame `style` (default: that of a plain slot).
static func paint_slot(b: Button, style: StyleBox = null) -> void:
	if style == null:
		style = _slot_box(Color(TEXT, 0.2))
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus", &"disabled"]:
		b.add_theme_stylebox_override(state, style)


static func _slot_box(border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(TEXT, 0.06)
	style.border_color = border
	style.set_border_width_all(RULE_PX)
	style.set_corner_radius_all(CORNER_PX)
	return style


## Drag data for slot `i`: {"slot": i}, or null when it is empty.
func _drag_from(_at: Vector2, i: int) -> Variant:
	_hold_slot = -1  # a drag is not a hold
	if inventory.slots[i] == null:
		return null
	if get_viewport().gui_is_dragging():  # a real drag (not a direct call)
		var preview := Label.new()
		preview.text = slot_text(inventory.slots[i])
		set_drag_preview(preview)
	return {"slot": i}


func _can_drop_on(_at: Vector2, data: Variant, i: int) -> bool:
	return data is Dictionary and int((data as Dictionary).get("slot", i)) != i


func _drop_on(_at: Vector2, data: Variant, i: int) -> void:
	select(-1)
	inventory.move(int((data as Dictionary).slot), i)
