class_name InteractionPrompt
extends Control
## The focus prompt and reticle (12 §2, 18 §4 HUD): a faint centre dot that
## becomes a ring while something is in focus, and below it (+60 px) the
## focused object's name (14 px), the primary action with the interact
## glyph (16 px) and, when the object has one, the hold line. Follows an
## Interactor's focus and InputRouter's device switches. Hidden outside
## play (UiState); it runs while paused to notice that. With `minimal` on it
## fades out while the focus and the device stay the same (HudFade, Q-180).

const OFFSET_Y := 60.0
const NAME_SIZE := 14
const ACTION_SIZE := 16
const DOT_PX := 2.0
const DOT_ALPHA := 0.4
const RING_RADIUS_PX := 6.0
const RING_WIDTH_PX := 1.5

var name_label := Label.new()
var action_glyph := Label.new()
var action_label := Label.new()
var hold_glyph := Label.new()
var hold_label := Label.new()
var focused: Interactable
## The "minimal HUD" setting.
var minimal := false
var fade := HudFade.new()

var _box := VBoxContainer.new()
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


func _ready() -> void:
	InputRouter.device_changed.connect(_on_device_changed)


func _process(delta: float) -> void:
	visible = UiState.playing()
	modulate.a = fade.step([focused, InputRouter.device], delta, minimal)


func _exit_tree() -> void:
	if InputRouter.device_changed.is_connected(_on_device_changed):
		InputRouter.device_changed.disconnect(_on_device_changed)


## Follows `interactor`'s focus from now on.
func follow(interactor: Interactor) -> void:
	if _interactor != null and _interactor.focus_changed.is_connected(_on_focus_changed):
		_interactor.focus_changed.disconnect(_on_focus_changed)
	_interactor = interactor
	interactor.focus_changed.connect(_on_focus_changed)
	show_focus(interactor.focused)


## Shows the prompt for `it` (null hides it).
func show_focus(it: Interactable) -> void:
	focused = it
	_box.visible = it != null
	if it != null:
		name_label.text = tr(it.name_key)
		action_label.text = tr(it.primary_key)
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
	var g := InputRouter.glyph_text(&"interact")
	for l: Label in [action_glyph, hold_glyph]:
		l.text = g
		l.visible = g != ""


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


func _draw() -> void:
	var c := size * 0.5
	var col := Color(1, 1, 1, DOT_ALPHA)
	if focused != null:
		draw_arc(c, RING_RADIUS_PX, 0.0, TAU, 24, col, RING_WIDTH_PX, true)
	else:
		draw_circle(c, DOT_PX * 0.5, col)
