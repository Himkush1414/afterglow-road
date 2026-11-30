class_name ContainerUi
extends Control
## The container panel (12 §5, 18 §6, Q-164): the container's slots on the
## left, the bag (belt row and bag grid) on the right. A tap or Shift-click
## on a stack moves what fits to the other side (Inventory.give); Take all
## empties the container into the bag; Store same moves every bag stack
## (not the belt) whose item the container already holds. Opening rolls
## the container's loot the first time. While open the UI state is
## PANEL(KIND) and the tree is paused; back or inventory closes it.

const KIND := &"container"
const COLUMNS := 4

var container: ItemContainer
var inventory: Inventory
var item_of: Callable = ContentDB.item
var table_of: Callable = ContentDB.loot
var left_grid: GridContainer
var right_belt: HBoxContainer
var right_grid: GridContainer
var take_all_button: Button
var store_same_button: Button
## Slot buttons of each side, in slot order.
var left_buttons: Array[Button] = []
var right_buttons: Array[Button] = []


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = InventoryUi.DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = InventoryUi.PANEL_BG
	style.set_corner_radius_all(InventoryUi.CORNER_PX)
	style.set_content_margin_all(InventoryUi.PAD_PX)
	panel.add_theme_stylebox_override(&"panel", style)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	panel.add_child(rows)
	var panes := HBoxContainer.new()
	panes.add_theme_constant_override(&"separation", InventoryUi.PAD_PX)
	rows.add_child(panes)
	left_grid = _grid()
	panes.add_child(left_grid)
	var right := VBoxContainer.new()
	right.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	panes.add_child(right)
	right_belt = HBoxContainer.new()
	right_belt.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	right.add_child(right_belt)
	right_grid = _grid()
	right.add_child(right_grid)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	rows.add_child(buttons)
	take_all_button = _button("inv.take_all", take_all)
	store_same_button = _button("inv.store_same", store_same)
	buttons.add_child(take_all_button)
	buttons.add_child(store_same_button)
	hide()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		close()


## Opens the panel on `c` (rolling its loot the first time) and `inv`.
func open_for(c: ItemContainer, inv: Inventory) -> void:
	if visible or not UiState.playing():
		return
	c.open(item_of, table_of)
	container = c
	inventory = inv
	container.items.changed.connect(refresh)
	inventory.changed.connect(refresh)
	_build()
	UiState.set_mode(UiState.Mode.PANEL, KIND)
	show()
	get_tree().paused = true


func close() -> void:
	if not visible:
		return
	hide()
	container.items.changed.disconnect(refresh)
	inventory.changed.disconnect(refresh)
	if UiState.panel == KIND:
		UiState.set_mode(UiState.Mode.GAME)
		get_tree().paused = false


func refresh() -> void:
	for i in left_buttons.size():
		left_buttons[i].text = InventoryUi.stack_text(container.items.slots[i])
	if right_buttons.size() != inventory.slots.size():
		_build()
		return
	for i in right_buttons.size():
		right_buttons[i].text = InventoryUi.stack_text(inventory.slots[i])


## Moves what fits of container slot `i` into the bag.
func move_from_container(i: int) -> void:
	container.items.give(i, inventory)


## Moves what fits of bag slot `i` into the container.
func move_from_bag(i: int) -> void:
	inventory.give(i, container.items)


func take_all() -> void:
	for i in container.items.slots.size():
		container.items.give(i, inventory)


func store_same() -> void:
	for i in range(inventory.belt_slots, inventory.slots.size()):
		var s: ItemStack = inventory.slots[i]
		if s != null and container.items.count_of(s.def.id) > 0:
			inventory.give(i, container.items)


func _build() -> void:
	for b in left_buttons + right_buttons:
		b.get_parent().remove_child(b)
		b.queue_free()
	left_buttons.clear()
	right_buttons.clear()
	for i in container.items.slots.size():
		var b := _slot()
		b.pressed.connect(move_from_container.bind(i))
		left_grid.add_child(b)
		left_buttons.append(b)
	for i in inventory.slots.size():
		var b := _slot()
		b.pressed.connect(move_from_bag.bind(i))
		(right_belt if i < inventory.belt_slots else right_grid).add_child(b)
		right_buttons.append(b)
	refresh()


func _slot() -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(InventoryUi.SLOT_PX, InventoryUi.SLOT_PX)
	b.clip_text = true
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	return b


func _grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = COLUMNS
	g.add_theme_constant_override(&"h_separation", InventoryUi.GAP_PX)
	g.add_theme_constant_override(&"v_separation", InventoryUi.GAP_PX)
	return g


func _button(key: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = key
	b.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	b.pressed.connect(action)
	return b


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind != &"press" or not visible or UiState.panel != KIND:
		return
	if name == &"back":
		close()
	elif name == &"inventory":
		close.call_deferred()  # every listener still sees this panel: the bag must not open
