class_name FireWorkRows
extends HBoxContainer
## The part of the fire panel for a fire that makes something (15 §4.3,
## §4.4): the input slots, the bar of the piece under way, the output slot, a
## word on what it does or waits for, and the button to work at it by hand.

## Input slot `i` or the output slot (-1) was tapped.
signal taken(i: int)
## The hands want to work at it.
signal station_wanted

var input_buttons: Array[Button] = []
var output_button: Button
var bar := ProgressBar.new()
var word := Label.new()
var hands_button := Button.new()

var _rows := VBoxContainer.new()


## Builds the slots for `work`; `slot_of` (parent -> Button) makes one.
func build(work: FireWork, slot_of: Callable) -> void:
	for c in get_children():
		remove_child(c)
		if c != _rows and c != hands_button:
			c.queue_free()
	input_buttons.clear()
	for i in work.inputs.size():
		var b: Button = slot_of.call(self)
		b.pressed.connect(func() -> void: taken.emit(i))
		input_buttons.append(b)
	add_child(_rows)
	if bar.get_parent() == null:
		word.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
		_rows.add_child(word)
		bar.max_value = 1.0
		bar.step = 0.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(InventoryUi.SLOT_PX * 2.4, InventoryUi.GAP_PX)
		_rows.add_child(bar)
		hands_button.text = "station.work"
		hands_button.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
		hands_button.pressed.connect(station_wanted.emit)
		hands_button.custom_minimum_size.x = InventoryUi.SLOT_PX * 2.0
		InventoryUi.paint_slot(hands_button)
	output_button = slot_of.call(self)
	output_button.pressed.connect(func() -> void: taken.emit(-1))
	add_child(hands_button)


## Shows `f`'s work now; `show_stack` (Button, stack or null) fills a slot,
## `by_hand`: there is something to make at it by hand.
func refresh(f: FireSource, show_stack: Callable, by_hand: bool) -> void:
	for i in input_buttons.size():
		show_stack.call(input_buttons[i], f.work.inputs[i])
	show_stack.call(output_button, f.work.output)
	var r := f.work.running
	bar.value = clampf(f.work.gmin / r.time, 0.0, 1.0) if r != null else 0.0
	word.text = state_key(f)
	hands_button.visible = by_hand
	hands_button.disabled = not f.work.is_hot(f)


## Text key of what the work does or waits for.
static func state_key(f: FireSource) -> String:
	if f.work.is_blocked():
		return "station.output_full"
	if f.work.is_hot(f):
		return "station.idle" if f.work.running == null else "station.hot"
	if not f.is_lit():
		return "station.cold"
	return "station.needs_hot_fuel" if f.work.hot_fuel else "station.lit"
