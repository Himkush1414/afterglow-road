class_name InteractionPrompt
extends Control
## The focus prompt and reticle (12 §2, 18 §4 HUD): a centre dot that becomes
## a ring while something is in focus or a swing of the held tool would strike
## its kind of target (`can_strike`), and below it (+60 px) the
## focused object's name (14 px), the primary action with the interact
## glyph (16 px) and, when the object has one, the hold line. Follows an
## Interactor's focus and InputRouter's device switches. Hidden outside
## play (UiState); it runs while paused to notice that. With `minimal` on the
## text fades out while the focus and the device stay the same (HudFade,
## Q-180); the reticle stays, the player aims with it (Q-283). Below the
## reticle TargetLife shows the life left of what the tool would strike.

const OFFSET_Y := 60.0
const NAME_SIZE := 14
const ACTION_SIZE := 16
const DOT_PX := 5.0
const DOT_ALPHA := 0.85
const OUTLINE_PX := 1.5
const OUTLINE_ALPHA := 0.6
const RING_RADIUS_PX := 8.0
const RING_WIDTH_PX := 2.0

var name_label := Label.new()
var action_glyph := Label.new()
var action_label := Label.new()
var hold_glyph := Label.new()
var hold_label := Label.new()
var focused: Interactable
## The "minimal HUD" setting.
var minimal := false
var fade := HudFade.new()
## -> whether a swing now would strike a target of the held tool.
var can_strike := Callable()
## -> what that target is and its life left (TargetLife.show_target).
var target_info := Callable()
var life := TargetLife.new()

var _strikes := false
var _box := VBoxContainer.new()
## The action keys shown now.
var _keys: Array[String] = []
var _interactor: Interactor


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(_box)
	name_label.add_theme_font_size_override(&"font_size", NAME_SIZE)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(name_label)
	_box.add_child(_row(action_glyph, action_label))
	_box.add_child(_row(hold_glyph, hold_label))
	_box.visible = false
	add_child(life)


func _ready() -> void:
	InputRouter.device_changed.connect(_on_device_changed)


func _process(delta: float) -> void:
	visible = UiState.playing()
	if is_instance_valid(focused) and not _shows(focused):
		show_focus(focused)  # what it offers has changed
	_box.modulate.a = fade.step([focused, InputRouter.device], delta, minimal)
	var strikes: bool = can_strike.is_valid() and can_strike.call()
	life.show_target(target_info.call() if target_info.is_valid() else {}, delta)
	if strikes != _strikes:
		_strikes = strikes
		queue_redraw()


func _exit_tree() -> void:
	if InputRouter.device_changed.is_connected(_on_device_changed):
		InputRouter.device_changed.disconnect(_on_device_changed)


## Follows `interactor`'s focus from now on, `strikes` for the reticle and
## `info` for the life of the target.
func follow(interactor: Interactor, strikes := Callable(), info := Callable()) -> void:
	can_strike = strikes
	target_info = info
	if _interactor != null and _interactor.focus_changed.is_connected(_on_focus_changed):
		_interactor.focus_changed.disconnect(_on_focus_changed)
	_interactor = interactor
	interactor.focus_changed.connect(_on_focus_changed)
	show_focus(interactor.focused)


func _shows(it: Interactable) -> bool:
	return _keys.size() == 2 and _keys[0] == it.primary_key and _keys[1] == it.hold_key


## Shows the prompt for `it` (null hides it).
func show_focus(it: Interactable) -> void:
	focused = it
	_box.visible = it != null
	if it != null:
		_keys = [it.primary_key, it.hold_key]
		name_label.text = tr(it.name_key)
		action_label.text = tr(it.primary_key)
		action_label.get_parent().visible = it.primary_key != ""
		hold_label.text = tr("prompt.hold").format({"action": tr(it.hold_key)})
		hold_label.get_parent().visible = it.hold_key != ""
		_update_glyphs()
	queue_redraw()


func _row(glyph: Label, text: Label) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for l: Label in [glyph, text]:
		l.add_theme_font_size_override(&"font_size", ACTION_SIZE)
		row.add_child(l)
	return row


func _update_glyphs() -> void:
	action_glyph.text = InputRouter.glyph_text(&"interact")
	hold_glyph.text = InputRouter.glyph_text(focused.hold_intent)
	for l: Label in [action_glyph, hold_glyph]:
		l.visible = l.text != ""


func _on_focus_changed(_old: Interactable, new: Interactable) -> void:
	show_focus(new)


func _on_device_changed(_device: int) -> void:
	if focused != null:
		_update_glyphs()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_place()


func _place() -> void:
	_box.size = Vector2(size.x, 0.0)
	_box.position = Vector2(0.0, size.y * 0.5 + OFFSET_Y)


## Whether the reticle shows the ring.
func ring() -> bool:
	return focused != null or _strikes


func _draw() -> void:
	var c := size * 0.5
	var col := Color(1, 1, 1, DOT_ALPHA)
	var edge := Color(0, 0, 0, OUTLINE_ALPHA)
	if ring():
		draw_arc(c, RING_RADIUS_PX, 0.0, TAU, 24, edge, RING_WIDTH_PX + 2.0 * OUTLINE_PX, true)
		draw_arc(c, RING_RADIUS_PX, 0.0, TAU, 24, col, RING_WIDTH_PX, true)
	else:
		draw_circle(c, DOT_PX * 0.5 + OUTLINE_PX, edge, true, -1.0, true)
		draw_circle(c, DOT_PX * 0.5, col, true, -1.0, true)
