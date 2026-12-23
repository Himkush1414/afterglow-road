class_name FirePanel
extends Control
## The fire panel (09 §7, 18 §6): the state word and warning marks, the
## fuel bar (no digits), the tinder slot and the kindling slots, the grill
## slots with their progress, the pot with its water level and boiling
## state, and the Light button with the chance for the held igniter in
## words (disabled without an igniter or when the fire is not laid). Words
## and shares come from FireView. Beside it the bag (belt row and grid): a
## tap on a bag stack runs the fire's quick action with it (FireActions.tap:
## add fuel, grill food, the pot, douse) and the used pieces leave the
## slot; a tap on a grill or pot slot takes it into the bag (left on the
## fire with "msg.no_room" when it does not fit). Light makes one attempt
## with the held igniter (light_with); Smother is held for smother_hold_s
## real seconds (letting go cancels), then smothers the fire or says it is
## too big. While open the UI state is PANEL(KIND) and the tree is paused;
## back or inventory closes it.

## A message for the HUD: a ui.csv key and its placeholder values.
signal message(key: String, args: Dictionary)

const KIND := &"fire"
const ACTION_PX := 110

var place: FirePlace
var view: FireView
var ignition: Ignition
var inventory: Inventory
## The stack in the player's hand now, or null.
var held_of: Callable = func() -> ItemStack: return null
## Item id → ItemDef, for showing the lay's pieces.
var item_of: Callable = ContentDB.item
## Game minute now.
var clock_now: Callable = func() -> float: return 0.0
## One lighting attempt on the place with the held igniter
## (PlayerFireUse.attempt).
var light_with: Callable = func(_p: FirePlace) -> void: pass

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
var smother_button: Button
var pack_button: Button
var work_rows := FireWorkRows.new()
var grill_label: Label
var pot_title: Label
## Whether something is made by hand at a fire of this type.
var by_hand: Callable = _made_by_hand
## The Smother hold so far, 0..1.
var smother_bar: ProgressBar
var bag_belt: HBoxContainer
var bag_grid: GridContainer
## Bag slot buttons, in slot order.
var bag_buttons: Array[Button] = []
## Seconds Smother has been held; < 0 when not held.
var _smother_s := -1.0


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
	var panes := _row(panel)
	panes.add_theme_constant_override(&"separation", InventoryUi.PAD_PX)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	panes.add_child(rows)
	var bag := VBoxContainer.new()
	bag.add_theme_constant_override(&"separation", InventoryUi.GAP_PX)
	panes.add_child(bag)
	bag_belt = _row(bag)
	bag_grid = GridContainer.new()
	bag_grid.columns = InventoryUi.COLUMNS
	bag_grid.add_theme_constant_override(&"h_separation", InventoryUi.GAP_PX)
	bag_grid.add_theme_constant_override(&"v_separation", InventoryUi.GAP_PX)
	bag.add_child(bag_grid)
	var top := _row(rows)
	state_label = _label(top, "")
	warnings = _row(top)
	fuel_bar = _bar(rows)
	_label(rows, "fire.tinder")
	var lay := _row(rows)
	tinder_button = _slot(lay)
	kindling_row = _row(lay)
	rows.add_child(work_rows)
	work_rows.taken.connect(take_work)
	work_rows.station_wanted.connect(_work_by_hand)
	grill_label = _label(rows, "fire.grill")
	grill_row = _row(rows)
	pot_title = _label(rows, "fire.pot")
	var pot := _row(rows)
	pot_button = _slot(pot)
	pot_button.pressed.connect(take_pot)
	var pot_info := VBoxContainer.new()
	pot.add_child(pot_info)
	pot_bar = _bar(pot_info)
	pot_label = _label(pot_info, "")
	var actions := _row(rows)
	light_button = Button.new()
	light_button.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	light_button.pressed.connect(_light)
	actions.add_child(light_button)
	var smother := VBoxContainer.new()
	actions.add_child(smother)
	smother_button = Button.new()
	smother_button.text = "fire.smother"
	smother_button.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	smother_button.button_down.connect(func() -> void: _smother_s = 0.0)
	smother_button.button_up.connect(_stop_smother)
	smother.add_child(smother_button)
	smother_bar = _bar(smother)
	pack_button = Button.new()
	pack_button.text = "prompt.take_apart"
	pack_button.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	pack_button.pressed.connect(_take_apart)
	actions.add_child(pack_button)
	for b: Button in [light_button, smother_button, pack_button]:
		InventoryUi.paint_slot(b)
		b.custom_minimum_size = Vector2(ACTION_PX, InventoryUi.SLOT_PX * 0.6)
	hide()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		close()


## Opens the panel on `p` with the panel words `v`, the lighting rules
## `ign` and the bag `inv`.
func open_for(p: FirePlace, v: FireView, ign: Ignition, inv: Inventory) -> void:
	if visible or not UiState.playing():
		return
	place = p
	view = v
	ignition = ign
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
	_stop_smother()
	inventory.changed.disconnect(refresh)
	if UiState.panel == KIND:
		UiState.set_mode(UiState.Mode.GAME)
		get_tree().paused = false


## Bag slot `i` tapped: the fire's quick action with its stack.
func add_from_bag(i: int) -> void:
	var s: ItemStack = inventory.slots[i]
	if s == null:
		return
	var before := s.n
	var r := FireActions.tap(place.fire, s, clock_now.call(), item_of)
	var used := before - s.n
	s.n = before
	if used > 0:
		inventory.remove(i, used)
	if r.key != "":
		message.emit(r.key, {})
	refresh()


## Grill slot `i` tapped: its piece into the bag.
func take_grill(i: int) -> void:
	var slot: Dictionary = place.fire.cooking.grill[i]
	if not slot.is_empty() and _fits(slot.stack):
		inventory.take(place.fire.cooking.take(i), false)
	refresh()


## Pot slot tapped: the pot (with its water) into the bag.
func take_pot() -> void:
	var cooking := place.fire.cooking
	if not cooking.pots.is_empty() and not cooking.pots[0].is_empty():
		if _fits(cooking.pots[0].stack):
			inventory.take(cooking.take_pot(0), false)
	refresh()


func _light() -> void:
	light_with.call(place)
	refresh()


## Work slot `i` tapped (-1: what was made): its stack into the bag.
func take_work(i: int) -> void:
	var work := place.fire.work
	var s: ItemStack = work.output if i < 0 else work.inputs[i]
	if s != null and _fits(s):
		inventory.take(work.take_output() if i < 0 else work.take_input(i), false)
	refresh()


static func _made_by_hand(kind: StringName) -> bool:
	return ContentDB.ids("recipes").any(
		func(id: String) -> bool:
			var r := ContentDB.recipe(StringName(id))
			return r.station == kind and r.time_unit != &"gmin"
	)


func _work_by_hand() -> void:
	var p := place
	close()
	p.station_used.emit()


## Ends the fire place itself: only cold and with nothing on it.
func _take_apart() -> void:
	var p := place
	close()
	p.packed.emit()


func _stop_smother() -> void:
	_smother_s = -1.0
	smother_bar.value = 0.0


func _process(delta: float) -> void:
	if _smother_s < 0.0 or not visible:
		return
	_smother_s += delta
	var hold := view.smother_hold_s()
	smother_bar.value = clampf(_smother_s / hold, 0.0, 1.0) if hold > 0.0 else 1.0
	if _smother_s < hold:
		return
	_stop_smother()
	if not place.fire.smother(clock_now.call()):
		message.emit("fire.too_big", {})
	refresh()


func _fits(s: ItemStack) -> bool:
	if inventory.space_for(s) >= s.n:
		return true
	message.emit("msg.no_room", {})
	return false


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
	smother_button.disabled = f.state != FireSource.State.BURNING
	pack_button.visible = place.can_pack
	pack_button.disabled = f.is_lit() or not cooking.is_clear()
	work_rows.visible = f.work != null
	if f.work != null:
		pack_button.disabled = pack_button.disabled or not f.work.is_clear()
		work_rows.refresh(f, _show_stack, by_hand.call(StringName(f.kind)))
	grill_label.visible = not cooking.grill.is_empty()
	pot_title.visible = not cooking.pots.is_empty()
	var held: ItemStack = held_of.call()
	var igniter := ignition.igniter_of(held, clock_now.call()) if ignition else ""
	var laid := f.state == FireSource.State.LAID
	light_button.disabled = igniter == "" or not laid
	light_button.text = tr("fire.light")
	if igniter != "" and laid and not f.tinder.is_empty():
		var pct := ignition.chance(igniter, float(w[1]), f.wetness, float(w[2]), str(f.tinder[0]))
		light_button.text += " · " + tr(view.chance_key(pct))
	if bag_buttons.size() != inventory.slots.size():
		_build_bag()
	for i in bag_buttons.size():
		_show_stack(bag_buttons[i], inventory.slots[i])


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
		grill_buttons[i].pressed.connect(take_grill.bind(i))
		grill_bars.append(_bar(col))
	if place.fire.work != null:
		work_rows.build(place.fire.work, _slot)
	_build_bag()


func _build_bag() -> void:
	for b in bag_buttons:
		b.get_parent().remove_child(b)
		b.queue_free()
	bag_buttons.clear()
	for i in inventory.slots.size():
		var b := _slot(bag_belt if i < inventory.belt_slots else bag_grid)
		b.pressed.connect(add_from_bag.bind(i))
		bag_buttons.append(b)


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
	InventoryUi.paint_slot(b)
	parent.add_child(b)
	return b


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind != &"press" or not visible or UiState.panel != KIND:
		return
	if name == &"back":
		close()
	elif name == &"inventory":
		close.call_deferred()  # every listener still sees this panel: the bag must not open
