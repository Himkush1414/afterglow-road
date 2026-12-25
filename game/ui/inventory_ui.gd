class_name InventoryUi
extends Control
## The bag panel (12 §9, 18 §6), centre column: the belt row, the bag grid
## (COLUMNS wide) and the load as "kg / capacity". Opens on the inventory
## intent during play and closes on inventory or back (Q-154); while open
## the UI state is PANEL(KIND) and the tree is paused (single-player), with
## the world visible behind a 40% dim (18 §10). Styled as 18 §11.
## Moving (12 §9): drag a stack onto a slot, or tap a stack (it is selected
## in the accent colour) and then the target slot; Inventory.move merges or
## swaps. A tap on the selected slot clears the selection. `Sort` orders
## the bag by Inventory.sort with the shown names. An info box under the
## grid shows the ItemTooltip of the hovered slot, else of the selected one.
## Holding a stack of two or more opens the SplitBox when a slot is free
## (Q-158); a drag cancels the hold; back closes the slider first.
## The action bar shows, for the selected stack, the ItemActions it allows
## that have a handler (Q-159: register_action; the panel handles split
## and empty itself); right-click runs the first of them. Left of the bag
## the GearColumn shows the worn items: tapping one selects it (the bag
## selection clears, and the other way round), shows its tooltip and offers
## Take off (the "unequip" handler, Callable(slot: StringName)).
## Right of it the CraftColumn lists what can be made (15 §3).
## Phone layout (18 §6, Q-160): a tab row (Bag, Gear, Make) switches between
## the bag parts, the worn slots and the recipes; the belt row stays visible.

const KIND := &"inventory"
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

var inventory: Inventory
var belt_row: HBoxContainer
var grid: GridContainer
var load_label: Label
var load_bar: ProgressBar
## What the air feels like and why (FeltWords).
var felt_label: Label
var vitals: Vitals
var sort_button: Button
var tip_label: Label
var split_box: SplitBox
var action_bar: HBoxContainer
var gear: GearColumn
var craft: CraftColumn
var unequip_button: Button
var equipment: Equipment
## Selected worn slot, or "".
var selected_worn := &""
var tab_row: HBoxContainer
## Tab id -> its button.
var tab_buttons := {}
var phone := false
var tab := &"bag"
## Action -> its bar button.
var action_buttons := {}
## Action -> Callable(slot: int) that performs it.
var handlers := {}
## Slot buttons in inventory order (belt first).
var slot_buttons: Array[Button] = []
## Selected slot, or -1.
var selected := -1
## Slot under the pointer, or -1.
var hovered := -1
## Game minute now, for the tooltip's freshness (set by the game).
var clock_now: Callable = func() -> float: return 0.0
## Slot being split, or -1.
var split_slot := -1

var _hold_slot := -1  # slot pressed and not yet released, or -1
var _hold_s := 0.0
var _hold_fired := false  # the release after a hold is not a tap
var _bag_parts: Array[Control] = []  # hidden on the phone gear tab

var _slot_style := _slot_box(Color(TEXT, 0.2))
var _selected_style := _slot_box(ACCENT)


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.set_corner_radius_all(CORNER_PX)
	style.set_content_margin_all(PAD_PX)
	panel.add_theme_stylebox_override(&"panel", style)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", GAP_PX)
	panel.add_child(rows)
	tab_row = HBoxContainer.new()
	tab_row.add_theme_constant_override(&"separation", GAP_PX)
	rows.add_child(tab_row)
	for t: StringName in [&"bag", &"gear", &"make"]:
		var tb := Button.new()
		tb.text = "inv.tab." + String(t)
		tb.add_theme_font_size_override(&"font_size", FONT_SIZE)
		tb.pressed.connect(show_tab.bind(t))
		tab_row.add_child(tb)
		tab_buttons[t] = tb
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", PAD_PX)
	rows.add_child(columns)
	gear = GearColumn.new()
	gear.add_theme_constant_override(&"separation", GAP_PX)
	gear.slot_pressed.connect(press_worn)
	columns.add_child(gear)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", GAP_PX)
	columns.add_child(column)
	column.add_child(_label("inv.belt"))
	belt_row = HBoxContainer.new()
	belt_row.add_theme_constant_override(&"separation", GAP_PX)
	column.add_child(belt_row)
	var bag_title := _label("inv.tab.bag")
	column.add_child(bag_title)
	grid = GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override(&"h_separation", GAP_PX)
	grid.add_theme_constant_override(&"v_separation", GAP_PX)
	column.add_child(grid)
	tip_label = _label("")
	tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_label.custom_minimum_size = Vector2(COLUMNS * (SLOT_PX + GAP_PX), 0.0)
	column.add_child(tip_label)
	action_bar = HBoxContainer.new()
	action_bar.add_theme_constant_override(&"separation", GAP_PX)
	column.add_child(action_bar)
	for a: StringName in ItemActions.ORDER:
		var b := Button.new()
		b.text = "action." + String(a)
		b.add_theme_font_size_override(&"font_size", FONT_SIZE)
		b.pressed.connect(func() -> void: run_action(a, selected))
		b.hide()
		action_bar.add_child(b)
		action_buttons[a] = b
	unequip_button = Button.new()
	unequip_button.text = "action.unequip"
	unequip_button.add_theme_font_size_override(&"font_size", FONT_SIZE)
	unequip_button.pressed.connect(take_off)
	unequip_button.hide()
	action_bar.add_child(unequip_button)
	register_action(&"split", func(i: int) -> void: begin_split(i))
	register_action(&"empty", _pour_out)
	split_box = SplitBox.new()
	split_box.confirmed.connect(_on_split_confirmed)
	split_box.cancelled.connect(func() -> void: split_slot = -1)
	column.add_child(split_box)
	var load_row := HBoxContainer.new()
	load_row.add_theme_constant_override(&"separation", GAP_PX)
	column.add_child(load_row)
	_bag_parts = [bag_title, grid, load_row]
	load_row.add_child(_label("inv.load"))
	load_bar = ProgressBar.new()
	load_bar.show_percentage = false
	load_bar.max_value = 1.0
	load_bar.step = 0.0
	load_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	load_row.add_child(load_bar)
	load_label = _label("")
	load_row.add_child(load_label)
	sort_button = Button.new()
	sort_button.text = "inv.sort"
	sort_button.add_theme_font_size_override(&"font_size", FONT_SIZE)
	sort_button.pressed.connect(sort)
	load_row.add_child(sort_button)
	felt_label = _label("")
	column.add_child(felt_label)
	craft = CraftColumn.new(_slot_style, _selected_style)
	columns.add_child(craft)
	set_phone(OS.has_feature("mobile"))
	hide()


## Tabs on a phone, side-by-side columns otherwise.
func set_phone(on: bool) -> void:
	phone = on
	show_tab(tab)


## Shows tab `t` ("bag", "gear" or "make"); on desktop all columns stay
## visible.
func show_tab(t: StringName) -> void:
	tab = t
	tab_row.visible = phone
	gear.visible = not phone or t == &"gear"
	craft.visible = craft.crafting != null and (not phone or t == &"make")
	for c in _bag_parts:
		c.visible = not phone or t == &"bag"
	for id: StringName in tab_buttons:
		var style := _selected_style if phone and id == t else _slot_style
		(tab_buttons[id] as Button).add_theme_stylebox_override(&"normal", style)


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		close()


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


## Lists what `c` knows in the crafting column.
func follow_crafting(c: Crafting) -> void:
	craft.follow(c)
	show_tab(tab)


func open() -> void:
	if visible or inventory == null:
		return
	refresh()
	UiState.set_mode(UiState.Mode.PANEL, KIND)
	show()
	get_tree().paused = true


func close() -> void:
	if not visible:
		return
	hide()
	selected = -1
	selected_worn = &""
	hovered = -1
	if split_box.visible:
		split_box.cancel()
	_hold_slot = -1
	craft.release()
	craft.at(&"hand")
	if UiState.panel == KIND:
		UiState.set_mode(UiState.Mode.GAME)
		get_tree().paused = false


## Rebuilds the slots when their number changed, then fills every slot
## and the load line.
func refresh() -> void:
	if inventory == null:
		return
	if slot_buttons.size() != inventory.slots.size():
		_build_slots()
	if selected >= 0 and (selected >= inventory.slots.size() or inventory.slots[selected] == null):
		selected = -1
	for i in slot_buttons.size():
		show_stack(slot_buttons[i], inventory.slots[i])
		_style_slot(slot_buttons[i], i == selected)
	load_bar.value = inventory.load_ratio()
	var kg := {"kg": kg_text(inventory.weight_kg()), "cap": kg_text(inventory.capacity_kg)}
	load_label.text = tr("inv.load_value").format(kg)
	craft.refresh()
	_show_tip()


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
	if s == null or s.def.icon == "" or not ResourceLoader.exists(s.def.icon):
		return null
	return load(s.def.icon) as Texture2D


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
		b.custom_minimum_size = Vector2(SLOT_PX, SLOT_PX)
		b.clip_text = true
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_theme_font_size_override(&"font_size", FONT_SIZE)
		b.add_theme_color_override(&"font_color", TEXT)
		b.pressed.connect(_on_slot_pressed.bind(i))
		b.button_down.connect(_on_slot_down.bind(i))
		b.button_up.connect(func() -> void: _hold_slot = -1)
		b.mouse_entered.connect(hover_slot.bind(i))
		b.gui_input.connect(_on_slot_gui_input.bind(i))
		b.mouse_exited.connect(hover_slot.bind(-1))
		b.set_drag_forwarding(_drag_from.bind(i), _can_drop_on.bind(i), _drop_on.bind(i))
		(belt_row if i < inventory.belt_slots else grid).add_child(b)
		slot_buttons.append(b)


## The pointer is over slot `i` (-1: over none).
func hover_slot(i: int) -> void:
	hovered = i
	_show_tip()


func _show_tip() -> void:
	var over := hovered >= 0 and hovered < inventory.slots.size()
	var i := hovered if over and inventory.slots[hovered] != null else selected
	var s: ItemStack = inventory.slots[i] if i >= 0 else null
	if s == null and _worn_stack() != null:
		s = _worn_stack()
	unequip_button.visible = _worn_stack() != null and handlers.has(&"unequip")
	gear.show_worn(equipment, selected_worn, _slot_style, _selected_style)
	tip_label.text = "\n".join(ItemTooltip.lines(s, clock_now.call())) if s != null else ""
	var shown := shown_actions(selected)
	for a: StringName in action_buttons:
		(action_buttons[a] as Button).visible = a in shown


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
		selected = -1
	elif selected >= 0:
		var from := selected
		selected = -1
		inventory.move(from, i)
	elif inventory.slots[i] != null:
		selected = i
	refresh()


## Tap on worn slot `slot`: selects it (or clears it when tapped again or
## empty); the bag selection clears.
func press_worn(slot: StringName) -> void:
	selected = -1
	var worn := equipment != null and equipment.worn.get(slot) != null
	selected_worn = slot if worn and selected_worn != slot else &""
	refresh()


## Takes off the selected worn item through the "unequip" handler.
func take_off() -> void:
	if _worn_stack() == null or not handlers.has(&"unequip"):
		return
	var slot := selected_worn
	selected_worn = &""
	(handlers[&"unequip"] as Callable).call(slot)
	refresh()


func _worn_stack() -> ItemStack:
	return equipment.worn.get(selected_worn) if equipment != null and selected_worn != &"" else null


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
	if visible:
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
	selected = -1
	inventory.split_off(from, count)


## Sorts the bag by category, then by the shown name (12 §5).
func sort() -> void:
	selected = -1
	inventory.sort(func(d: ItemDef) -> String: return tr(d.name_key))


func _style_slot(b: Button, is_selected: bool) -> void:
	paint_slot(b, _selected_style if is_selected else _slot_style)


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
		var preview := _label("")
		preview.text = slot_text(inventory.slots[i])
		set_drag_preview(preview)
	return {"slot": i}


func _can_drop_on(_at: Vector2, data: Variant, i: int) -> bool:
	return data is Dictionary and int((data as Dictionary).get("slot", i)) != i


func _drop_on(_at: Vector2, data: Variant, i: int) -> void:
	selected = -1
	inventory.move(int((data as Dictionary).slot), i)


func _label(key: String) -> Label:
	var label := Label.new()
	label.text = key
	label.add_theme_font_size_override(&"font_size", FONT_SIZE)
	label.add_theme_color_override(&"font_color", TEXT)
	return label


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind != &"press" or inventory == null:
		return
	if name == &"inventory" and UiState.playing():
		open()
	elif name == &"build" and UiState.playing():
		open()
		craft.at(RecipeDef.BUILDING)
	elif name == &"back" and split_box.visible:
		split_box.cancel()
	elif name in [&"inventory", &"build", &"back"] and visible and UiState.panel == KIND:
		close()
