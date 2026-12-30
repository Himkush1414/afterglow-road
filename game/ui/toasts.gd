class_name Toasts
extends VBoxContainer
## HUD toasts (18 §4): top centre, newest at the bottom, at most MAX shown,
## each for SHOW_S seconds. Text comes translated (callers pass ui.csv keys
## through `show_key`).

const MAX := 3
const SHOW_S := 2.5
const FONT_SIZE := 16
const TOP_PX := 40.0

## Label -> seconds left.
var _left := {}


## The toasts among the children of `ui`, made when there are none yet.
static func add_to(ui: Node) -> Toasts:
	var out := ui.get_node_or_null("Toasts") as Toasts
	if out == null:
		out = Toasts.new()
		out.name = "Toasts"
		ui.add_child(out)
		ui.move_child(out, 0)
	return out


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_BEGIN
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	position.y = TOP_PX


## Shows the text of ui key `key` with its placeholders filled from `args`.
func show_key(key: String, args: Dictionary = {}) -> void:
	show_text(tr(key).format(args))


## Shows `text`; the oldest toast goes when more than MAX are shown.
func show_text(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", FONT_SIZE)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	_left[label] = SHOW_S
	while get_child_count() > MAX:
		_drop(get_child(0) as Label)


## Texts shown now, oldest first.
func texts() -> PackedStringArray:
	var out := PackedStringArray()
	for c: Node in get_children():
		if not c.is_queued_for_deletion():
			out.append((c as Label).text)
	return out


func _process(delta: float) -> void:
	advance(delta)


## Counts the toasts down by `delta` seconds and removes the expired ones.
func advance(delta: float) -> void:
	for label: Label in _left.keys():
		_left[label] -= delta
		if _left[label] <= 0.0:
			_drop(label)


func _drop(label: Label) -> void:
	_left.erase(label)
	remove_child(label)
	label.queue_free()
