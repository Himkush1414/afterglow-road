class_name PanelParts
extends RefCounted
## The parts the panels of fires and stations are put together from, in the
## look of the bag: the dimmed background with its box, rows, words, bars
## and slots.


## Dims all of `on` and puts a box in its middle; returns the box.
static func box(on: Control) -> PanelContainer:
	var dim := ColorRect.new()
	dim.color = InventoryUi.DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	on.add_child(dim)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = InventoryUi.PANEL_BG
	style.set_corner_radius_all(InventoryUi.CORNER_PX)
	style.set_content_margin_all(InventoryUi.PAD_PX)
	panel.add_theme_stylebox_override(&"panel", style)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	on.add_child(panel)
	return panel


static func row(parent: Node) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	parent.add_child(r)
	return r


static func column(parent: Node) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	parent.add_child(c)
	return c


## The grid of the bag's slots under the belt row.
static func bag_grid(parent: Node) -> GridContainer:
	var g := GridContainer.new()
	g.columns = InventoryUi.COLUMNS
	g.add_theme_constant_override(&"h_separation", InventoryUi.GAP_PX)
	g.add_theme_constant_override(&"v_separation", InventoryUi.GAP_PX)
	parent.add_child(g)
	return g


static func label(parent: Node, key: String) -> Label:
	var l := Label.new()
	l.text = key
	l.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	parent.add_child(l)
	return l


## A bar from 0 to 1.
static func bar(parent: Node) -> ProgressBar:
	var b := ProgressBar.new()
	b.max_value = 1.0
	b.step = 0.0
	b.show_percentage = false
	b.custom_minimum_size = Vector2(InventoryUi.SLOT_PX, InventoryUi.GAP_PX)
	parent.add_child(b)
	return b


static func slot(parent: Node) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(InventoryUi.SLOT_PX, InventoryUi.SLOT_PX)
	b.clip_text = true
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	InventoryUi.paint_slot(b)
	parent.add_child(b)
	return b


## A button of `min_px` width for something to do.
static func action(parent: Node, key: String, min_px: float) -> Button:
	var b := Button.new()
	b.text = key
	b.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	InventoryUi.paint_slot(b)
	b.custom_minimum_size = Vector2(min_px, InventoryUi.SLOT_PX * 0.6)
	parent.add_child(b)
	return b


## Shows `s` (null: nothing) on the slot `b`.
static func show_stack(b: Button, s: ItemStack) -> void:
	if s == null:
		b.icon = null
		b.text = ""
	else:
		InventoryUi.show_stack(b, s)
