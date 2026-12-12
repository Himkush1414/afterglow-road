class_name FirePanel
extends Control
## The fire panel (09 §7, 18 §6): the state word and warning marks, the
## fuel bar (no digits), the tinder slot and the kindling slots, the grill
## slots with their progress, the pot with its water level and boiling
## state, and the Light button with the chance for the held igniter in
## words (disabled without an igniter or when the fire is not laid). Words
## and shares come from FireView. While open the UI state is PANEL(KIND)
## and the tree is paused; back or inventory closes it.

const KIND := &"fire"

var place: FirePlace
var view: FireView
var ignition: Ignition
## The stack in the player's hand now, or null.
var held_of: Callable = func() -> ItemStack: return null
## Item id → ItemDef, for showing the lay's pieces.
var item_of: Callable = ContentDB.item
## Game minute now.
var clock_now: Callable = func() -> float: return 0.0

var state_label: Label
var warnings: HBoxContainer
var fuel_bar: ProgressBar
var tinder_button: Button
var kindling_row: HBoxContainer
var kindling_buttons: Array[Button] = []
var grill_row: HBoxContainer
var grill_buttons: Array[Button] = []
var grill_bars: Array[ProgressBar] = []
var pot_button: Button
var pot_bar: ProgressBar
var pot_label: Label
var light_button: Button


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
	var top := _row(rows)
	state_label = _label(top, "")
	warnings = _row(top)
	fuel_bar = _bar(rows)
	_label(rows, "fire.tinder")
	var lay := _row(rows)
	tinder_button = _slot(lay)
	kindling_row = _row(lay)
	_label(rows, "fire.grill")
	grill_row = _row(rows)
	_label(rows, "fire.pot")
	var pot := _row(rows)
	pot_button = _slot(pot)
	var pot_info := VBoxContainer.new()
	pot.add_child(pot_info)
	pot_bar = _bar(pot_info)
	pot_label = _label(pot_info, "")
	light_button = Button.new()
	light_button.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	rows.add_child(light_button)
	hide()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		close()


## Opens the panel on `p` with the panel words `v` and the lighting rules
## `ign`.
func open_for(p: FirePlace, v: FireView, ign: Ignition) -> void:
	if visible or not UiState.playing():
		return
	place = p
	view = v
	ignition = ign
	_build()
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


## Shows the fire as it is now.
func refresh() -> void:
	var f := place.fire
	var w: Array = place.weather_at.call(place.global_position)
	state_label.text = view.state_key(f)
	for c in warnings.get_children():
		warnings.remove_child(c)
		c.queue_free()
	for key in view.warning_keys(f, float(w[1]), float(w[2])):
		_label(warnings, key)
	fuel_bar.value = FireView.fuel_share(f)
	_show_piece(tinder_button, f.tinder)
	for i in kindling_buttons.size():
		_show_piece(kindling_buttons[i], f.kindling[i] if i < f.kindling.size() else [])
	var cooking := f.cooking
	for i in grill_buttons.size():
		var slot: Dictionary = cooking.grill[i]
		_show_stack(grill_buttons[i], slot.get("stack"))
		var r: RecipeDef = slot.get("recipe")
		grill_bars[i].value = clampf(float(slot.gmin) / r.time, 0.0, 1.0) if r != null else 0.0
	_show_pot(cooking.pots[0] if not cooking.pots.is_empty() else {}, f)
	var held: ItemStack = held_of.call()
	var igniter := ignition.igniter_of(held, clock_now.call()) if ignition else ""
	var laid := f.state == FireSource.State.LAID
	light_button.disabled = igniter == "" or not laid
	light_button.text = tr("fire.light")
	if igniter != "" and laid and not f.tinder.is_empty():
		var pct := ignition.chance(igniter, float(w[1]), f.wetness, float(w[2]), str(f.tinder[0]))
		light_button.text += " · " + tr(view.chance_key(pct))


func _show_pot(pot: Dictionary, f: FireSource) -> void:
	pot_button.visible = f.cooking.pots.size() > 0
	pot_bar.visible = pot_button.visible
	pot_label.visible = pot_button.visible
	var s: ItemStack = pot.get("stack")
	_show_stack(pot_button, s)
	var cap := WaterRules.capacity(s) if s != null else 0.0
	pot_bar.value = clampf(s.liters / cap, 0.0, 1.0) if cap > 0.0 else 0.0
	pot_label.text = ""
	if s != null and s.liters > 0.0:
		if s.clean:
			pot_label.text = "fire.boiled"
		elif f.heat_level() >= f.cook_min_heat:
			pot_label.text = "fire.boiling"


func _build() -> void:
	for b in kindling_buttons + grill_buttons:
		b.get_parent().remove_child(b)
		b.queue_free()
	for c in grill_row.get_children():
		grill_row.remove_child(c)
		c.queue_free()
	kindling_buttons.clear()
	grill_buttons.clear()
	grill_bars.clear()
	for i in view.kindling_slots():
		kindling_buttons.append(_slot(kindling_row))
	for i in place.fire.cooking.grill.size():
		var col := VBoxContainer.new()
		grill_row.add_child(col)
		grill_buttons.append(_slot(col))
		grill_bars.append(_bar(col))


## Shows a lay piece [id, minutes left] (or an empty Array) on `b`.
func _show_piece(b: Button, piece: Array) -> void:
	var def: ItemDef = item_of.call(piece[0]) if not piece.is_empty() else null
	_show_stack(b, ItemStack.of(def) if def != null else null)


func _show_stack(b: Button, s: ItemStack) -> void:
	if s == null:
		b.icon = null
		b.text = ""
	else:
		InventoryUi.show_stack(b, s)


func _row(parent: Node) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	parent.add_child(r)
	return r


func _label(parent: Node, key: String) -> Label:
	var l := Label.new()
	l.text = key
	l.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	parent.add_child(l)
	return l


func _bar(parent: Node) -> ProgressBar:
	var b := ProgressBar.new()
	b.max_value = 1.0
	b.step = 0.0
	b.show_percentage = false
	b.custom_minimum_size = Vector2(InventoryUi.SLOT_PX, InventoryUi.GAP_PX)
	parent.add_child(b)
	return b


func _slot(parent: Node) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(InventoryUi.SLOT_PX, InventoryUi.SLOT_PX)
	b.clip_text = true
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	parent.add_child(b)
	return b


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind != &"press" or not visible or UiState.panel != KIND:
		return
	if name == &"back":
		close()
	elif name == &"inventory":
		close.call_deferred()  # every listener still sees this panel: the bag must not open
