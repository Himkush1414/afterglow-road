class_name Subtitles
extends Control
## Lines of speech or of old writing at the bottom of the screen, one after
## the other, each long enough to be read.

const SIDE := 0.2
## Gap between the lines and the belt below them.
const GAP_PX := 10.0
const FONT_PX := 24
const FADE_S := 0.45
## Reading time: a start and so much for every letter.
const START_S := 1.6
const LETTER_S := 0.055

var _lines: Array[String] = []
var _done := Callable()
var _left := 0.0
var _long := 0.0
var _label := Label.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_label.anchor_left = SIDE
	_label.anchor_right = 1.0 - SIDE
	_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override(&"font_size", FONT_PX)
	_label.add_theme_color_override(&"font_shadow_color", Color(0.03, 0.03, 0.06, 0.6))
	_label.add_theme_constant_override(&"shadow_outline_size", 9)
	add_child(_label)
	visible = false


## Shows the texts of `keys` one after the other, then calls `done`. Lines
## that are still shown are dropped, and their `done` is not called.
func say(keys: Array, done := Callable()) -> void:
	_lines.clear()
	for key: String in keys:
		_lines.append(tr(key))
	_done = done
	var room := belt_room(size.y, InputRouter.device == InputRouter.Device.TOUCH)
	_label.offset_top = -room
	_label.offset_bottom = -room
	_next()


func speaking() -> bool:
	return visible


func text() -> String:
	return _label.text if visible else ""


## Height that the belt takes at the bottom of a screen `high` tall.
static func belt_room(high: float, touch: bool) -> float:
	if touch:
		return high * (1.0 - BeltRow.TOUCH_Y + BeltRow.TOUCH_SLOT * 0.5) + GAP_PX
	return BeltRow.MARGIN_PX + BeltRow.SLOT_PX + BeltRow.RAISED_PX + GAP_PX


static func seconds_for(line: String) -> float:
	return START_S + LETTER_S * line.length()


func _process(delta: float) -> void:
	if visible:
		advance(delta)


func advance(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		_next()
		return
	_label.modulate.a = minf(minf((_long - _left) / FADE_S, _left / FADE_S), 1.0)


func _next() -> void:
	if _lines.is_empty():
		visible = false
		var done := _done
		_done = Callable()
		if done.is_valid():
			done.call()
		return
	_label.text = _lines.pop_front()
	_long = seconds_for(_label.text)
	_left = _long
	_label.modulate.a = 0.0
	visible = true
