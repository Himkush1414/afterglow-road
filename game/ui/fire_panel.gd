class_name FirePanel
extends Control
## The fire panel (09 §7, 18 §6): the state word and warning marks, the
## fuel bar (no digits), the tinder slot and the kindling slots, the grill
## slots with their progress, the pot with its water level and boiling
## state, and the Light button with the chance for the held igniter in
## words (disabled while it burns or lacks something, which is then named; the
## igniter, tinder and kindling may be in the bag). Words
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
## What the fire still needs before it can be lit.
var needs_label: Label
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
	var panes := PanelParts.row(PanelParts.box(self))
	panes.add_theme_constant_override(&"separation", InventoryUi.PAD_PX)
	var rows := PanelParts.column(panes)
	var bag := PanelParts.column(panes)
	bag_belt = PanelParts.row(bag)
	bag_grid = PanelParts.bag_grid(bag)
	var top := PanelParts.row(rows)
	state_label = PanelParts.label(top, "")
	warnings = PanelParts.row(top)
	needs_label = PanelParts.label(rows, "")
	fuel_bar = PanelParts.bar(rows)
	PanelParts.label(rows, "fire.tinder")
	var lay := PanelParts.row(rows)
	tinder_button = PanelParts.slot(lay)
	kindling_row = PanelParts.row(lay)
	rows.add_child(work_rows)
	work_rows.taken.connect(take_work)
	work_rows.station_wanted.connect(_work_by_hand)
	grill_label = PanelParts.label(rows, "fire.grill")
	grill_row = PanelParts.row(rows)
	pot_title = PanelParts.label(rows, "fire.pot")
	var pot := PanelParts.row(rows)
	pot_button = PanelParts.slot(pot)
	pot_button.pressed.connect(take_pot)
	var pot_info := VBoxContainer.new()
	pot.add_child(pot_info)
	pot_bar = PanelParts.bar(pot_info)
	pot_label = PanelParts.label(pot_info, "")
	var actions := PanelParts.row(rows)
	light_button = PanelParts.action(actions, "", ACTION_PX)
	light_button.pressed.connect(_light)
	var smother := VBoxContainer.new()
	actions.add_child(smother)
	smother_button = PanelParts.action(smother, "fire.smother", ACTION_PX)
	smother_button.button_down.connect(func() -> void: _smother_s = 0.0)
	smother_button.button_up.connect(_stop_smother)
	smother_bar = PanelParts.bar(smother)
	pack_button = PanelParts.action(actions, "prompt.take_apart", ACTION_PX)
	pack_button.pressed.connect(_take_apart)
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
		PanelParts.label(warnings, key)
	fuel_bar.value = FireView.fuel_share(f)
	_show_piece(tinder_button, f.tinder)
	for i in kindling_buttons.size():
		_show_piece(kindling_buttons[i], f.kindling[i] if i < f.kindling.size() else [])
	var cooking := f.cooking
	for i in grill_buttons.size():
		var slot: Dictionary = cooking.grill[i]
		PanelParts.show_stack(grill_buttons[i], slot.get("stack"))
		var r: RecipeDef = slot.get("recipe")
		grill_bars[i].value = clampf(float(slot.gmin) / r.time, 0.0, 1.0) if r != null else 0.0
	_show_pot(cooking.pots[0] if not cooking.pots.is_empty() else {}, f)
	smother_button.disabled = f.state != FireSource.State.BURNING
	pack_button.visible = place.can_pack
	pack_button.disabled = f.is_lit() or not cooking.is_clear()
	work_rows.visible = f.work != null
	if f.work != null:
		pack_button.disabled = pack_button.disabled or not f.work.is_clear()
		work_rows.refresh(f, PanelParts.show_stack, by_hand.call(StringName(f.kind)))
	grill_label.visible = not cooking.grill.is_empty()
	pot_title.visible = not cooking.pots.is_empty()
	var igniter := _igniter()
	var needs := "" if f.is_lit() else FireLay.missing(f, inventory)
	if needs == "" and igniter == "" and not f.is_lit():
		needs = "fire.needs_igniter"
	needs_label.visible = needs != ""
	needs_label.text = tr(needs).format(FireLay.words(needs, ignition)) if needs != "" else ""
	light_button.disabled = f.is_lit() or needs != ""
	light_button.text = tr("fire.light")
	if not light_button.disabled and not f.tinder.is_empty():
		var pct := ignition.chance(igniter, float(w[1]), f.wetness, float(w[2]), str(f.tinder[0]))
		light_button.text += " · " + tr(view.chance_key(pct))
	if bag_buttons.size() != inventory.slots.size():
		_build_bag()
	for i in bag_buttons.size():
		PanelParts.show_stack(bag_buttons[i], inventory.slots[i])


## What lights the fire: the igniter in the hand, else one from the bag.
func _igniter() -> String:
	var now: float = clock_now.call()
	var id := ignition.igniter_of(held_of.call(), now)
	var slot := FireLay.igniter_slot(inventory, ignition, now)
	return id if id != "" or slot < 0 else ignition.igniter_of(inventory.slots[slot], now)


func _show_pot(pot: Dictionary, f: FireSource) -> void:
	pot_button.visible = f.cooking.pots.size() > 0
	pot_bar.visible = pot_button.visible
	pot_label.visible = pot_button.visible
	var s: ItemStack = pot.get("stack")
	PanelParts.show_stack(pot_button, s)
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
		kindling_buttons.append(PanelParts.slot(kindling_row))
	for i in place.fire.cooking.grill.size():
		var col := VBoxContainer.new()
		grill_row.add_child(col)
		grill_buttons.append(PanelParts.slot(col))
		grill_buttons[i].pressed.connect(take_grill.bind(i))
		grill_bars.append(PanelParts.bar(col))
	if place.fire.work != null:
		work_rows.build(place.fire.work, PanelParts.slot)
	_build_bag()


func _build_bag() -> void:
	for b in bag_buttons:
		b.get_parent().remove_child(b)
		b.queue_free()
	bag_buttons.clear()
	for i in inventory.slots.size():
		var b := PanelParts.slot(bag_belt if i < inventory.belt_slots else bag_grid)
		b.pressed.connect(add_from_bag.bind(i))
		bag_buttons.append(b)


## Shows a lay piece [id, minutes left] (or an empty Array) on `b`.
func _show_piece(b: Button, piece: Array) -> void:
	var def: ItemDef = item_of.call(piece[0]) if not piece.is_empty() else null
	PanelParts.show_stack(b, ItemStack.of(def) if def != null else null)


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind != &"press" or not visible or UiState.panel != KIND:
		return
	if name == &"back":
		close()
	elif name == &"inventory":
		close.call_deferred()  # every listener still sees this panel: the bag must not open
