class_name InventoryUi
extends Control
## The bag panel (12 §9, 18 §6), centre column: the belt row, the bag grid
## (COLUMNS wide) and the load as "kg / capacity". Opens on the inventory
## intent during play and closes on inventory or back (Q-154); while open
## the UI state is PANEL(KIND) and the tree is paused (single-player), with
## the world visible behind a 40% dim (18 §10). Styled as 18 §11.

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

var inventory: Inventory
var belt_row: HBoxContainer
var grid: GridContainer
var load_label: Label
var load_bar: ProgressBar
## Slot buttons in inventory order (belt first).
var slot_buttons: Array[Button] = []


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
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", GAP_PX)
	panel.add_child(column)
	column.add_child(_label("inv.belt"))
	belt_row = HBoxContainer.new()
	belt_row.add_theme_constant_override(&"separation", GAP_PX)
	column.add_child(belt_row)
	column.add_child(_label("inv.tab.bag"))
	grid = GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override(&"h_separation", GAP_PX)
	grid.add_theme_constant_override(&"v_separation", GAP_PX)
	column.add_child(grid)
	var load_row := HBoxContainer.new()
	load_row.add_theme_constant_override(&"separation", GAP_PX)
	column.add_child(load_row)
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
	hide()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		close()


## Shows `inv` (the local player's inventory) from now on.
func follow(inv: Inventory) -> void:
	if inventory != null and inventory.changed.is_connected(refresh):
		inventory.changed.disconnect(refresh)
	inventory = inv
	inventory.changed.connect(refresh)
	refresh()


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
	for i in slot_buttons.size():
		slot_buttons[i].text = slot_text(inventory.slots[i])
	load_bar.value = inventory.load_ratio()
	var kg := {"kg": _kg(inventory.weight_kg()), "cap": _kg(inventory.capacity_kg)}
	load_label.text = tr("inv.load_value").format(kg)


## Kilograms with one decimal, "5" rather than "5.0".
static func _kg(x: float) -> String:
	return ("%.1f" % x).trim_suffix(".0")


## Slot caption: the item name, and the count when more than one.
func slot_text(s: ItemStack) -> String:
	if s == null:
		return ""
	var text := tr(s.def.name_key)
	if s.n > 1:
		text += "\n" + tr("fmt.count").format({"n": s.n})
	return text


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
		(belt_row if i < inventory.belt_slots else grid).add_child(b)
		slot_buttons.append(b)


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
	elif name in [&"inventory", &"back"] and visible and UiState.panel == KIND:
		close()
