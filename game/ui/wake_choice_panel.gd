class_name WakeChoicePanel
extends Control
## The way-home choice on return after repeated deaths (13 §7, 27 §5):
## "Wake at the forest house" (default; back chooses it too) or "Wake
## here". Emits chosen(home) and closes. While open the UI state is
## PANEL(KIND) and the tree is paused.

signal chosen(home: bool)

const KIND := &"wake_choice"

var home_button: Button
var here_button: Button


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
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
	home_button = _button("death.wake_house")
	home_button.pressed.connect(func() -> void: _choose(true))
	rows.add_child(home_button)
	here_button = _button("death.wake_here")
	here_button.pressed.connect(func() -> void: _choose(false))
	rows.add_child(here_button)
	hide()


func _ready() -> void:
	InputRouter.intent.connect(_on_intent)


func _exit_tree() -> void:
	if InputRouter.intent.is_connected(_on_intent):
		InputRouter.intent.disconnect(_on_intent)
	if visible:
		_close()


func open() -> void:
	if visible:
		return
	UiState.set_mode(UiState.Mode.PANEL, KIND)
	show()
	get_tree().paused = true
	_focus.call_deferred(home_button)


func _choose(home: bool) -> void:
	_close()
	chosen.emit(home)


func _close() -> void:
	hide()
	if UiState.panel == KIND:
		UiState.set_mode(UiState.Mode.GAME)
		get_tree().paused = false


## Focuses `b` if it is still shown (the panel may be gone by then).
func _focus(b: Button) -> void:
	if b.is_inside_tree() and b.is_visible_in_tree():
		b.grab_focus()


func _button(key: String) -> Button:
	var b := Button.new()
	b.text = key
	b.add_theme_font_size_override(&"font_size", InventoryUi.FONT_SIZE)
	return b


func _on_intent(name: StringName, kind: StringName) -> void:
	if kind == &"press" and visible and UiState.panel == KIND and name == &"back":
		_choose(true)  # the default
